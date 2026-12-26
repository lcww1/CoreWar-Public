import Foundation
import Testing
import CoreWarKit
@testable import CoreWarUI

/// Optional external oracle. Set PMARS to the absolute path of a local pMARS
/// command-line binary. Nothing is downloaded or linked into the application.
@Suite struct PMARSComparisonTests {
    private static let executable = ProcessInfo.processInfo.environment["PMARS"]

    private func runPMARS(_ arguments: [String], in directory: URL,
                          expectingRejection: Bool = false, commands: String? = nil) throws -> String {
        let binary = try #require(Self.executable)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.currentDirectoryURL = directory
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        if let commands {
            let input = Pipe()
            process.standardInput = input
            input.fileHandleForWriting.write(Data(commands.utf8))
            input.fileHandleForWriting.closeFile()
        }
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        try #require(process.terminationReason == .exit, "\(output)")
        try #require((process.terminationStatus != 0) == expectingRejection, "\(output)")
        return output
    }

    @Test(.enabled(if: executable != nil))
    func assemblyDiagnostics() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("diagnostic.red")
        for (dialect, statement, accepted) in [
            ("88", "dat #0\nstart jmp 0\nend start", true),
            ("88", "org start\ndat #0\nstart jmp 0", false),
            ("94", "dat 0 && missing", false),
            ("94", "dat 1 || 1/0", false),
            ("94", "i for 1\ndat 1&i\nrof", false),
            ("94", "CURLINE dat 0", false),
            ("94", "start dat 0\n;assert start==0", false),
            ("94", "count for 2\nv&count equ count\nrof\ndat v01,v02", false)
        ] {
            let source = ";redcode-\(dialect)\n;assert 1\n\(statement)\n"
            try Data(source.utf8).write(to: file)
            let arguments = dialect == "88" ? ["-A", "-8", file.path] : ["-A", file.path]
            _ = try runPMARS(arguments, in: directory, expectingRejection: !accepted)
            let actual = Assembler.assemble(source, config: .standard, warriorCount: 1)
            #expect((actual.warrior != nil) == accepted, "\(source)")
        }
    }

    /// A duel can mask an incorrect modifier, expression or starting address.
    /// Compare the assembled fields themselves, including pMARS's signed offsets.
    @Test(.enabled(if: executable != nil))
    func assembledListings() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("listing.red")
        let precedence = """
        ;redcode-94
        ;assert 1
        dist EQU 2+3
        twice EQU 2*dist
        grouped EQU (2+3)
        ORG 1
        ADD #2*dist,0
        ADD #2*grouped,0
        ADD #twice,0
        ADD #20/dist,0
        ADD #10-dist,0
        END 0
        """
        let loops = [
            "I for 2\nMOV.I #I,1\nrof",
            "dat 0\nfor MAXLENGTH-CURLINE\ndat #CURLINE\nrof",
            "n equ 1+2\nx for n\ndat #x, #x*2\nrof",
            "i for 2\nj for i\np&i&j:dat i,j\nrof\nrof\njmp p0201",
            "for 0\n;assert 0\nfor 4\ninvalid!\nrof\nrof\njmp 0",
            "for -1\ndat 1\nrof\nfor CORESIZE==8000\njmp 0\nrof",
            "org hit02\nbase i for 3\nhit&i mov #i,base\nrof",
            "k01 equ #3\nk02 equ <9\nt equ k&i\ni for 2\nmov t,0\nrof",
            "dat 0\ni\nfor 2\ndat i\nrof\norg CURLINE-1",
            "dat 0\na dat 1\nfor -a\ndat 2\nrof",
            "x equ i+CURLINE\ni for 3\ndat x\nrof",
            "count for 2\noffset&count equ count+2\nrof\ncount for 2\ndat offset01,offset02\nrof",
            "first\nsecond third equ #3\ndat first,second\ndat third",
            "start dat 2==1<2,1<2==1\n;assert start==-1\nfor 2==1<2\ndat 2==(1<2)\n;assert start==-2\nrof",
            "org CORESIZE+1\ndat 0\njmp 0",
            "i for 2\ni&i dat i\nrof\njmp i01",
            "flag equ !0\nfor flag && !!1\ndat !0+1,!(0+1)\nrof",
            "org CORESIZE\ndat 0\njmp 0\nend 1-CORESIZE"
        ].map { ";redcode-94\n;assert 1\n" + $0 + "\n" }
        for source in Library.entries.map(\.source) + [precedence] + loops {
            try Data(source.utf8).write(to: file)
            let output = try runPMARS(["-A", file.path], in: directory)
            let listing = output.split(whereSeparator: \.isNewline)
                .drop(while: { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("ORG") })
            try #require(!listing.isEmpty, "pMARS produced no listing for \(source)")
            let actual = try Assembler.assembleOrThrow(source, config: .standard, warriorCount: 1)
            let expected = try Assembler.assembleOrThrow(listing.joined(separator: "\n"), config: .standard)
            #expect(actual.orgOffset == expected.orgOffset, "\(source)")
            #expect(actual.code == expected.code, "\(source)")
        }
    }

    @Test(.enabled(if: executable != nil))
    func fixedPlacementsAndBoundaryCases() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }

        func compare(_ first: String, _ second: String, _ config: BattleConfig,
                     distance: Int, rounds: Int = 1) throws {
            let sources = [first, second]
            let files = try sources.enumerated().map { i, source in
                let file = directory.appendingPathComponent("w\(i).red")
                try Data(source.utf8).write(to: file)
                return file.path
            }
            let output = try runPMARS([
                "-b", "-s", String(config.coreSize), "-p", String(config.maxProcesses),
                "-l", String(config.maxLength), "-d", String(config.minSeparation),
                "-c", String(config.maxCycles), "-F", String(distance), "-r", String(rounds)
            ] + files, in: directory)
            let results = try #require(output.split(whereSeparator: \.isNewline)
                .first { $0.hasPrefix("Results:") }, "\(output)")
            let expected = results.split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
            try #require(expected.count == 3)

            let pair = try sources.map {
                try Assembler.assembleOrThrow($0, config: config, rounds: rounds)
            }
            var runner = MatchRunner(warriors: pair, config: config, seed: 42)
            var counts = [0, 0, 0]
            for _ in 0..<rounds {
                let outcome = try runner.nextRound(addresses: [0, distance]).outcome
                counts[outcome.survivors.count == 1 ? outcome.survivors[0] : 2] += 1
            }
            #expect(counts == expected, "\(pair.map(\.displayName)), M=\(config.coreSize), d=\(distance), cycles=\(config.maxCycles), rounds=\(rounds)")
        }

        // A minimum separation of 40 in 80 cells fixes every round's placement.
        for target in BitTrial.targets {
            for rule in BitTrial.Rule.allCases {
                for base in BitTrial.bases {
                    let code = try BitTrial(target: target, base: base, rule: rule).programs()
                    try compare(code[0], code[1], BitTrial.config, distance: 40, rounds: BitTrial.rounds)
                }
            }
        }

        for target in HitTrial.targets {
            for shot in HitTrial.shots {
                let trial = HitTrial(target: target, shot: shot)
                let code = try trial.programs()
                try compare(code[0], code[1], trial.config, distance: RingTrial.marker)
            }
        }

        for size in RingTrial.sizes {
            for spacing in RingTrial.spacings {
                let trial = RingTrial(size: size, spacing: spacing)
                let code = try trial.programs()
                try compare(code[0], code[1], trial.config, distance: RingTrial.marker)
            }
        }

        for stride in FangTrial.strides {
            for start in FangTrial.starts {
                let code = try FangTrial(stride: stride, start: start).programs()
                try compare(code[0], code[1], FangTrial.config, distance: start)
            }
        }

        // Stop just after the selected Gemini landing, or on early death.
        for plan in GeminiTrial.Plan.allCases {
            for goal in GeminiTrial.hops {
                let trial = GeminiTrial(plan: plan, goal: goal)
                let code = try trial.programs()
                try compare(code[0], code[1], trial.config, distance: GeminiTrial.idle)
            }
        }

        // The 73-turn Seeker challenge ends at the first possible Mice split.
        for stride in SeekerTrial.strides {
            for base in SeekerTrial.bases {
                let code = try SeekerTrial(stride: stride, base: base).programs()
                try compare(code[0], code[1], SeekerTrial.config, distance: base)
            }
        }

        // Three launch instructions against each Clock deadline.
        for launch in ImpTrial.Launch.allCases {
            for ticks in ImpTrial.ticks {
                let code = ImpTrial(launch, deadline: ticks).programs
                try compare(code[0], code[1], ImpTrial.config, distance: ImpTrial.clock)
            }
        }

        // The course fixes Dwarf at 3413. pMARS rotates both starts by -3413.
        for stride in [4, 5] {
            let dwarf = Scenarios.dwarfSource.replacingOccurrences(of: "#4,", with: "#\(stride),")
            for start in 4289...4294 {
                try compare(dwarf, Scenarios.impSource, .standard, distance: start - 3413)
            }
        }

        for config in [BattleConfig.standard, .tiny] {
            for distance in [config.minSeparation, config.coreSize / 3, config.coreSize / 2] {
                for (i, first) in Library.entries.enumerated() {
                    for second in Library.entries.dropFirst(i + 1) {
                        try compare(first.source, second.source, config, distance: distance)
                    }
                }
            }
        }

        // Each branch has a different outcome against a stationary opponent.
        // pMARS varies placement in matches, so keep all accesses local.
        let conditional = """
        ;redcode-94
        ;assert WARRIORS == 2
        for ROUNDS > 1
        jmp 0
        rof
        dat 0
        """
        for rounds in [1, 3] {
            try compare(conditional, "jmp 0", .tiny, distance: 300, rounds: rounds)
        }
        let indexed = "org go03\ni for 3\ngo&i jmp go&i\nrof\n"
        try compare(indexed, "dat 0", .standard, distance: 4000)

        // Rotate the two seed-42 lesson placements together so W1 is at zero.
        for stride in [4, 5] {
            let dwarf = Scenarios.dwarfSource.replacingOccurrences(of: "#4", with: "#\(stride)")
            try compare(dwarf, Scenarios.impSource, .standard, distance: 4291 - 3413)
        }

        // With -r pMARS can vary later placements. These independent timers
        // have no cross-warrior reads or writes, so only turn order matters.
        for limit in 1...3 {
            var config = BattleConfig.standard
            config.maxCycles = limit
            let timer = String(repeating: "NOP 0\n", count: limit - 1) + "DAT 0,0"
            try compare(timer, "JMP 0", config, distance: 4000, rounds: 2)
        }
        var config = BattleConfig.standard
        config.maxCycles = 5
        // The pointer targets itself. For two-field tests the other field
        // starts at one so it decrements to zero in both implementations.
        for (opcode, pointer) in [
            ("DJN.B $2, >0", "DAT 0,0"), ("DJN.B $2, >3", "DAT 0,0"),
            ("DJN.A $2, }3", "DAT 0,0"), ("DJN.AB $2, >3", "DAT 0,0"),
            ("DJN.BA $2, }3", "DAT 0,0"), ("DJN.F $2, >3", "DAT 1,0"),
            ("DJN.X $2, }3", "DAT 0,1"), ("DJN.I $2, >3", "DAT 1,0")
        ] {
            try compare(opcode + "\nDAT 0,0\nJMP 0\n" + pointer, "JMP 0", config, distance: 4000)
        }

        // Round one ties. Later rounds depend on an explicit STP write
        // or on the survivor count written by the coordinator into cell 0.
        config.pspaceEnabled = true
        config.maxCycles = 10
        try compare("LDP.AB #3, 1\nJMZ.B 2, #0\nDAT 0,0\nSTP.AB #1, #3\nJMP 0",
                    "JMP 0", config, distance: 4000, rounds: 3)
        try compare("LDP.AB #0, 1\nSEQ.B #2, #0\nJMP 0\nDAT 0,0",
                    "JMP 0", config, distance: 4000, rounds: 3)
    }

    private func debuggerTrace(_ sources: [String], config: BattleConfig,
                               distance: Int, count: Int, rounds: Int = 1) throws -> [String] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let commands = String(repeating: "step\n", count: count - 1) + "go\ngo\n"
        let files = try sources.enumerated().map { index, source in
            let file = directory.appendingPathComponent("w\(index).red")
            try Data(source.utf8).write(to: file)
            return file.path
        }
        let output = try runPMARS(["-b", "-e", "-s", String(config.coreSize),
            "-c", String(config.maxCycles), "-l", String(config.maxLength),
            "-d", String(config.minSeparation), "-p", String(config.maxProcesses),
            "-F", String(distance), "-r", String(rounds)] + files, in: directory, commands: commands)
        // cdb prints the next instruction before each step. Ignore
        // its extra display after the end-of-round notification.
        let trace = output.components(separatedBy: "End of round").first ?? ""
        return trace.replacingOccurrences(of: "(cdb)", with: "")
            .split(whereSeparator: \.isNewline).compactMap { line -> String? in
                let parts = line.split(whereSeparator: \.isWhitespace)
                guard let field = parts.first, let pc = Int(field) else { return nil }
                return "\(pc) " + parts.dropFirst().joined()
            }
    }

    // Every Fang trial ties at 14 turns, so a score alone cannot verify capture.
    @Test(.enabled(if: executable != nil && ProcessInfo.processInfo.environment["PMARS_CDB"] == "1"))
    func fangInstructionTraces() throws {
        for stride in FangTrial.strides {
            for start in FangTrial.starts {
                let trial = FangTrial(stride: stride, start: start)
                let actual = try debuggerTrace(trial.programs(), config: FangTrial.config,
                                               distance: start, count: 2 * FangTrial.config.maxCycles)
                let expected = try trial.run().frames.flatMap { [$0.fang, $0.imp] }.map {
                    "\($0.pc) " + $0.instruction.filter { !$0.isWhitespace }
                }
                #expect(actual == expected, "Fang stride \(stride), Imp start \(start)")
            }
        }
    }

    @Test(.enabled(if: executable != nil && ProcessInfo.processInfo.environment["PMARS_CDB"] == "1"))
    func ringInstructionTraces() throws {
        for size in RingTrial.sizes {
            for spacing in RingTrial.spacings {
                let trial = RingTrial(size: size, spacing: spacing)
                try compareRingTrace(trial.programs(), trial.config, "Ring size \(size), spacing \(spacing)")
            }
        }
    }

    @Test(.enabled(if: executable != nil && ProcessInfo.processInfo.environment["PMARS_CDB"] == "1"))
    func hitInstructionTraces() throws {
        for target in HitTrial.targets {
            for shot in HitTrial.shots {
                let trial = HitTrial(target: target, shot: shot)
                try compareRingTrace(trial.programs(), trial.config, "Target \(target), shot \(shot)")
            }
        }
    }

    @Test(.enabled(if: executable != nil && ProcessInfo.processInfo.environment["PMARS_CDB"] == "1"))
    func bitInstructionTraces() throws {
        for target in BitTrial.targets {
            for rule in BitTrial.Rule.allCases {
                for base in BitTrial.bases {
                    let trial = BitTrial(target: target, base: base, rule: rule)
                    var expected = [String]()
                    _ = try trial.run { expected.append(debuggerLine($0, size: BitTrial.config.coreSize)) }
                    let actual = try debuggerTrace(trial.programs(), config: BitTrial.config,
                                                   distance: 40, count: expected.count, rounds: BitTrial.rounds)
                    #expect(actual == expected, "Target \(target), \(rule.rawValue), base \(base)")
                }
            }
        }
    }

    private func debuggerLine(_ step: StepRecord, size: Int) -> String {
        var ir = step.instruction
        ir.aValue = DecodeLine.signed(ir.aValue, size)
        ir.bValue = DecodeLine.signed(ir.bValue, size)
        // cdb prints only the address for a blank DAT.F $0, $0.
        let op = ir == .background ? "" : ir.description.filter { !$0.isWhitespace }
        return "\(step.pc) " + op
    }

    private func compareRingTrace(_ sources: [String], _ config: BattleConfig, _ label: String) throws {
        let code = try sources.map {
            try Assembler.assembleOrThrow($0, config: config, warriorCount: 2)
        }
        let loaded = try Loader.place(code, config: config, addresses: [0, RingTrial.marker])
        var engine = Engine(config: config, warriors: loaded)
        let expected = engine.run(maxSteps: 2 * config.maxCycles).map { step in
            debuggerLine(step, size: config.coreSize)
        }
        let actual = try debuggerTrace(sources, config: config,
                                       distance: RingTrial.marker, count: expected.count)
        #expect(actual == expected, "\(label)")
    }
}
