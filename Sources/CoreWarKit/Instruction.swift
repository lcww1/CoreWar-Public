/// Core instruction model per engine-spec.md §3.1.
/// One core cell holds one fully explicit Instruction; after assembly there is
/// no "missing operand" or "missing modifier".

public enum Opcode: UInt8, CaseIterable, Hashable, Sendable {
    case dat, mov, add, sub, mul, div, mod
    case jmp, jmz, jmn, djn, spl
    case seq, sne, slt
    case nop, ldp, stp
    /// Dewdney 1984 historicals (engine-spec §6): DJZ = DJN with the test
    /// inverted; JMG = JMN (the column's "greater than zero" read as
    /// non-zero). Appended so existing raw values stay put.
    case djz, jmg

    public var mnemonic: String {
        switch self {
        case .dat: "DAT"; case .mov: "MOV"; case .add: "ADD"; case .sub: "SUB"
        case .mul: "MUL"; case .div: "DIV"; case .mod: "MOD"; case .jmp: "JMP"
        case .jmz: "JMZ"; case .jmn: "JMN"; case .djn: "DJN"; case .spl: "SPL"
        case .seq: "SEQ"; case .sne: "SNE"; case .slt: "SLT"; case .nop: "NOP"
        case .ldp: "LDP"; case .stp: "STP"; case .djz: "DJZ"; case .jmg: "JMG"
        }
    }

    /// Mnemonic lookup, including the `CMP` alias for `SEQ` (normalized at
    /// parse). DJZ/JMG parse under every dialect so `;redcode-94` load files
    /// containing them round-trip; '88 rejects the mnemonics, '94 warns.
    public static func parse(_ s: String) -> Opcode? {
        switch s.uppercased() {
        case "DAT": .dat; case "MOV": .mov; case "ADD": .add; case "SUB": .sub
        case "MUL": .mul; case "DIV": .div; case "MOD": .mod; case "JMP": .jmp
        case "JMZ": .jmz; case "JMN": .jmn; case "DJN": .djn; case "SPL": .spl
        case "SEQ", "CMP": .seq; case "SNE": .sne; case "SLT": .slt
        case "NOP": .nop; case "LDP": .ldp; case "STP": .stp
        case "DJZ": .djz; case "JMG": .jmg
        default: nil
        }
    }

    /// Dialect-aware lookup: under the Dewdney book dialect, `CMP` means
    /// skip-if-UNEQUAL — the 1984 polarity, which ICWS'88 flipped before
    /// renaming the skip-on-equal op SEQ. So '84 CMP is our SNE.
    public static func parse(_ s: String, dialect: Dialect) -> Opcode? {
        if dialect == .dewdney84, s.uppercased() == "CMP" { return .sne }
        return parse(s)
    }
}

public enum Modifier: UInt8, CaseIterable, Hashable, Sendable {
    case a, b, ab, ba, f, x, i

    public var token: String {
        switch self {
        case .a: "A"; case .b: "B"; case .ab: "AB"; case .ba: "BA"
        case .f: "F"; case .x: "X"; case .i: "I"
        }
    }

    public static func parse(_ s: String) -> Modifier? {
        switch s.uppercased() {
        case "A": .a; case "B": .b; case "AB": .ab; case "BA": .ba
        case "F": .f; case "X": .x; case "I": .i
        default: nil
        }
    }
}

public enum AddressMode: UInt8, CaseIterable, Hashable, Sendable {
    case immediate      // #
    case direct         // $
    case aIndirect      // *
    case bIndirect      // @
    case aPredecrement  // {
    case bPredecrement  // <
    case aPostincrement // }
    case bPostincrement // >

    public var token: Character {
        switch self {
        case .immediate: "#"; case .direct: "$"
        case .aIndirect: "*"; case .bIndirect: "@"
        case .aPredecrement: "{"; case .bPredecrement: "<"
        case .aPostincrement: "}"; case .bPostincrement: ">"
        }
    }

    public static func parse(_ c: Character) -> AddressMode? {
        switch c {
        case "#": .immediate; case "$": .direct
        case "*": .aIndirect; case "@": .bIndirect
        case "{": .aPredecrement; case "<": .bPredecrement
        case "}": .aPostincrement; case ">": .bPostincrement
        default: nil
        }
    }

    public var isIndirect: Bool {
        switch self {
        case .immediate, .direct: false
        default: true
        }
    }

    /// For indirect modes: whether the indirection field is the pointed cell's
    /// A-field (`* { }`) or B-field (`@ < >`).
    public var indirectsViaA: Bool {
        switch self {
        case .aIndirect, .aPredecrement, .aPostincrement: true
        default: false
        }
    }

    public var isPredecrement: Bool { self == .aPredecrement || self == .bPredecrement }
    public var isPostincrement: Bool { self == .aPostincrement || self == .bPostincrement }
}

/// Which of an instruction's two number fields is being referenced.
public enum FieldRef: UInt8, Hashable, Sendable {
    case a, b
}

/// A (source field → destination field) pairing selected by a modifier.
public struct FieldPair: Hashable, Sendable {
    public let src: FieldRef
    public let dst: FieldRef
    public init(_ src: FieldRef, _ dst: FieldRef) {
        self.src = src
        self.dst = dst
    }
}

extension Modifier {
    /// Field pairs per engine-spec §5.2. `.i` maps like `.f` here; opcodes with
    /// true whole-instruction `.i` semantics (MOV/SEQ/SNE) special-case it.
    public var pairs: [FieldPair] {
        switch self {
        case .a: [FieldPair(.a, .a)]
        case .b: [FieldPair(.b, .b)]
        case .ab: [FieldPair(.a, .b)]
        case .ba: [FieldPair(.b, .a)]
        case .f, .i: [FieldPair(.a, .a), FieldPair(.b, .b)]
        case .x: [FieldPair(.a, .b), FieldPair(.b, .a)]
        }
    }

    /// Destination-side field selection for one-sided opcodes (JMZ/JMN/DJN),
    /// per engine-spec §5.2.
    public var oneSidedFields: [FieldRef] {
        switch self {
        case .a, .ba: [.a]
        case .b, .ab: [.b]
        case .f, .x, .i: [.a, .b]
        }
    }
}

public struct Instruction: Hashable, Sendable {
    public var opcode: Opcode
    public var modifier: Modifier
    public var aMode: AddressMode
    public var aValue: Int
    public var bMode: AddressMode
    public var bValue: Int

    public init(
        _ opcode: Opcode, _ modifier: Modifier,
        _ aMode: AddressMode, _ aValue: Int,
        _ bMode: AddressMode, _ bValue: Int
    ) {
        self.opcode = opcode
        self.modifier = modifier
        self.aMode = aMode
        self.aValue = aValue
        self.bMode = bMode
        self.bValue = bValue
    }

    /// The standard core background fill: `DAT.F $0, $0` (engine-spec §3.2).
    public static let background = Instruction(.dat, .f, .direct, 0, .direct, 0)

    public func field(_ ref: FieldRef) -> Int {
        ref == .a ? aValue : bValue
    }

    public mutating func setField(_ ref: FieldRef, _ value: Int) {
        if ref == .a { aValue = value } else { bValue = value }
    }
}

extension Instruction: CustomStringConvertible {
    /// Canonical load-file form, e.g. `MOV.I $0, $1`.
    public var description: String {
        "\(opcode.mnemonic).\(modifier.token) \(aMode.token)\(aValue), \(bMode.token)\(bValue)"
    }
}
