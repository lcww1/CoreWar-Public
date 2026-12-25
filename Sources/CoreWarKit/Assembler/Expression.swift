/// Redcode operand expressions per engine-spec.md §7:
/// integers, symbols, `+ - * / %`, unary minus/plus/not, parentheses — plus
/// comparison (`== != < > <= >=`) and logical (`&& ||`) operators yielding
/// 0/1, chiefly for `;assert`. pMARS gives all comparisons equal precedence.

indirect enum ExprNode: Hashable, Sendable {
    case number(Int)
    case symbol(String)
    case negate(ExprNode)
    case logicalNot(ExprNode)
    case add(ExprNode, ExprNode)
    case subtract(ExprNode, ExprNode)
    case multiply(ExprNode, ExprNode)
    case divide(ExprNode, ExprNode)
    case modulo(ExprNode, ExprNode)
    case compare(ComparisonOp, ExprNode, ExprNode)
    case logicalAnd(ExprNode, ExprNode)
    case logicalOr(ExprNode, ExprNode)
}

enum ComparisonOp: Hashable, Sendable {
    case equal, notEqual, less, greater, lessOrEqual, greaterOrEqual
}

struct ExpressionError: Error {
    let message: String
}

/// Recursive-descent parser over a single operand/expression string.
struct ExpressionParser {
    private let chars: [Character]
    private var pos = 0
    private var nesting = 0
    private var terms = 0

    init(_ text: String) {
        chars = Array(text)
    }

    static func parse(_ text: String) throws -> ExprNode {
        var parser = ExpressionParser(text)
        let node = try parser.parseLogicalOr()
        parser.skipWhitespace()
        guard parser.pos == parser.chars.count else {
            throw ExpressionError(message: "unexpected '\(parser.chars[parser.pos])' in expression")
        }
        return node
    }

    private mutating func skipWhitespace() {
        while pos < chars.count, chars[pos].isWhitespace { pos += 1 }
    }

    /// Peek-and-consume for multi-character operators.
    private mutating func match(_ token: String) -> Bool {
        skipWhitespace()
        let tokenChars = Array(token)
        guard pos + tokenChars.count <= chars.count else { return false }
        for (offset, c) in tokenChars.enumerated() where chars[pos + offset] != c {
            return false
        }
        pos += tokenChars.count
        return true
    }

    private mutating func parseLogicalOr() throws -> ExprNode {
        var lhs = try parseLogicalAnd()
        while match("||") {
            lhs = .logicalOr(lhs, try parseLogicalAnd())
        }
        return lhs
    }

    private mutating func parseLogicalAnd() throws -> ExprNode {
        var lhs = try parseComparison()
        while match("&&") {
            lhs = .logicalAnd(lhs, try parseComparison())
        }
        return lhs
    }

    private mutating func parseComparison() throws -> ExprNode {
        var lhs = try parseAdditive()
        while true {
            if match("==") { lhs = .compare(.equal, lhs, try parseAdditive()) }
            else if match("!=") { lhs = .compare(.notEqual, lhs, try parseAdditive()) }
            else if match("<=") { lhs = .compare(.lessOrEqual, lhs, try parseAdditive()) }
            else if match(">=") { lhs = .compare(.greaterOrEqual, lhs, try parseAdditive()) }
            else if match("<") { lhs = .compare(.less, lhs, try parseAdditive()) }
            else if match(">") { lhs = .compare(.greater, lhs, try parseAdditive()) }
            else { return lhs }
        }
    }

    private mutating func parseAdditive() throws -> ExprNode {
        var lhs = try parseMultiplicative()
        while true {
            skipWhitespace()
            guard pos < chars.count else { return lhs }
            switch chars[pos] {
            case "+":
                pos += 1
                lhs = .add(lhs, try parseMultiplicative())
            case "-":
                pos += 1
                lhs = .subtract(lhs, try parseMultiplicative())
            default:
                return lhs
            }
        }
    }

    private mutating func parseMultiplicative() throws -> ExprNode {
        var lhs = try parseUnary()
        while true {
            skipWhitespace()
            guard pos < chars.count else { return lhs }
            switch chars[pos] {
            case "*":
                pos += 1
                lhs = .multiply(lhs, try parseUnary())
            case "/":
                pos += 1
                lhs = .divide(lhs, try parseUnary())
            case "%":
                pos += 1
                lhs = .modulo(lhs, try parseUnary())
            default:
                return lhs
            }
        }
    }

    private mutating func parseUnary() throws -> ExprNode {
        // Bound recursion before descending and the size of left-deep expressions.
        guard nesting < 64, terms < 256 else {
            throw ExpressionError(message: "expression too complex")
        }
        nesting += 1
        terms += 1
        defer { nesting -= 1 }
        skipWhitespace()
        guard pos < chars.count else {
            throw ExpressionError(message: "expression ended unexpectedly")
        }
        switch chars[pos] {
        case "-":
            pos += 1
            return .negate(try parseUnary())
        case "!":
            pos += 1
            return .logicalNot(try parseUnary())
        case "+":
            pos += 1
            return try parseUnary()
        case "(":
            pos += 1
            let inner = try parseLogicalOr()
            skipWhitespace()
            guard pos < chars.count, chars[pos] == ")" else {
                throw ExpressionError(message: "missing ')'")
            }
            pos += 1
            return inner
        default:
            return try parsePrimary()
        }
    }

    private mutating func parsePrimary() throws -> ExprNode {
        skipWhitespace()
        guard pos < chars.count else {
            throw ExpressionError(message: "expression ended unexpectedly")
        }
        let c = chars[pos]
        if c.isNumber {
            var digits = ""
            while pos < chars.count, chars[pos].isNumber {
                digits.append(chars[pos])
                pos += 1
            }
            guard let value = Int(digits) else {
                throw ExpressionError(message: "number '\(digits)' out of range")
            }
            return .number(value)
        }
        if c.isLetter || c == "_" {
            var name = ""
            while pos < chars.count, chars[pos].isLetter || chars[pos].isNumber || chars[pos] == "_" {
                name.append(chars[pos])
                pos += 1
            }
            return .symbol(name)
        }
        throw ExpressionError(message: "unexpected '\(c)' in expression")
    }
}

/// Symbol environment for expression evaluation.
/// Resolution order: EQU → label → predefined (engine-spec §7).
/// Labels resolve relative to the current instruction except for ORG and END,
/// which use absolute offsets into the assembled warrior.
struct EvalContext {
    let labels: [String: Int]      // label → absolute instruction offset
    let equs: [String: String]
    let predefined: [String: Int]
    let currentOffset: Int
    let labelsAreRelative: Bool
    let counters: [String: Int]
    let work: ExpressionWork
}

/// Bound cumulative substitution as well as each expression. A short nested
/// loop can otherwise request thousands of individually legal EQU expansions.
final class ExpressionWork {
    var remaining = 1_048_576
}

/// pMARS substitutes an expression EQU as text. Inserting a pre-parsed
/// subtree instead would silently add parentheses around every definition.
/// Cap work *during* expansion, before a cycle or doubling chain can grow.
func expandedExpression(_ source: String, ctx: EvalContext) throws -> String {
    var result = ""
    var budget = 16_384
    func append(_ raw: String, depth: Int) throws {
        guard depth < 64, raw.utf8.count <= budget else {
            throw ExpressionError(message: "expression too complex or circular EQU definition")
        }
        guard raw.utf8.count <= ctx.work.remaining else {
            throw ExpressionError(message: "expression expansion limit exceeded")
        }
        let text = Repetition.substitute(raw, counters: ctx.counters)
        let cost = max(raw.utf8.count, text.utf8.count)
        guard cost <= budget, cost <= ctx.work.remaining else {
            throw ExpressionError(message: "expression expansion limit exceeded")
        }
        budget -= cost
        ctx.work.remaining -= cost
        var rest = text[...]
        while let first = rest.first {
            if first.isLetter || first == "_" {
                let token = rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                if let definition = ctx.equs[String(token)] {
                    try append(definition, depth: depth + 1)
                } else {
                    result.append(contentsOf: token)
                }
                rest = rest[token.endIndex...]
            } else {
                result.append(rest.removeFirst())
            }
        }
    }
    try append(source, depth: 0)
    return result
}

func evaluate(_ source: String, _ ctx: EvalContext) throws -> Int {
    try evaluateExpanded(expandedExpression(source, ctx: ctx), ctx)
}

func evaluateExpanded(_ source: String, _ ctx: EvalContext) throws -> Int {
    let root = try ExpressionParser.parse(source)
    var remaining = 4096
    func checked(_ result: (partialValue: Int, overflow: Bool)) throws -> Int {
        guard !result.overflow else { throw ExpressionError(message: "integer overflow in expression") }
        return result.partialValue
    }

    func visit(_ node: ExprNode, depth: Int) throws -> Int {
        guard depth < 64, remaining > 0 else {
            throw ExpressionError(message: "expression too complex or circular EQU definition")
        }
        remaining -= 1
        func value(_ child: ExprNode) throws -> Int {
            try visit(child, depth: depth + 1)
        }
        switch node {
        case .number(let n):
            return n
        case .symbol(let name):
            // Symbols are case-SENSITIVE (V9 confirmed against pMARS: Foo and
            // foo are distinct; predefined constants are uppercase).
            if let offset = ctx.labels[name] {
                return ctx.labelsAreRelative ? offset - ctx.currentOffset : offset
            }
            if name == "CURLINE" { return ctx.currentOffset }
            if let value = ctx.predefined[name] {
                return value
            }
            throw ExpressionError(message: "undefined symbol '\(name)'")
        case .negate(let inner):
            return try checked(0.subtractingReportingOverflow(value(inner)))
        case .logicalNot(let inner):
            return try value(inner) == 0 ? 1 : 0
        case .add(let l, let r):
            return try checked(value(l).addingReportingOverflow(value(r)))
        case .subtract(let l, let r):
            return try checked(value(l).subtractingReportingOverflow(value(r)))
        case .multiply(let l, let r):
            return try checked(value(l).multipliedReportingOverflow(by: value(r)))
        case .divide(let l, let r):
            let divisor = try value(r)
            guard divisor != 0 else { throw ExpressionError(message: "division by zero in expression") }
            return try checked(value(l).dividedReportingOverflow(by: divisor))
        case .modulo(let l, let r):
            let divisor = try value(r)
            guard divisor != 0 else { throw ExpressionError(message: "modulo by zero in expression") }
            return try checked(value(l).remainderReportingOverflow(dividingBy: divisor))
        case .compare(let op, let l, let r):
            let lhs = try value(l)
            let rhs = try value(r)
            let result: Bool
            switch op {
            case .equal: result = lhs == rhs
            case .notEqual: result = lhs != rhs
            case .less: result = lhs < rhs
            case .greater: result = lhs > rhs
            case .lessOrEqual: result = lhs <= rhs
            case .greaterOrEqual: result = lhs >= rhs
            }
            return result ? 1 : 0
        case .logicalAnd(let l, let r):
            // pMARS evaluates both operands even if the first determines
            // the result. Preserve diagnostics in the right-hand side.
            let lhs = try value(l)
            let rhs = try value(r)
            return lhs != 0 && rhs != 0 ? 1 : 0
        case .logicalOr(let l, let r):
            let lhs = try value(l)
            let rhs = try value(r)
            return lhs != 0 || rhs != 0 ? 1 : 0
        }
    }
    return try visit(root, depth: 0)
}
