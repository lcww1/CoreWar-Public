/// Dialect enforcement per engine-spec.md §6. '88 compatibility is entirely
/// assembler-level. All rules below are V7-CONFIRMED against pMARS 0.9.2 -8,
/// including its quirks: SLT has NO operand-validity check (pMARS's SWITCH_8
/// omits it), and the check is MNEMONIC-based — `SEQ` is rejected even though
/// it is `CMP`'s alias, because the '88 language never had the word.

enum DialectRules {
    /// Accepted source mnemonics — checked on the written token, not the
    /// canonicalized opcode (CMP legal, SEQ not).
    static let icws88Mnemonics: Set<String> = [
        "DAT", "MOV", "ADD", "SUB", "JMP", "JMZ", "JMN", "DJN", "CMP", "SLT", "SPL",
    ]

    static let icws88Modes: Set<AddressMode> = [
        .immediate, .direct, .bIndirect, .bPredecrement,
    ]

    /// Validate one assembled instruction against ICWS'88 rules (pMARS -8
    /// behavior). Returns an error message, or nil if valid.
    static func icws88Violation(
        mnemonic: String, opcode: Opcode,
        aMode: AddressMode, bMode: AddressMode, hadExplicitModifier: Bool
    ) -> String? {
        if hadExplicitModifier {
            return "instruction modifiers (.A/.B/…) are not part of ICWS'88"
        }
        guard icws88Mnemonics.contains(mnemonic.uppercased()) else {
            return "'\(mnemonic)' is not part of ICWS'88"
        }
        for mode in [aMode, bMode] where !icws88Modes.contains(mode) {
            return "addressing mode '\(mode.token)' is not part of ICWS'88"
        }
        switch opcode {
        case .dat:
            // DAT operands must be immediate or predecrement.
            for mode in [aMode, bMode] where mode != .immediate && mode != .bPredecrement {
                return "ICWS'88 requires DAT operands to be # or <"
            }
        case .mov, .add, .sub, .seq:
            // Write/compare ops: B must be addressable. (SLT is deliberately
            // NOT here — pMARS -8 performs no validity check on SLT.)
            if bMode == .immediate {
                return "ICWS'88 forbids an immediate B-operand for \(mnemonic.uppercased())"
            }
        case .jmp, .jmz, .jmn, .djn, .spl:
            // Jump family: A must be addressable.
            if aMode == .immediate {
                return "ICWS'88 forbids an immediate A-operand for \(mnemonic.uppercased())"
            }
        default:
            break
        }
        return nil
    }

    // MARK: - Dewdney 1984 (the "book dialect")

    /// The May 1984 Scientific American instruction set plus SPL from the
    /// March 1985 column — the dialect The Armchair Universe prints.
    /// Mnemonic-based like the '88 check: CMP is legal (it arrives as our
    /// SNE — 1984 CMP skips on UNEQUAL), while SNE/SEQ/DJN/JMN as written
    /// tokens are not part of the 1984 language.
    static let dewdney84Mnemonics: Set<String> = [
        "DAT", "MOV", "ADD", "SUB", "JMP", "JMZ", "JMG", "DJZ", "CMP", "SPL",
    ]

    /// 1984 modes: # immediate, bare direct ("relative"), @ indirect.
    /// No predecrement — `<` arrived with ICWS'86/'88.
    static let dewdney84Modes: Set<AddressMode> = [
        .immediate, .direct, .bIndirect,
    ]

    /// Validate one assembled instruction against the 1984 book dialect.
    /// Unlike the pMARS-confirmed '88 table, these operand rules are a
    /// principled reconstruction: 1984 aborted illegal references at RUNTIME
    /// ("an instruction that cannot be interpreted... is the loser"); we
    /// validate at assembly instead (engine-spec §6, documented divergence).
    /// Rule: writes and jump targets must be addressable; compares and tests
    /// may be immediate (`CMP x, #n` is a book idiom).
    static func dewdney84Violation(
        mnemonic: String, opcode: Opcode,
        aMode: AddressMode, bMode: AddressMode, hadExplicitModifier: Bool
    ) -> String? {
        if hadExplicitModifier {
            return "instruction modifiers (.A/.B/…) are not part of 1984 Redcode"
        }
        guard dewdney84Mnemonics.contains(mnemonic.uppercased()) else {
            return "'\(mnemonic)' is not part of Dewdney's 1984 Redcode"
        }
        for mode in [aMode, bMode] where !dewdney84Modes.contains(mode) {
            return "addressing mode '\(mode.token)' is not part of 1984 Redcode"
        }
        switch opcode {
        case .dat:
            // DAT holds a value: # or bare direct, never a pointer.
            for mode in [aMode, bMode] where mode == .bIndirect {
                return "1984 Redcode does not allow @ operands on DAT"
            }
        case .mov, .add, .sub:
            // Write ops: B is the destination.
            if bMode == .immediate {
                return "1984 Redcode forbids an immediate B-operand for \(mnemonic.uppercased()) (B is the destination)"
            }
        case .djz:
            // DJZ writes to B (the decremented counter) and jumps to A.
            if bMode == .immediate {
                return "1984 Redcode forbids an immediate B-operand for DJZ (B is decremented)"
            }
            if aMode == .immediate {
                return "1984 Redcode forbids an immediate jump target for DJZ"
            }
        case .jmp, .jmz, .jmg, .spl:
            // Jump family: the target (A) must be addressable.
            if aMode == .immediate {
                return "1984 Redcode forbids an immediate jump target for \(mnemonic.uppercased())"
            }
        default:
            // .sne is 1984's CMP — a pure compare, immediates legal anywhere.
            break
        }
        return nil
    }
}
