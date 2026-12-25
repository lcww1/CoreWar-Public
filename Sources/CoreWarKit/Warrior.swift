/// Warrior representations along the pipeline:
/// source text → (Assembler) → AssembledWarrior → (Loader) → LoadedWarrior → Engine.

public enum Dialect: String, Hashable, Sendable {
    case icws94
    case icws88
    /// The "book dialect": Dewdney's May 1984 Scientific American Redcode
    /// plus SPL from the March 1985 column — what The Armchair Universe
    /// prints. Assembler-level, like icws88 (engine-spec §6).
    case dewdney84
}

extension Dialect {
    /// Short caption shown beside warrior names (roster, editor, library).
    /// nil = the default dialect, no badge.
    public var badgeLabel: String? {
        switch self {
        case .icws94: nil
        case .icws88: "'88"
        case .dewdney84: "'84"
        }
    }

    public var displayName: String {
        switch self {
        case .icws94: "ICWS'94"
        case .icws88: "ICWS'88"
        case .dewdney84: "Dewdney '84"
        }
    }

    /// Tooltip for the badge; nil when there is no badge.
    public var badgeHelp: String? {
        switch self {
        case .icws94:
            nil
        case .icws88:
            "Strict ICWS'88 validation applies (;redcode-88 header)"
        case .dewdney84:
            "Dewdney 1984 book dialect (;redcode-84 header) — CMP, DJZ and JMG as printed in Scientific American"
        }
    }
}

public struct WarriorMetadata: Hashable, Sendable {
    public var name: String?
    public var author: String?
    /// Optional historical source or design credit, separate from this file's byline.
    public var origin: String?
    public var strategy: String?  // accumulated ;strategy lines, newline-joined
    /// Dialect tag found in a `;redcode-88` / `;redcode-94` / `;redcode-84`
    /// comment, if any (the -84 token is this app's convention — 1984
    /// Redcode predates headers).
    public var declaredDialect: Dialect?

    public init(
        name: String? = nil, author: String? = nil,
        strategy: String? = nil, declaredDialect: Dialect? = nil
    ) {
        self.name = name
        self.author = author
        self.strategy = strategy
        self.declaredDialect = declaredDialect
    }
}

/// Output of the assembler: config-resolved load code, not yet placed in core.
public struct AssembledWarrior: Hashable, Sendable {
    public var metadata: WarriorMetadata
    public var dialect: Dialect
    public var code: [Instruction]
    /// Start offset within `code` (from ORG/END), in [0, code.count).
    public var orgOffset: Int
    /// 1-based source line that produced code[i] — the source↔cell bridge.
    /// Always code.count entries when produced by the Assembler; empty =
    /// unavailable (hand-built warriors), so consumers must bounds-check.
    public var sourceLines: [Int]

    public init(
        metadata: WarriorMetadata = WarriorMetadata(),
        dialect: Dialect = .icws94,
        code: [Instruction],
        orgOffset: Int = 0,
        sourceLines: [Int] = []
    ) {
        self.metadata = metadata
        self.dialect = dialect
        self.code = code
        self.orgOffset = orgOffset
        self.sourceLines = sourceLines
    }

    public var displayName: String {
        metadata.name ?? "warrior"
    }
}

/// A warrior with a concrete placement, ready for the engine.
public struct LoadedWarrior: Hashable, Sendable {
    public let id: WarriorID
    public let metadata: WarriorMetadata
    public let code: [Instruction]
    public let orgOffset: Int
    /// Absolute core address of `code[0]`.
    public let loadAddress: Int

    public init(
        id: WarriorID, metadata: WarriorMetadata = WarriorMetadata(),
        code: [Instruction], orgOffset: Int = 0, loadAddress: Int
    ) {
        self.id = id
        self.metadata = metadata
        self.code = code
        self.orgOffset = orgOffset
        self.loadAddress = loadAddress
    }

    public var displayName: String {
        metadata.name ?? "warrior \(id + 1)"
    }
}
