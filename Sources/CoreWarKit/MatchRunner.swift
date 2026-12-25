/// Everything needed to start a recorded round, including the exact code
/// and rules used by the match. The arrays share storage across rounds.
public struct MatchRoundResult: Identifiable, Equatable, Sendable {
    public let id: Int
    public let seed: UInt64
    public let config: BattleConfig
    public let startingSlot: Int
    public let warriors: [LoadedWarrior]
    public let pspacesBefore: [[Int]]
    public let outcome: RoundOutcome

    public var placements: [Int] { warriors.map(\.loadAddress) }
    public var endCycle: Int { outcome.cycle }
}

/// Shared CLI/UI scheduling. Only successful rounds advance the seed stream,
/// starting slot and P-space. Trace callbacks receive each instruction once.
public struct MatchRunner: Sendable {
    private let config: BattleConfig
    private let warriors: [AssembledWarrior]
    private let mode: PlacementMode
    private var seeds: SplitMix64
    private var pspaces: [[Int]]?
    private var round = 0

    public init(warriors: [AssembledWarrior], config: BattleConfig,
                seed: UInt64, mode: PlacementMode = .random) {
        self.warriors = warriors
        self.config = config
        self.mode = mode
        seeds = SplitMix64(seed: seed)
    }

    public mutating func nextRound(
        addresses: [Int]? = nil, roundSeed: UInt64? = nil,
        trace: ((StepRecord) -> Void)? = nil
    ) throws -> MatchRoundResult {
        try Task.checkCancellation()
        guard !warriors.isEmpty else { throw PlacementError.wrongAddressCount }
        var nextSeeds = seeds
        let seed = roundSeed ?? nextSeeds.next()
        let loaded: [LoadedWarrior]
        if let addresses {
            loaded = try Loader.place(warriors, config: config, addresses: addresses)
        } else {
            loaded = try Loader.place(warriors, config: config, seed: seed, mode: mode)
        }
        let starter = round % loaded.count
        var engine = Engine(config: config, warriors: loaded, pspaces: pspaces, startingSlot: starter)
        let before = engine.pspaces
        var count = 0
        while let record = engine.step() {
            trace?(record)
            count += 1
            if count.isMultiple(of: 2048) { try Task.checkCancellation() }
        }
        try Task.checkCancellation()
        // step() returns nil exactly when an outcome exists.
        let outcome = engine.outcome!
        var after = engine.pspaces
        for index in after.indices {
            after[index][0] = outcome.survivors.contains(index) ? outcome.survivors.count : 0
        }
        pspaces = after
        seeds = nextSeeds
        defer { round += 1 }
        return MatchRoundResult(id: round, seed: seed, config: config, startingSlot: starter,
                                warriors: loaded, pspacesBefore: before, outcome: outcome)
    }
}
