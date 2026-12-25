/// Placement per engine-spec §10: every warrior (the first included) loads
/// uniformly at random, subject to a minimum circular distance between start
/// addresses, from a documented, seeded PRNG (SplitMix64). Outcomes are
/// rotation-invariant on the ring, so randomizing warrior 1 is purely
/// presentational; the classic pMARS "W1 at 0" convention remains available
/// via explicit placement (which is also what golden tests use). The engine
/// itself takes explicit addresses — placement is the loader's job, which is
/// what makes replay tokens (config + code + placements/seed) reproducible.

public struct SplitMix64: Sendable {
    public private(set) var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform value in [0, bound) via rejection sampling (no modulo bias).
    public mutating func next(below bound: Int) -> Int {
        precondition(bound > 0)
        let b = UInt64(bound)
        let limit = UInt64.max - (UInt64.max % b)
        while true {
            let value = next()
            if value < limit { return Int(value % b) }
        }
    }
}

/// How seeded placement treats the first warrior (engine-spec §10, v0.3).
/// Outcome *distributions* are identical either way — only relative offsets
/// matter on the ring — so this is presentation and pMARS-parity, not fairness.
public enum PlacementMode: String, CaseIterable, Hashable, Sendable {
    /// Every warrior placed uniformly at random (default in the app).
    case random
    /// pMARS convention: warrior 1 pinned at address 0, the rest random.
    case canonical
}

public enum PlacementError: Error, Equatable {
    /// Couldn't satisfy the separation constraint (core too crowded/small).
    case cannotPlace(warriorIndex: Int)
    case wrongAddressCount
}

public enum Loader {

    /// Seeded placement. Note the two modes draw differently from the PRNG,
    /// so the same seed produces different (but individually reproducible)
    /// layouts in each mode.
    ///
    /// `pins` optionally fixes individual warriors' load addresses (sandbox
    /// manual placement, ui-spec §3.3): a non-nil entry is used verbatim
    /// (normalized), and random picks respect separation against *all* placed
    /// warriors. Pinned addresses may deliberately violate separation — that
    /// is a legitimate experiment; the UI shows a warning badge instead.
    public static func place(
        _ warriors: [AssembledWarrior], config: BattleConfig, seed: UInt64,
        mode: PlacementMode = .random, pins: [Int?]? = nil
    ) throws -> [LoadedWarrior] {
        if let pins, pins.count != warriors.count { throw PlacementError.wrongAddressCount }
        var rng = SplitMix64(seed: seed)
        var addresses: [Int?] = pins.map { $0.map { $0.map(config.norm) } }
            ?? Array(repeating: nil, count: warriors.count)
        for index in warriors.indices {
            guard addresses[index] == nil else { continue }
            if index == 0 && mode == .canonical {
                addresses[index] = 0
                continue
            }
            var placed = false
            for _ in 0..<100_000 {
                let candidate = rng.next(below: config.coreSize)
                let ok = addresses.compactMap { $0 }.allSatisfy { existing in
                    circularDistance(candidate, existing, coreSize: config.coreSize) >= config.minSeparation
                }
                if ok {
                    addresses[index] = candidate
                    placed = true
                    break
                }
            }
            guard placed else { throw PlacementError.cannotPlace(warriorIndex: index) }
        }
        return load(warriors, at: addresses.map { $0! })
    }

    /// Explicit placement (sandbox manual mode, tests, golden battles).
    /// Deliberate constraint violations are allowed (ui-spec §3.3).
    public static func place(
        _ warriors: [AssembledWarrior], config: BattleConfig, addresses: [Int]
    ) throws -> [LoadedWarrior] {
        guard addresses.count == warriors.count else { throw PlacementError.wrongAddressCount }
        return load(warriors, at: addresses.map { config.norm($0) })
    }

    private static func load(_ warriors: [AssembledWarrior], at addresses: [Int]) -> [LoadedWarrior] {
        zip(warriors, addresses).enumerated().map { index, pair in
            LoadedWarrior(
                id: index, metadata: pair.0.metadata, code: pair.0.code,
                orgOffset: pair.0.orgOffset, loadAddress: pair.1)
        }
    }

    public static func circularDistance(_ a: Int, _ b: Int, coreSize: Int) -> Int {
        // Reduce first so subtracting opposite signed extremes cannot overflow.
        func wrapped(_ value: Int) -> Int {
            let remainder = value % coreSize
            return remainder < 0 ? remainder + coreSize : remainder
        }
        let d = abs(wrapped(a) - wrapped(b))
        return min(d, coreSize - d)
    }
}
