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
