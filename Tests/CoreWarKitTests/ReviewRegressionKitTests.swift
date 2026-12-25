import Testing
import CoreWarKit

@Suite struct ReviewRegressionKitTests {
    private func duel(_ first: String, _ second: String = "JMP 0",
                      cycles: Int = 5, start: Int = 0) throws -> Engine {
        var config = BattleConfig.standard
        config.maxCycles = cycles
        let pair = try [first, second].map { try Assembler.assembleOrThrow($0, config: config) }
        let loaded = try Loader.place(pair, config: config, addresses: [0, 4000])
        return Engine(config: config, warriors: loaded, startingSlot: start)
    }

    @Test func equKeepsOnlyExplicitParentheses() throws {
        // pMARS 0.9.4 -A. Nested definitions, two precedence levels, and
        // a reference in an assertion all use the same expansion rule.
        let source = """
        dist EQU 2+3
        twice EQU 2*dist
        grouped EQU (2+3)
        ;assert 2*dist == 7
        ADD #2*dist,0
        ADD #2*grouped,0
        ADD #twice,0
        ADD #20/dist,0
        ADD #10-dist,0
        END
        """
        let warrior = try Assembler.assembleOrThrow(source, config: .standard)
        #expect(warrior.code.map(\.aValue) == [7, 10, 7, 13, 11])
        let forward = try Assembler.assembleOrThrow("DAT #2*dist\ndist EQU 2+3", config: .standard)
        #expect(forward.code[0].bValue == 7)
        let cycle = Assembler.assemble("t EQU t\nDAT #t", config: .standard)
        #expect(cycle.errors.contains { $0.line == 2 && $0.message.contains("complex") })
    }

    @Test func assertionsMustBeStandaloneDirectives() throws {
        let warrior = try Assembler.assembleOrThrow(";assertion notes\nMOV 0,1 ;assert 0", config: .standard)
        #expect(warrior.code.count == 1)
        #expect(Assembler.assemble("  ;assert(0)\nJMP 0", config: .standard).warrior == nil)
    }

    @Test func rotatedLastTurnCounts() throws {
        var engine = try duel("DAT 0, 0", cycles: 1, start: 1)
        let turns = engine.run().map(\.warrior)
        #expect(turns == [1, 0])
        #expect(engine.outcome?.survivors == [1])
    }

    @Test func djnTestsDecrementedSnapshot() throws {
        var engine = try duel("DJN.B $2, >0\nDAT 0, 0\nJMP 0")
        let initial = engine
        let step = engine.step()
        let record = try #require(step)
        #expect(engine.core[0].bValue == 0)
        #expect(engine.queues[0].front == 2)
        engine.unstep(record)
        #expect(engine == initial)
    }

    @Test func acceptsWindowsLineEndings() {
        let source = ";redcode-94\r\n;name Test\r\nMOV 0, 1\r\nEND\r\n"
        let w = Assembler.assemble(source, config: .standard).warrior
        #expect(w?.sourceLines == [3])
        #expect(w?.metadata.name == "Test")
    }

    @Test func metadataEndsWithTheProgram() throws {
        for end in ["END", "eNd;done", "done: END start", "tag finished end 0"] {
            let source = """
            ;redcode-94
            ;name First
            ;author Alice
            ;origin\tTeaching example
            ;named labels appear here
            ;authorship notes
            ;original comments
            start MOV.I 0, 1 ; END appears only in a comment
            ;strategy copy one cell
            ;strategy repeat
            \(end)
            ;redcode-88
            ;name Second
            ;author Bob
            ;origin Other
            ;strategy unrelated
            """
            let metadata = Assembler.scanMetadata(source)
            #expect(metadata.name == "First")
            #expect(metadata.author == "Alice")
            #expect(metadata.origin == "Teaching example")
            #expect(metadata.strategy == "copy one cell\nrepeat")
            #expect(metadata.declaredDialect == .icws94)
            let warrior = try Assembler.assembleOrThrow(source, config: .standard)
            #expect(warrior.metadata == metadata)
            #expect(warrior.dialect == .icws94)
        }
    }

    @Test func orgAndEndMatchPMARS094StartAddresses() throws {
        let program = "DAT 0,0\nok JMP 0\nNOP 0"
        for (org, end, expected) in [
            ("ORG ok", "END", 1), ("ORG ok", "END 0", 1),
            ("ORG ok", "END 2", 1), ("ORG 0", "END 2", 2),
            ("", "END ok", 1), ("ORG 1\nORG 0", "END 2", 2),
            ("ORG CORESIZE+1", "END", 1), ("ORG CORESIZE", "END 2", 2),
            ("", "END 1-CORESIZE", 1)
        ] {
            let result = Assembler.assemble("\(org)\n\(program)\n\(end)", config: .standard)
            let warrior = try #require(result.warrior)
            #expect(warrior.orgOffset == expected)
        }
        let bad = Assembler.assemble("ORG ok\n\(program)\nEND unknown", config: .standard)
        #expect(bad.errors.contains { $0.line == 5 && $0.message.contains("undefined") })
        let outside = Assembler.assemble("ORG -1\n\(program)\nEND", config: .standard)
        #expect(outside.errors.contains { $0.line == 1 && $0.message.contains("outside") })
    }

    @Test func groupedAssertionsParse() {
        let source = ";assert (CORESIZE == 8000) && (WARRIORS == 2)\nJMP 0"
        #expect(Assembler.assemble(source, config: .standard).warrior != nil)
    }

    @Test func equCannotBeReusedAsLabel() {
        let source = "word EQU 99\nword MOV 0, word"
        #expect(Assembler.assemble(source, config: .standard).warrior == nil)
    }

    @Test func completePassSurvivesDeathOfRotatedStarterAndUndoesExactly() throws {
        var config = BattleConfig.nano
        config.maxCycles = 2
        let entries = try ["JMP 0", "DAT 0,0", "JMP 0", "JMP 0"].map {
            try Assembler.assembleOrThrow($0, config: config, warriorCount: 4)
        }
        let loaded = try Loader.place(entries, config: config, addresses: [0, 10, 20, 30])
        var engine = Engine(config: config, warriors: loaded, startingSlot: 1)
        let original = engine
        let steps = engine.run()
        #expect(steps.map(\.warrior) == [1, 2, 3, 0, 2, 3, 0])
        #expect(steps.map(\.cycle) == [0, 0, 0, 0, 1, 1, 1])
        #expect(engine.outcome?.survivors == [0, 2, 3])
        for step in steps.reversed() { engine.unstep(step) }
        #expect(engine == original)
        let repeated = engine.run()
        #expect(repeated == steps)
    }

    @Test func overflowIsALineDiagnosticForEveryOperator() {
        let minimum = "(-9223372036854775807-1)"
        for expression in ["9223372036854775807+1", "\(minimum)-1", "3037000500*3037000500",
                           "-\(minimum)", "\(minimum)/-1", "\(minimum)%-1"] {
            let result = Assembler.assemble(";name Big\nDAT #0, #\(expression)", config: .standard)
            #expect(result.warrior == nil)
            #expect(result.errors.contains { $0.line == 2 && $0.message.contains("overflow") })
        }
        #expect(Assembler.assemble("DAT #\(minimum)", config: .standard).warrior != nil)
    }

    @Test func expressionWorkIsBounded() {
        let nested = String(repeating: "(", count: 5_000) + "1" + String(repeating: ")", count: 5_000)
        let doubled = (1...25).map { "t\($0) EQU t\($0-1)+t\($0-1)" }.joined(separator: "\n")
        for source in ["DAT #\(nested)", "DAT #" + String(repeating: "1+", count: 5000) + "1",
                       "t0 EQU 1\n\(doubled)\nDAT #t25"] {
            let result = Assembler.assemble(source, config: .tiny)
            #expect(result.errors.contains { $0.message.contains("complex") })
        }
    }

    @Test func explicitSeedReproducesSandboxWhileDefaultUsesMatchStream() throws {
        let pair = try ["JMP 0", "JMP 0"].map { try Assembler.assembleOrThrow($0, config: .standard) }
        var runner = MatchRunner(warriors: pair, config: .standard, seed: 42)
        let battle = try runner.nextRound(roundSeed: 42)
        #expect(battle.placements == [3413, 4291])
        let next = try runner.nextRound()
        #expect(next.placements == [1668, 7317])
        #expect(next.startingSlot == 1)
    }

    @Test func invalidDirectivesProduceSpecificDiagnostics() {
        for (line, directive) in [("count FOR 3", "FOR"), ("ROF", "ROF"), ("PIN 2", "PIN"),
                                  ("EQU 2", "Multiline EQU")] {
            let result = Assembler.assemble("k EQU 1\n\(line)\nJMP 0", config: .standard)
            #expect(result.warrior == nil)
            #expect(result.errors.contains { $0.line == 2 && $0.message.contains(directive) })
        }
    }
}
