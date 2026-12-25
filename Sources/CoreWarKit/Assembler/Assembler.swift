/// Two-pass Redcode assembler per engine-spec.md §7.
/// Pipeline: expand FOR blocks and collect labels/EQUs (pass A) → evaluate & emit (pass B)
/// → dialect validation. Assembly is config-dependent (CORESIZE etc., mod-M
/// normalization), so it happens at battle-load time.

import Foundation

public enum DiagnosticSeverity: String, Hashable, Sendable {
    case error, warning
}

public struct AssemblyDiagnostic: Hashable, Sendable {
    /// 1-based source line.
    public let line: Int
    public let severity: DiagnosticSeverity
    public let message: String
}

public struct AssemblyResult: Sendable {
    /// nil iff `diagnostics` contains at least one error.
    public let warrior: AssembledWarrior?
    public let diagnostics: [AssemblyDiagnostic]

    public var errors: [AssemblyDiagnostic] {
        diagnostics.filter { $0.severity == .error }
    }
}

public struct AssemblyError: Error, Sendable {
    public let diagnostics: [AssemblyDiagnostic]
}

public enum Assembler {

    /// Predefined symbols (V10 confirmed: exactly these nine, case-sensitive,
    /// tracking the battle config). VERSION policy: pMARS reports its own
    /// simulator version (92); we report 94 — archive warriors assert with
    /// `>=`, so this is safe, and exact `==92` asserts would be lying here.
    static func predefinedSymbols(config: BattleConfig, warriorCount: Int, rounds: Int) -> [String: Int] {
        [
            "CORESIZE": config.coreSize,
            "MAXPROCESSES": config.maxProcesses,
            "MAXCYCLES": config.maxCycles,
            "MAXLENGTH": config.maxLength,
            "MINDISTANCE": config.minSeparation,
            "PSPACESIZE": config.pspaceSize,
            "VERSION": 94,
            "WARRIORS": warriorCount,
            "ROUNDS": rounds,
        ]
    }

    // UTF-8 files exported by some editors begin with a byte-order mark.
    // Ignore it for parsing only. Keep the editor text intact for export.
    private static func sourceLines(_ source: String) -> [Substring] {
        let text = source.first == "\u{feff}" ? source.dropFirst() : source[...]
        return text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    }

    /// Structural directives are also needed when skipping arbitrary text.
    /// Ignore inline comments and stop before operands, even in dead blocks.
    private static func directive(_ line: String) -> String? {
        let code = line.prefix { $0 != ";" }
        var scanner = LineScanner(String(code))
        while let token = scanner.peekWord() {
            let word = token.uppercased()
            if ["FOR", "ROF", "END"].contains(word) { return word }
            if ["ORG", "EQU", "PIN"].contains(word) || Opcode.parse(word) != nil { return nil }
            let label = token.hasSuffix(":") ? String(token.dropLast()) : token
            guard isValidIdentifier(label) || label.contains("&") else { return nil }
            scanner.consumeWord()
        }
        return nil
    }

    /// Scan only the metadata comments (no full assembly) — drives header-based
    /// dialect selection, the roster/library '88 badges, and library display.
    public static func scanMetadata(_ source: String) -> WarriorMetadata {
        var meta = WarriorMetadata()
        var strategy: [String] = []
        // Headers describe the entire file, independent of battle settings.
        var depth = 0
        for rawLine in sourceLines(source) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix(";") else {
                let op = directive(line)
                if op == "FOR" { depth += 1 }
                if op == "ROF" { depth = max(0, depth - 1) }
                if op == "END" && depth == 0 { break }
                continue
            }
            guard depth == 0 else { continue }
            let body = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
            let lowered = body.lowercased()
            let key = lowered.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
            if lowered.hasPrefix("redcode") {
                if lowered.hasPrefix("redcode-88") { meta.declaredDialect = .icws88 }
                else if lowered.hasPrefix("redcode-94") { meta.declaredDialect = .icws94 }
                // App-private convention: 1984 Redcode predates headers.
                else if lowered.hasPrefix("redcode-84") { meta.declaredDialect = .dewdney84 }
            } else if key == "name" {
                meta.name = String(body.dropFirst("name".count)).trimmingCharacters(in: .whitespaces)
            } else if key == "author" {
                meta.author = String(body.dropFirst("author".count)).trimmingCharacters(in: .whitespaces)
            } else if key == "origin" {
                meta.origin = String(body.dropFirst("origin".count)).trimmingCharacters(in: .whitespaces)
            } else if key == "strategy" {
                strategy.append(String(body.dropFirst("strategy".count)).trimmingCharacters(in: .whitespaces))
            }
        }
        if !strategy.isEmpty { meta.strategy = strategy.joined(separator: "\n") }
        return meta
    }

    /// `dialect: nil` (the default) means header-driven: a `;redcode-88`
    /// comment selects ICWS'88 validation, anything else assembles as '94.
    /// Passing a dialect explicitly overrides the header (CLI --dialect88).
    public static func assemble(
        _ source: String,
        config: BattleConfig,
        dialect: Dialect? = nil,
        warriorCount: Int = 2,
        rounds: Int = 1
    ) -> AssemblyResult {
        var diagnostics: [AssemblyDiagnostic] = []
        func fail(_ line: Int, _ message: String) {
            diagnostics.append(AssemblyDiagnostic(line: line, severity: .error, message: message))
        }
        func warn(_ line: Int, _ message: String) {
            diagnostics.append(AssemblyDiagnostic(line: line, severity: .warning, message: message))
        }

        let metadata = scanMetadata(source)
        let effectiveDialect = dialect ?? metadata.declaredDialect ?? .icws94

        // ---- Parse into line records --------------------------------------

        enum ParsedLine {
            case instruction(
                line: Int, opcode: Opcode, mnemonic: String, modifier: Modifier?,
                operands: [String])
            case start(line: Int, directive: String, expr: String)
        }

        // Defer expression parsing so even forward EQU references expand
        // before precedence is determined.
        struct Location {
            let offset: Int
            let counters: [String: Int]
        }
        var parsed: [(ParsedLine, Location)] = []
        var labels: [String: Int] = [:]
        var equs: [String: String] = [:]
        var asserts: [(line: Int, expr: String, location: Location)] = []
        var instructionCount = 0
        var ended = false

        let lines = Self.sourceLines(source).map(String.init)

        let predefined = predefinedSymbols(config: config, warriorCount: warriorCount, rounds: rounds)
        var loops = Repetition()
        var pending: [(name: String, line: Int)] = []
        var next = 0
        let work = ExpressionWork()
        func context(_ location: Location, relative: Bool) -> EvalContext {
            EvalContext(labels: labels, equs: equs, predefined: predefined,
                        currentOffset: location.offset, labelsAreRelative: relative,
                        counters: location.counters, work: work)
        }
        func canDefine(_ name: String, line: Int) -> Bool {
            if predefined[name] != nil || name == "CURLINE" {
                fail(line, "reserved symbol '\(name)'")
                return false
            }
            if labels[name] != nil || equs[name] != nil {
                fail(line, "duplicate label '\(name)'")
                return false
            }
            return true
        }
        func commitLabels() {
            for label in pending where canDefine(label.name, line: label.line) {
                labels[label.name] = instructionCount
            }
            pending.removeAll(keepingCapacity: true)
        }

        while !ended && next < lines.count {
            let rawLine = lines[next]
            next += 1
            let lineNo = next
            let location = Location(offset: instructionCount, counters: loops.counters)
            do {
                try loops.charge(rawLine)
                if loops.skipping {
                    try loops.skip(directive(rawLine))
                    continue
                }
            } catch {
                fail(lineNo, error.message)
                return AssemblyResult(warrior: nil, diagnostics: diagnostics)
            }

            // Split code from comment; capture ;assert.
            var codePart = rawLine
            if let semicolon = rawLine.firstIndex(of: ";") {
                let comment = String(rawLine[rawLine.index(after: semicolon)...])
                    .trimmingCharacters(in: .whitespaces)
                let key = comment.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                if rawLine[..<semicolon].allSatisfy(\.isWhitespace), key.lowercased() == "assert" {
                    let exprText = String(comment.dropFirst(key.count).prefix { $0 != ";" })
                    asserts.append((lineNo, exprText, location))
                }
                codePart = String(rawLine[..<semicolon])
            }
            let code = codePart.trimmingCharacters(in: .whitespaces)
            guard !code.isEmpty else { continue }

            // Expand counters in names now, but keep EQU bodies verbatim.
            // Expressions substitute counters in the context of each use.
            var scanner = LineScanner(code)
            var opcodeToken: String? = nil

            while let rawWord = scanner.peekWord() {
                let word = Repetition.substitute(rawWord, counters: loops.counters)
                let upper = word.uppercased()
                let baseOpcode = upper.split(separator: ".").first.map(String.init) ?? upper
                // Dialect-aware so token recognition has one rule (today the
                // overload never changes nil-ness, but keep them in lockstep).
                if Opcode.parse(baseOpcode, dialect: effectiveDialect) != nil || ["ORG", "END", "EQU", "FOR", "ROF"].contains(upper) {
                    opcodeToken = word
                    scanner.consumeWord()
                    break
                }
                if upper == "PIN" {
                    fail(lineNo, "\(upper) is not supported by this assembler")
                    break
                }
                // Not an opcode/pseudo-op: it's a label.
                var label = word
                if label.hasSuffix(":") { label = String(label.dropLast()) }
                if isValidIdentifier(label) {
                    // Labels are case-SENSITIVE (V9 confirmed: pMARS treats
                    // Foo and foo as distinct symbols).
                    pending.append((label, lineNo))
                    scanner.consumeWord()
                } else {
                    fail(lineNo, "unrecognized token '\(word)'")
                    opcodeToken = nil
                    break
                }
            }

            guard let opToken = opcodeToken else { continue }

            let rest = scanner.remainder().trimmingCharacters(in: .whitespaces)
            let upperOp = opToken.uppercased()

            switch upperOp {
            case "FOR", "ROF":
                // A counter may be the last label on the preceding line.
                let counter = upperOp == "FOR" ? pending.popLast()?.name : nil
                commitLabels()
                do {
                    if upperOp == "ROF" {
                        try loops.finish(next: &next)
                    } else {
                        if let name = counter, labels[name] != nil || equs[name] != nil ||
                            predefined[name] != nil || name == "CURLINE" {
                            throw ExpressionError(message: "duplicate counter '\(name)'")
                        }
                        let count = try evaluate(rest, context(location, relative: true))
                        try loops.begin(line: lineNo, counter: counter, count: count)
                    }
                } catch let error as ExpressionError {
                    fail(lineNo, "\(upperOp): \(error.message)")
                    return AssemblyResult(warrior: nil, diagnostics: diagnostics)
                } catch {
                    fail(lineNo, "FOR: invalid expression")
                    return AssemblyResult(warrior: nil, diagnostics: diagnostics)
                }

            case "ORG", "END":
                commitLabels()
                if upperOp == "ORG" && effectiveDialect == .icws88 {
                    fail(lineNo, "ORG is not part of ICWS'88. Use END with the starting label instead.")
                    continue
                }
                if !rest.isEmpty {
                    parsed.append((.start(line: lineNo, directive: upperOp, expr: rest), location))
                } else if upperOp == "ORG" {
                    fail(lineNo, "ORG requires an operand")
                }
                if upperOp == "END" { ended = true }

            case "EQU":
                guard !pending.isEmpty else {
                    fail(lineNo, "EQU requires a label. Multiline EQU definitions are unsupported.")
                    continue
                }
                defer { pending.removeAll(keepingCapacity: true) }
                do {
                    // Validate even unused definitions, but preserve grouping
                    // exactly as typed for substitution at the use site.
                    // Validate concatenated names with a placeholder. Actual
                    // counter bindings belong to each use site.
                    let body = rest.first.flatMap(AddressMode.parse) == nil ? rest : String(rest.dropFirst())
                    _ = try ExpressionParser.parse(body.replacingOccurrences(
                        of: #"(?<=[\w])&(?=[A-Za-z_])"#, with: "_", options: .regularExpression))
                    // All preceding labels, including those on separate
                    // lines, alias the same single-line definition.
                    for label in pending where canDefine(label.name, line: label.line) {
                        equs[label.name] = rest
                    }
                } catch let e as ExpressionError {
                    fail(lineNo, "EQU: \(e.message)")
                } catch {
                    fail(lineNo, "EQU: invalid expression")
                }

            default:
                commitLabels()
                let parts = upperOp.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
                guard let opcode = Opcode.parse(parts[0], dialect: effectiveDialect) else {
                    fail(lineNo, "unknown opcode '\(opToken)'")
                    continue
                }
                var modifier: Modifier? = nil
                if parts.count == 2 {
                    guard let m = Modifier.parse(parts[1]) else {
                        fail(lineNo, "unknown modifier '.\(parts[1])'")
                        continue
                    }
                    modifier = m
                } else if parts.count > 2 {
                    fail(lineNo, "malformed opcode '\(opToken)'")
                    continue
                }

                var operands: [String] = []
                var operandError = false
                if !rest.isEmpty {
                    let fields = rest.split(separator: ",", omittingEmptySubsequences: false)
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                    if fields.count > 2 {
                        fail(lineNo, "too many operands")
                        continue
                    }
                    for field in fields {
                        guard !field.isEmpty else {
                            fail(lineNo, "empty operand")
                            operandError = true
                            break
                        }
                        operands.append(field)
                    }
                }
                guard !operandError else { continue }
                parsed.append((.instruction(
                    line: lineNo, opcode: opcode, mnemonic: parts[0],
                    modifier: modifier, operands: operands), location))
                instructionCount += 1
                if loops.openLine != nil && instructionCount > config.maxLength {
                    fail(lineNo, "FOR exceeds the warrior limit (max length is \(config.maxLength))")
                    return AssemblyResult(warrior: nil, diagnostics: diagnostics)
                }
            }
        }

        commitLabels()
        if !ended, let line = loops.openLine { fail(line, "FOR without a matching ROF") }

        // ---- Pass B: evaluate & emit --------------------------------------

        // Assertions, like FOR counts, use the current instruction offset.
        for entry in asserts {
            do {
                let value = try evaluate(entry.expr, context(entry.location, relative: true))
                if value == 0 {
                    fail(entry.line, ";assert failed for this configuration (core size \(config.coreSize))")
                }
            } catch let e as ExpressionError {
                fail(entry.line, ";assert: \(e.message)")
            } catch {
                fail(entry.line, ";assert: evaluation failed")
            }
        }

        var code: [Instruction] = []
        // Parallel to `code`: the 1-based source line each instruction came
        // from. Appended ONLY beside the single code.append below — the
        // error `continue`s in the instruction arm skip both, so the arrays
        // cannot desync.
        var sourceLines: [Int] = []
        var orgOffset = 0
        var startLine = 1
        var sawOrg = false

        for (record, location) in parsed {
            switch record {
            case .start(let line, let directive, let expr):
                do {
                    // pMARS 0.9.4 uses an END operand only when the last ORG
                    // resolved to zero or was absent. Still validate the operand.
                    let rawOffset = try evaluate(expr, context(location, relative: false))
                    let offset = config.norm(rawOffset)
                    if directive == "ORG" {
                        if sawOrg { warn(line, "multiple ORG directives; last one wins") }
                        sawOrg = true
                        orgOffset = offset
                        startLine = line
                    } else if orgOffset == 0 {
                        orgOffset = offset
                        startLine = line
                    } else if rawOffset != 0 {
                        warn(line, "nonzero ORG takes precedence over the END address")
                    }
                } catch let e as ExpressionError {
                    fail(line, "\(directive): \(e.message)")
                } catch {
                    fail(line, "\(directive): evaluation failed")
                }

            case .instruction(let line, let opcode, let mnemonic, let explicitModifier, let operands):

                // Missing-operand completion (V9 confirmed): single-operand
                // forms are legal ONLY for DAT/JMP/SPL/NOP. DAT's operand
                // lands in B (A = #0); the others land in A (B = $0). Bare
                // operands always default to '$' — no dialect coercion (the
                // '88 validity check then rejects direct DAT operands, as
                // pMARS does).
                let a: String
                let b: String
                switch operands.count {
                case 0:
                    fail(line, "\(mnemonic) requires operands")
                    continue
                case 1:
                    guard [Opcode.dat, .jmp, .spl, .nop].contains(opcode) else {
                        fail(line, "\(mnemonic) requires two operands (the single-operand form is only legal for DAT, JMP, SPL, NOP)")
                        continue
                    }
                    a = opcode == .dat ? "#0" : operands[0]
                    b = opcode == .dat ? operands[0] : "$0"
                default:
                    a = operands[0]
                    b = operands[1]
                }

                // An EQU may provide the addressing mode as well as the
                // expression. Determine it after substitution, exactly once.
                let ctx = context(location, relative: true)
                func operand(_ field: String) throws -> (AddressMode, Int) {
                    var text = try expandedExpression(field, ctx: ctx)
                    let mode = text.first.flatMap(AddressMode.parse)
                    if mode != nil { text.removeFirst() }
                    return (mode ?? .direct, config.norm(try evaluateExpanded(text, ctx)))
                }
                let aMode, bMode: AddressMode
                let aValue, bValue: Int
                do {
                    (aMode, aValue) = try operand(a)
                    (bMode, bValue) = try operand(b)
                } catch let e as ExpressionError {
                    fail(line, e.message)
                    continue
                } catch {
                    fail(line, "operand evaluation failed")
                    continue
                }

                // Default modifier per engine-spec §5.4 (⚠︎VERIFY V6).
                let modifier = explicitModifier ?? defaultModifier(opcode: opcode, aMode: aMode, bMode: bMode)

                // Dialect validation. The P-space gate deliberately lives only
                // in the '94 arm: under '88, LDP/STP fail the mnemonic check
                // with an accurate message — "enable P-space" would be false
                // advice there.
                switch effectiveDialect {
                case .icws88:
                    if let violation = DialectRules.icws88Violation(
                        mnemonic: mnemonic, opcode: opcode,
                        aMode: aMode, bMode: bMode,
                        hadExplicitModifier: explicitModifier != nil
                    ) {
                        fail(line, violation)
                        continue
                    }
                case .dewdney84:
                    // No P-space gate: LDP/STP already fail the mnemonic
                    // check, same reasoning as the '88 arm above.
                    if let violation = DialectRules.dewdney84Violation(
                        mnemonic: mnemonic, opcode: opcode,
                        aMode: aMode, bMode: bMode,
                        hadExplicitModifier: explicitModifier != nil
                    ) {
                        fail(line, violation)
                        continue
                    }
                case .icws94:
                    if (opcode == .ldp || opcode == .stp) && !config.pspaceEnabled {
                        fail(line, "\(opcode.mnemonic) requires P-space, which is disallowed for this battle (enable it in the battle configuration)")
                        continue
                    }
                    // The historicals assemble under '94 (so ;redcode-94 load
                    // files containing them round-trip) but are flagged: they
                    // exist for the Dewdney book dialect only.
                    if opcode == .djz || opcode == .jmg {
                        warn(line, "\(opcode.mnemonic) is a Dewdney-dialect opcode — not ICWS'94, and not portable to pMARS")
                    }
                }

                code.append(Instruction(opcode, modifier, aMode, aValue, bMode, bValue))
                sourceLines.append(line)
            }
        }

        // Whole-warrior validation.
        if code.isEmpty {
            fail(lines.count, "warrior contains no instructions")
        }
        if code.count > config.maxLength {
            fail(lines.count, "warrior is \(code.count) instructions; max length is \(config.maxLength)")
        }
        if !code.isEmpty && !(0..<code.count).contains(orgOffset) {
            fail(startLine, "start address \(orgOffset) is outside the warrior (0..\(code.count - 1))")
        }

        guard !diagnostics.contains(where: { $0.severity == .error }) else {
            return AssemblyResult(warrior: nil, diagnostics: diagnostics)
        }
        let warrior = AssembledWarrior(
            metadata: metadata, dialect: effectiveDialect, code: code, orgOffset: orgOffset,
            sourceLines: sourceLines)
        return AssemblyResult(warrior: warrior, diagnostics: diagnostics)
    }

    /// Throwing convenience for callers that just want a warrior or an error.
    public static func assembleOrThrow(
        _ source: String,
        config: BattleConfig,
        dialect: Dialect? = nil,
        warriorCount: Int = 2,
        rounds: Int = 1
    ) throws -> AssembledWarrior {
        let result = assemble(
            source, config: config, dialect: dialect,
            warriorCount: warriorCount, rounds: rounds)
        guard let warrior = result.warrior else {
            throw AssemblyError(diagnostics: result.diagnostics)
        }
        return warrior
    }

    /// Default modifier table per engine-spec §5.4 (V6 confirmed against
    /// pMARS load listings: NOP defaults .F alongside DAT, not .B).
    static func defaultModifier(opcode: Opcode, aMode: AddressMode, bMode: AddressMode) -> Modifier {
        let aImmediate = aMode == .immediate
        let bImmediate = bMode == .immediate
        switch opcode {
        case .dat, .nop:
            return .f
        case .mov, .seq, .sne:
            if aImmediate { return .ab }
            if bImmediate { return .b }
            return .i
        case .add, .sub, .mul, .div, .mod:
            if aImmediate { return .ab }
            if bImmediate { return .b }
            return .f
        case .slt, .ldp, .stp:
            return aImmediate ? .ab : .b
        case .jmp, .jmz, .jmn, .djn, .spl, .djz, .jmg:
            return .b
        }
    }
}

private func isValidIdentifier(_ s: String) -> Bool {
    guard let first = s.first, first.isLetter || first == "_" else { return false }
    return s.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
}

/// Minimal word scanner for peeling labels/opcodes off a code line.
private struct LineScanner {
    private let chars: [Character]
    private var pos = 0

    init(_ text: String) {
        chars = Array(text)
    }

    private func wordRange(from start: Int) -> (start: Int, end: Int)? {
        var i = start
        while i < chars.count, chars[i].isWhitespace { i += 1 }
        guard i < chars.count else { return nil }
        var j = i
        while j < chars.count, !chars[j].isWhitespace {
            j += 1
            if chars[j - 1] == ":" { break }
        }
        return (i, j)
    }

    func peekWord() -> String? {
        guard let range = wordRange(from: pos) else { return nil }
        return String(chars[range.start..<range.end])
    }

    mutating func consumeWord() {
        guard let range = wordRange(from: pos) else { return }
        pos = range.end
    }

    func remainder() -> String {
        pos < chars.count ? String(chars[pos...]) : ""
    }
}
