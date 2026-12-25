/// Battle configuration per engine-spec.md §3.5.

public struct BattleConfig: Hashable, Sendable {
    public var coreSize: Int
    public var maxCycles: Int
    public var maxProcesses: Int
    public var maxLength: Int
    public var minSeparation: Int
    /// P-space gate. This is enforced by the assembler (LDP/STP rejected when
    /// disabled); the engine always allocates P-space so its semantics never fork.
    public var pspaceEnabled: Bool
    /// Explicit P-space size override; nil → `max(1, coreSize/16)`.
    public var pspaceSizeOverride: Int?

    public var pspaceSize: Int {
        // Cell zero is required even when P-space opcodes are disabled.
        if let size = pspaceSizeOverride, size > 0 { return size }
        return max(1, coreSize / 16)
    }

    public init(
        coreSize: Int = 8000,
        maxCycles: Int = 80_000,
        maxProcesses: Int = 8000,
        maxLength: Int = 100,
        minSeparation: Int = 100,
        pspaceEnabled: Bool = false,
        pspaceSizeOverride: Int? = nil
    ) {
        precondition(coreSize > 0, "coreSize must be positive")
        self.coreSize = coreSize
        self.maxCycles = maxCycles
        self.maxProcesses = max(1, maxProcesses)
        self.maxLength = maxLength
        self.minSeparation = minSeparation
        self.pspaceEnabled = pspaceEnabled
        self.pspaceSizeOverride = pspaceSizeOverride
    }

    /// Standard '94 hill settings.
    public static let standard = BattleConfig()

    /// Tiny hill settings.
    public static let tiny = BattleConfig(
        coreSize: 800, maxCycles: 8000, maxProcesses: 800,
        maxLength: 20, minSeparation: 20
    )

    /// Nano hill settings.
    public static let nano = BattleConfig(
        coreSize: 80, maxCycles: 800, maxProcesses: 80,
        maxLength: 5, minSeparation: 5
    )

    /// Normalize a value into [0, coreSize).
    @inline(__always)
    public func norm(_ x: Int) -> Int {
        let r = x % coreSize
        return r < 0 ? r + coreSize : r
    }
}
