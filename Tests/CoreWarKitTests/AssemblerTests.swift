import Testing
@testable import CoreWarKit

@Suite struct DefaultModifierTests {
    private func firstInstruction(_ line: String) throws -> Instruction {
        try assembleWarrior(line).code[0]
    }

    // Engine-spec §5.4 (⚠︎VERIFY V6) — one case per table row.
    @Test func defaultModifiers() throws {
        try #expect(firstInstruction("DAT 1, 2").modifier == .f)
        try #expect(firstInstruction("MOV #1, 2").modifier == .ab)
        try #expect(firstInstruction("MOV 1, #2").modifier == .b)
        try #expect(firstInstruction("MOV 1, 2").modifier == .i)
        try #expect(firstInstruction("SEQ 1, 2").modifier == .i)
        try #expect(firstInstruction("SNE #1, 2").modifier == .ab)
        try #expect(firstInstruction("ADD #1, 2").modifier == .ab)
        try #expect(firstInstruction("ADD 1, #2").modifier == .b)
        try #expect(firstInstruction("ADD 1, 2").modifier == .f)
        try #expect(firstInstruction("MUL 1, 2").modifier == .f)
        try #expect(firstInstruction("SLT #1, 2").modifier == .ab)
        try #expect(firstInstruction("SLT 1, 2").modifier == .b)
        try #expect(firstInstruction("JMP 1").modifier == .b)
        try #expect(firstInstruction("JMZ 1, 2").modifier == .b)
        try #expect(firstInstruction("SPL 1").modifier == .b)
        // V6 pMARS-confirmed: NOP defaults .F alongside DAT, not .B.
        try #expect(firstInstruction("NOP 1, 2").modifier == .f)
    }

    @Test func impAssemblesToCanonicalForm() throws {
        let imp = try assembleWarrior(impSource)
        #expect(imp.code == [inst(.mov, .i, .direct, 0, .direct, 1)])
        #expect(imp.metadata.name == "Imp")
    }

    @Test func cmpIsSeqAlias() throws {
        try #expect(firstInstruction("CMP 1, 2").opcode == .seq)
    }
}

@Suite struct AssemblerSemanticsTests {
    @Test func labelsResolveRelative() throws {
        let warrior = try assembleWarrior("""
        start   MOV 0, 1
                JMP start
        """)
        // JMP at offset 1 → start (offset 0) is -1 → normalized to M-1.
        #expect(warrior.code[1].aValue == testConfig.coreSize - 1)
    }

    @Test func equSubstitution() throws {
        let warrior = try assembleWarrior("""
        step    EQU 4
        twice   EQU step * 2
                ADD #step, $3
                ADD #twice, $3
        """)
        #expect(warrior.code[0].aValue == 4)
        #expect(warrior.code[1].aValue == 8)
    }

    @Test func orgResolvesAbsolute() throws {
        let warrior = try assembleWarrior("""
                ORG start
                DAT 0, 0
        start   MOV 0, 1
        """)
        #expect(warrior.orgOffset == 1)
    }

    @Test func endWithOperandSetsOrgAndStopsParsing() throws {
        let warrior = try assembleWarrior("""
        first   MOV 0, 1
                END first
                garbage that would not assemble
        """)
        #expect(warrior.orgOffset == 0)
        #expect(warrior.code.count == 1)
    }

    @Test func missingOperandCompletion() throws {
        // V9 pMARS-confirmed: single-operand forms only for DAT/JMP/SPL/NOP.
        let jmp = try assembleWarrior("JMP 5").code[0]
        #expect(jmp == inst(.jmp, .b, .direct, 5, .direct, 0))
        let dat = try assembleWarrior("DAT 5").code[0]
        #expect(dat == inst(.dat, .f, .immediate, 0, .direct, 5))
        let spl = try assembleWarrior("SPL 5").code[0]
        #expect(spl == inst(.spl, .b, .direct, 5, .direct, 0))
        let nop = try assembleWarrior("NOP 5").code[0]
        #expect(nop == inst(.nop, .f, .direct, 5, .direct, 0))
        // Everything else requires two operands; bare forms always fail.
        #expect(Assembler.assemble("MOV 5", config: testConfig).warrior == nil)
        #expect(Assembler.assemble("JMZ 5", config: testConfig).warrior == nil)
        #expect(Assembler.assemble("NOP", config: testConfig).warrior == nil)
        #expect(Assembler.assemble("DAT", config: testConfig).warrior == nil)
    }

    @Test func symbolsAreCaseSensitive() {
        // V9 pMARS-confirmed: labels/EQU/predefined are case-sensitive.
        #expect(Assembler.assemble("Foo MOV 0, 1\nJMP foo", config: testConfig).warrior == nil)
        let distinct = Assembler.assemble("""
        Foo MOV 0, 1
        foo MOV 0, 1
            JMP Foo
            JMP foo
        """, config: testConfig)
        let warrior = distinct.warrior
        #expect(warrior != nil)
        #expect(warrior?.code[2].aValue == testConfig.coreSize - 2)  // Foo at 0 from 2
        #expect(warrior?.code[3].aValue == testConfig.coreSize - 2)  // foo at 1 from 3
        #expect(Assembler.assemble("DAT coresize, 0", config: testConfig).warrior == nil)
    }

    @Test func expressionsWithPrecedence() throws {
        let warrior = try assembleWarrior("DAT 1 + 2 * 3, (1 + 2) * 3")
        #expect(warrior.code[0].aValue == 7)
        #expect(warrior.code[0].bValue == 9)
    }

    @Test func negativeValuesNormalize() throws {
        let warrior = try assembleWarrior("JMP -2")
        #expect(warrior.code[0].aValue == testConfig.coreSize - 2)
    }

    @Test func predefinedSymbols() throws {
        let warrior = try assembleWarrior("DAT CORESIZE, MAXLENGTH")
        #expect(warrior.code[0].aValue == 0)  // CORESIZE ≡ 0 mod CORESIZE
        #expect(warrior.code[0].bValue == testConfig.maxLength)
    }

    @Test func assertPassesAndFails() throws {
        #expect(throws: Never.self) {
            try assembleWarrior(";assert CORESIZE == 800\nMOV 0, 1")
        }
        #expect(throws: AssemblyError.self) {
            try assembleWarrior(";assert CORESIZE == 8000\nMOV 0, 1")
        }
    }

    @Test func metadataScanning() throws {
        let meta = Assembler.scanMetadata("""
        ;redcode-88
        ;name Tester
        ;author Somebody
        ;strategy line one
        ;strategy line two
        """)
        #expect(meta.declaredDialect == .icws88)
        #expect(meta.name == "Tester")
        #expect(meta.author == "Somebody")
        #expect(meta.strategy == "line one\nline two")
    }

    @Test func diagnosticsCarryLineNumbers() {
        let result = Assembler.assemble("""
        MOV 0, 1
        FROB 1, 2
        MOV 0, undefinedsymbol
        """, config: testConfig)
        #expect(result.warrior == nil)
        #expect(result.errors.count == 2)
        #expect(result.errors[0].line == 2)
        #expect(result.errors[1].line == 3)
    }

    @Test func sourceLinesMapEachInstructionToItsLine() throws {
        // dwarfSource: line 1 ;name, line 2 ORG — emit nothing; lines 3-6
        // are the four instructions.
        let dwarf = try assembleWarrior(dwarfSource)
        #expect(dwarf.sourceLines == [3, 4, 5, 6])
        #expect(dwarf.sourceLines.count == dwarf.code.count)
    }

    @Test func sourceLinesSkipEverythingThatEmitsNothing() throws {
        let warrior = try assembleWarrior("""
        ;name Gappy
        ;assert CORESIZE > 10
        STEP    EQU 4

        ; a comment between things
        lonely
                ORG here
        here    MOV $0, $1

                ADD #STEP, $1
        """)
        // Instructions live on lines 8 and 10 only (label-only line 6,
        // EQU, ;assert, blanks, comments, and ORG all emit nothing).
        #expect(warrior.sourceLines == [8, 10])
        #expect(warrior.sourceLines.count == warrior.code.count)
    }

    @Test func sourceLinesSurviveWarningPaths() throws {
        // Multiple ORG warns but still assembles — the table stays 1:1.
        let warrior = try assembleWarrior("""
        ORG 0
        ORG 0
        MOV $0, $1
        """)
        #expect(warrior.sourceLines == [3])
    }

    @Test func sourceLinesAgreeAcrossDialects() throws {
        let source = """
        ;name Portable
        s       MOV $0, $1
                ADD #1, $2
                JMP $s
        """
        let v94 = try assembleWarrior(source, dialect: .icws94)
        let v88 = try assembleWarrior(source, dialect: .icws88)
        let v84 = try assembleWarrior(source, dialect: .dewdney84)
        #expect(v94.sourceLines == [2, 3, 4])
        #expect(v88.sourceLines == v94.sourceLines)
        #expect(v84.sourceLines == v94.sourceLines)
    }

    @Test func duplicateLabelRejected() {
        let result = Assembler.assemble("""
        here MOV 0, 1
        here MOV 0, 1
        """, config: testConfig)
        #expect(result.warrior == nil)
    }

    @Test func maxLengthEnforced() {
        let config = BattleConfig(coreSize: 800, maxLength: 3)
        let source = (0..<4).map { _ in "MOV 0, 1" }.joined(separator: "\n")
        let result = Assembler.assemble(source, config: config)
        #expect(result.warrior == nil)
    }

    @Test func pspaceGate() {
        var open = testConfig
        open.pspaceEnabled = true
        #expect(Assembler.assemble("LDP.AB #0, $1", config: open).warrior != nil)
        #expect(Assembler.assemble("LDP.AB #0, $1", config: testConfig).warrior == nil)
    }

    @Test func loadFileRoundTrip() throws {
        let original = try assembleWarrior(dwarfSource)
        let text = LoadFile.text(for: original)
        let reassembled = try assembleWarrior(text)
        #expect(reassembled.code == original.code)
        #expect(reassembled.orgOffset == original.orgOffset)
    }
}

@Suite struct Dialect88Tests {
    private func assemble88(_ source: String) -> AssemblyResult {
        Assembler.assemble(source, config: testConfig, dialect: .icws88)
    }

    // ⚠︎VERIFY V7: ICWS'88 validity rules.
    @Test func rejectsModifiersOpcodesAndModes() {
        #expect(assemble88("MOV.I $0, $1").warrior == nil)   // explicit modifier
        #expect(assemble88("MUL 1, 2").warrior == nil)       // '94-only opcode
        #expect(assemble88("NOP 0, 0").warrior == nil)       // '94-only opcode
        #expect(assemble88("MOV *1, 2").warrior == nil)      // '94-only mode
        #expect(assemble88("MOV }1, 2").warrior == nil)      // '94-only mode
    }

    @Test func operandValidityRules() {
        // V7 pMARS-confirmed matrix, including pMARS's quirks.
        #expect(assemble88("JMP #5").warrior == nil)         // immediate jump target
        #expect(assemble88("SPL #5").warrior == nil)
        #expect(assemble88("MOV 1, #2").warrior == nil)      // immediate B for a write op
        #expect(assemble88("ADD #1, #2").warrior == nil)
        #expect(assemble88("DAT $1, $2").warrior == nil)     // DAT needs # or <
        #expect(assemble88("DAT 1, 1").warrior == nil)       // bare = direct = rejected
        #expect(assemble88("DAT #1, <2").warrior != nil)
        #expect(assemble88("SLT 1, #2").warrior != nil)      // pMARS has NO SLT check
        #expect(assemble88("SEQ 1, 2").warrior == nil)       // mnemonic never existed in '88
        #expect(assemble88("CMP 1, 2").warrior != nil)       // ...but its alias did
        #expect(assemble88("MOV 0, 1").warrior != nil)
        #expect(assemble88("JMP 0, <5").warrior != nil)      // decrement-gate idiom
    }

    @Test func indirectWriterAssemblesIn88() {
        let source = """
        MOV 4, @3
        ADD #7, 2
        JMP -2
        DAT #16
        DAT #0
        """
        #expect(assemble88(source).warrior != nil)
    }

    @Test func sameSourceSameCodeUnderBothDialects() throws {
        // The '94 draft's design goal: '88 warriors assemble identically (§6).
        let source = """
        MOV 4, @3
        ADD #7, 2
        JMP -2
        DAT #16
        DAT #-9
        """
        let w88 = try assembleWarrior(source, dialect: .icws88)
        let w94 = try assembleWarrior(source, dialect: .icws94)
        #expect(w88.code == w94.code)
    }

    @Test func headerAppliesDialect88() {
        let body = "MOV.I $0, $1"
        #expect(Assembler.assemble(";redcode-88\n" + body, config: testConfig).warrior == nil)
        #expect(Assembler.assemble(body, config: testConfig).warrior != nil)
    }

    @Test func strict88StartUsesEndInsteadOfOrg() throws {
        let body = "dat #0\nstart jmp 0"
        let invalid = assemble88("org start\n" + body)
        #expect(invalid.errors.contains { $0.line == 1 && $0.message.contains("END") })
        let valid = assemble88("for 0\norg 0\nrof\n" + body + "\nend start")
        #expect(valid.warrior?.orgOffset == 1)
        #expect(try assembleWarrior("org start\n" + body).orgOffset == 1)
    }

    @Test func explicitDialectOverridesHeader() {
        let body = "MOV.I $0, $1"
        #expect(Assembler.assemble(
            ";redcode-88\n" + body, config: testConfig, dialect: .icws94).warrior != nil)
        #expect(Assembler.assemble(
            ";redcode-94\n" + body, config: testConfig, dialect: .icws88).warrior == nil)
    }

    @Test func effectiveDialectStampedOnWarrior() throws {
        let w88 = try assembleWarrior(";redcode-88\nMOV 0, 1")
        #expect(w88.dialect == .icws88)
        let w94 = try assembleWarrior("MOV 0, 1")
        #expect(w94.dialect == .icws94)
    }

    @Test func pspaceDiagnosticsUnderHeaders() {
        // Under a header-driven '88, LDP fails as a foreign mnemonic — the
        // P-space hint would be false advice ('88 has no P-space at all).
        let r88 = Assembler.assemble(";redcode-88\nLDP #0, $1", config: testConfig)
        #expect(r88.warrior == nil)
        #expect(r88.errors.contains { $0.message.contains("ICWS'88") })
        #expect(!r88.errors.contains { $0.message.contains("P-space") })
        // Under a header-driven '94, the P-space gate still applies.
        let r94 = Assembler.assemble(";redcode-94\nLDP.AB #0, $1", config: testConfig)
        #expect(r94.warrior == nil)
        #expect(r94.errors.contains { $0.message.contains("P-space") })
    }

    @Test func loadFileDeclaresRedcode94() throws {
        let source = """
        ;redcode-88
        ;name Round Trip
        MOV 4, @3
        ADD #7, 2
        JMP -2
        DAT #16
        DAT #-9
        """
        let original = try assembleWarrior(source)
        #expect(original.dialect == .icws88)
        let text = LoadFile.text(for: original)
        #expect(text.hasPrefix(";redcode-94\n"))
        // The load file must not reject itself: its explicit modifiers are
        // legal exactly because it re-enters as '94.
        let reassembled = try assembleWarrior(text)
        #expect(reassembled.dialect == .icws94)
        #expect(reassembled.code == original.code)
    }
}

/// The Dewdney "book dialect": May 1984 Scientific American + SPL from
/// March 1985 (engine-spec §6). Operand rules are a principled
/// reconstruction, not pMARS-confirmed — 1984 validated at runtime.
@Suite struct Dialect84Tests {
    private func assemble84(_ source: String) -> AssemblyResult {
        Assembler.assemble(source, config: testConfig, dialect: .dewdney84)
    }

    @Test func cmpAssemblesToSNE() throws {
        // 1984 CMP skips on UNEQUAL — our SNE. Same token under '94 stays
        // the SEQ alias: the one dialect-forked mnemonic.
        let w84 = try #require(assemble84("CMP 1, 2").warrior)
        #expect(w84.code[0].opcode == .sne)
        let w94 = try #require(Assembler.assemble("CMP 1, 2", config: testConfig).warrior)
        #expect(w94.code[0].opcode == .seq)
    }

    @Test func mnemonicMatrix() {
        #expect(assemble84("DJZ 2, 1").warrior?.code[0].opcode == .djz)
        #expect(assemble84("JMG 2, 1").warrior?.code[0].opcode == .jmg)
        #expect(assemble84("SPL 1").warrior != nil)  // the 1985 addition
        for illegal in ["SNE 1, 2", "SEQ 1, 2", "DJN 2, 1", "JMN 2, 1",
                        "MUL 1, 2", "SLT 1, 2", "NOP 0", "LDP.AB #0, 1"] {
            #expect(assemble84(illegal).warrior == nil, "\(illegal) should be rejected")
        }
    }

    @Test func rejectsModifiersAndModes() {
        #expect(assemble84("MOV.I $0, $1").warrior == nil)  // explicit modifier
        #expect(assemble84("MOV <1, 2").warrior == nil)     // predecrement is '88+
        #expect(assemble84("MOV *1, 2").warrior == nil)     // '94-only mode
        #expect(assemble84("MOV }1, 2").warrior == nil)
        #expect(assemble84("MOV 2, @2").warrior != nil)     // 1984's three modes OK
    }

    @Test func operandShapes() {
        // Writes and jump targets must be addressable...
        for illegal in ["JMP #5", "SPL #5", "JMG #1, 2", "DJZ #1, 2",
                        "DJZ 1, #2", "MOV 1, #2", "ADD #1, #2", "DAT @5"] {
            #expect(assemble84(illegal).warrior == nil, "\(illegal) should be rejected")
        }
        // ...but compares/tests may be immediate (a book idiom).
        #expect(assemble84("CMP 1, #10").warrior != nil)
        #expect(assemble84("DAT -1").warrior != nil)
        #expect(assemble84("DAT #7").warrior != nil)
    }

    @Test func singleOperandForms() throws {
        let dat = try #require(assemble84("DAT -1").warrior)
        #expect(dat.code[0] == Instruction(.dat, .f, .immediate, 0, .direct, testConfig.coreSize - 1))
        #expect(assemble84("JMP 5").warrior != nil)
        #expect(assemble84("MOV 5").warrior == nil)  // MOV needs both operands
    }

    @Test func headerAppliesDialect84() {
        #expect(Assembler.assemble(";redcode-84\nDJZ 2, 1\nDAT #0, #1", config: testConfig)
            .warrior?.code[0].opcode == .djz)
        #expect(Assembler.assemble(";redcode-84\nMOV.I $0, $1", config: testConfig).warrior == nil)
    }

    @Test func explicitDialectOverridesHeader84() {
        // Explicit '94 over an '84 header re-flips CMP to the SEQ alias...
        let seq = Assembler.assemble(";redcode-84\nCMP 1, 2", config: testConfig, dialect: .icws94)
        #expect(seq.warrior?.code[0].opcode == .seq)
        // ...and explicit '84 over a '94 header flips it to SNE.
        let sne = Assembler.assemble(";redcode-94\nCMP 1, 2", config: testConfig, dialect: .dewdney84)
        #expect(sne.warrior?.code[0].opcode == .sne)
    }

    @Test func dialectStampedOnWarrior84() throws {
        let warrior = try assembleWarrior(";redcode-84\nMOV 0, 1")
        #expect(warrior.dialect == .dewdney84)
    }

    @Test func indirectWriterAssemblesIn84() throws {
        let warrior = try #require(assemble84("""
        MOV 4, @3
        ADD #7, 2
        JMP -2
        DAT 16
        DAT -9
        """).warrior)
        #expect(warrior.code == [
            Instruction(.mov, .i, .direct, 4, .bIndirect, 3),
            Instruction(.add, .ab, .immediate, 7, .direct, 2),
            Instruction(.jmp, .b, .direct, testConfig.coreSize - 2, .direct, 0),
            Instruction(.dat, .f, .immediate, 0, .direct, 16),
            Instruction(.dat, .f, .immediate, 0, .direct, testConfig.coreSize - 9),
        ])
    }

    @Test func badgeLabels() {
        #expect(Dialect.icws94.badgeLabel == nil)
        #expect(Dialect.icws88.badgeLabel == "'88")
        #expect(Dialect.dewdney84.badgeLabel == "'84")
        #expect(Dialect.dewdney84.displayName == "Dewdney '84")
    }

    @Test func djzJmgUnder94WarnButAssemble() {
        // Option E (engine-spec §6): '94 accepts the historicals with a
        // warning so ;redcode-94 load files containing them round-trip.
        for source in ["DJZ 2, 1", "JMG 2, 1"] {
            let result = Assembler.assemble(source, config: testConfig)
            #expect(result.warrior != nil, "\(source)")
            #expect(result.diagnostics.contains {
                $0.severity == .warning && $0.message.contains("Dewdney")
            }, "\(source)")
            #expect(Assembler.assemble(source, config: testConfig, dialect: .icws88).warrior == nil)
        }
    }

    @Test func loadFileRoundTrip84() throws {
        let original = try #require(assemble84("""
        ;name Historicals
        DJZ 2, 3
        JMG 2, 3
        CMP 1, #10
        DAT #0, #3
        """).warrior)
        let text = LoadFile.text(for: original)
        #expect(text.hasPrefix(";redcode-94\n"))
        #expect(text.contains("DJZ.B"))
        let result = Assembler.assemble(text, config: testConfig)
        let reassembled = try #require(result.warrior)
        #expect(reassembled.dialect == .icws94)
        #expect(reassembled.code == original.code)
        #expect(result.errors.isEmpty)
    }
}
