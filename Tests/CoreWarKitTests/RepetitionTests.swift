import Testing
@testable import CoreWarKit

@Suite struct RepetitionTests {
    @Test func nestedCountersAndGeneratedLabelsKeepSourceLines() throws {
        let source = """
        org cell0201
        i for 2
        j for i
        cell&i&j:dat #i, #j
        rof
        rof
        jmp cell0202
        """
        let warrior = try Assembler.assembleOrThrow(source, config: .standard)
        #expect(warrior.orgOffset == 1)
        #expect(warrior.sourceLines == [4, 4, 4, 7])
        #expect(warrior.code.map(\.aValue) == [1, 2, 2, 7999])
        #expect(warrior.code.map(\.bValue) == [1, 1, 2, 0])
    }

    @Test func configurationAndCurrentLine() throws {
        let source = """
        ;assert CURLINE == 0
        dat 0
        for ROUNDS > 1 && WARRIORS == 3
            for MAXLENGTH - CURLINE
            dat CURLINE
            rof
        rof
        org CURLINE-1
        """
        for config in [BattleConfig.standard, .tiny, .nano] {
            let solo = try Assembler.assembleOrThrow(source, config: config)
            #expect(solo.code.count == 1)
            let match = try Assembler.assembleOrThrow(source, config: config, warriorCount: 3, rounds: 2)
            #expect(match.code.map(\.bValue) == Array(0..<config.maxLength))
            #expect(match.orgOffset == config.maxLength - 1)
        }
    }

    @Test func conditionalBlocksIgnoreInactiveTextAndAssertions() throws {
        let source = """
        fOr 0
        ;redcode-88
        ;name hidden
        ;assert 0
        for missing
        This is only a comment!
        end
        rof
        rof
        ;name Active
        for -3
        dat 22
        rof
        mov.i 0,1
        end
        for 7
        """
        let warrior = try Assembler.assembleOrThrow(source, config: .standard)
        #expect(warrior.sourceLines == [14])
        #expect(warrior.metadata.name == "Active")
        #expect(warrior.dialect == .icws94)
    }

    @Test func caseSensitiveSubstitutionPreservesTokens() throws {
        let source = """
        item EQU 6
        i EQU 9
        I FOR 2
        FOR I>=1&&I<=2
        MOV.I #I, item+i
        ROF
        ROF
        """
        let w = try Assembler.assembleOrThrow(source, config: .standard)
        #expect(w.code.map(\.modifier) == [.i, .i])
        #expect(w.code.map(\.aValue) == [1, 2])
        #expect(w.code.map(\.bValue) == [15, 15])
    }

    @Test func aliasesCountersAndModes() throws {
        let source = """
        n EQU 1+1
        offset01 EQU <5
        offset02 EQU #9
        target EQU offset&i
        first
        i
        for n
        ;assert i == CURLINE+1
        mov target, first
        rof
        i for 1
        dat i
        rof
        """
        let w = try Assembler.assembleOrThrow(source, config: .standard)
        let plain = try Assembler.assembleOrThrow("mov <5, 0\nmov #9, -1\ndat 1", config: .standard)
        #expect(w.code == plain.code)
        #expect(w.sourceLines == [9, 9, 12])
    }

    @Test func equBodiesBindCountersAtEachUse() throws {
        let definitions = """
        count for 2
        offset&count equ count+2
        rof
        """
        let source = definitions + "\ncount for 2\ndat offset01,offset02\nrof"
        let warrior = try Assembler.assembleOrThrow(source, config: .standard)
        #expect(warrior.code.map(\.aValue) == [3, 4])
        #expect(warrior.code.map(\.bValue) == [3, 4])
        let unbound = Assembler.assemble(definitions + "\ndat offset01", config: .standard)
        #expect(unbound.errors.contains { $0.line == 4 && $0.message.contains("undefined") })
    }

    @Test func equAliasesIncludePrecedingLabels() throws {
        let source = "first\nsecond third equ #3\ndat first,second\ndat third"
        let warrior = try Assembler.assembleOrThrow(source, config: .standard)
        let expected = try Assembler.assembleOrThrow("dat #3,#3\ndat #3", config: .standard)
        #expect(warrior.code == expected.code)
        #expect(Assembler.assemble("first\nfirst equ 5\ndat first", config: .standard).warrior == nil)
        #expect(Assembler.assemble("first equ 5\nequ 3\ndat first", config: .standard).warrior == nil)
    }

    @Test func assertionsAndComparisonChainsMatchPMARS() throws {
        let source = """
        start dat 2 == 1 < 2, 1 < 2 == 1
        ;assert start == -1
        for 2 == 1 < 2
        dat 2 == (1 < 2)
        ;assert start == -2
        rof
        """
        let warrior = try Assembler.assembleOrThrow(source, config: .standard)
        #expect(warrior.code.map(\.aValue) == [1, 0])
        #expect(warrior.code.map(\.bValue) == [1, 0])
        #expect(Assembler.assemble("start dat 0\n;assert start == 0", config: .standard).warrior == nil)
    }

    @Test func logicalOperatorsEvaluateBothSides() {
        for statement in ["dat 1 || 1/0", "dat 0 && missing", "for 0 && 1%0\nrof", ";assert 1 || missing"] {
            let result = Assembler.assemble("jmp 0\n" + statement, config: .standard)
            #expect(result.errors.contains { $0.line == 2 &&
                ($0.message.contains("zero") || $0.message.contains("undefined")) })
        }
    }

    @Test func joinStartsWithAnIdentifierAndKeepsItsSpelling() throws {
        let source = "i for 2\ni&i dat i\nrof\njmp i01"
        let warrior = try Assembler.assembleOrThrow(source, config: .standard)
        #expect(warrior.code.map(\.bValue) == [1, 2, 0])
        #expect(warrior.code.last?.aValue == 7998)
        let malformed = Assembler.assemble("i for 1\ndat 1&i\nrof", config: .standard)
        #expect(malformed.errors.contains { $0.line == 2 && $0.message.contains("&") })
    }

    @Test func logicalNotBindsBeforeArithmetic() throws {
        let source = "flag equ !0\nfor flag && !!1\ndat !0+1,!(0+1)\nrof"
        let warrior = try Assembler.assembleOrThrow(source, config: .standard)
        #expect(warrior.code.map(\.aValue) == [2])
        #expect(warrior.code.map(\.bValue) == [0])
    }

    @Test func configurationAndCurrentLineCannotBeShadowed() throws {
        for name in ["CURLINE", "CORESIZE", "ROUNDS", "WARRIORS"] {
            for declaration in ["\(name) equ 7", "\(name) dat 0"] {
                let result = Assembler.assemble(declaration + "\ndat 0", config: .standard)
                #expect(result.errors.contains { $0.line == 1 && $0.message.contains("reserved") })
            }
        }
        let warrior = try Assembler.assembleOrThrow("curline equ 7\ndat CURLINE,curline", config: .standard)
        #expect(warrior.code[0].aValue == 0)
        #expect(warrior.code[0].bValue == 7)
    }

    @Test func diagnosticsPointToOriginalLines() {
        for (source, line, message) in [
            ("FOR 2\ndat 0", 1, "ROF"), ("dat 0\nrof", 2, "ROF"),
            ("for 0\ndat 0", 1, "ROF"), ("for 1/0\ndat 0\nrof", 1, "zero"),
            ("for later\ndat 0\nrof\nlater equ 2", 1, "undefined"),
            ("i for 2\ndat #1/(2-i)\nrof", 2, "zero"),
            ("i for 2\ndat i\nrof\ndat i", 4, "undefined"),
            ("for 2\nx dat 0\nrof", 2, "duplicate"),
            ("for 101\ndat 0\nrof", 2, "max length"),
            ("for 2\n;assert CURLINE == 0\ndat 0\nrof", 2, "assert failed")
        ] {
            let result = Assembler.assemble(source, config: .standard)
            #expect(result.warrior == nil)
            #expect(result.errors.contains { $0.line == line && $0.message.contains(message) }, "\(result.errors)")
        }
    }

    @Test func expansionLimitsIncludeEmptyAndSkippedBodies() {
        for (source, limit) in [
            ("for 9223372036854775807\nrof", "1024"),
            ("for 1024\nfor 1024\nrof\nrof", "8192"),
            ("for 1024\n;" + String(repeating: "x", count: 1024) + "\nrof", "512 KiB"),
            (String(repeating: "for 1\n", count: 17), "16 levels"),
            (String(repeating: "for 0\n", count: 17), "16 levels")
        ] {
            let result = Assembler.assemble("jmp 0\n" + source, config: .standard)
            #expect(result.warrior == nil)
            #expect(result.errors.contains { $0.message.contains(limit) }, "\(result.errors)")
        }
    }
}
