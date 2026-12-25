import Testing
@testable import CoreWarKit

@Suite struct UnstepPropertyTests {
    /// The invertibility invariant (engine-spec §8): N random steps forward,
    /// N back, state identical — over instruction soup that exercises every
    /// opcode, mode, and death path.
    @Test(arguments: [UInt64(1), 7, 42, 1234, 99999])
    func stepUnstepRoundTrip(seed: UInt64) throws {
        var rng = SplitMix64(seed: seed)
        let config = testConfig
        let warriors = [
            randomWarrior(&rng, length: 16, coreSize: config.coreSize),
            randomWarrior(&rng, length: 16, coreSize: config.coreSize),
        ]
        let loaded = try Loader.place(warriors, config: config, addresses: [0, 400])
        var engine = Engine(config: config, warriors: loaded)
        let pristine = engine

        var records: [StepRecord] = []
        for _ in 0..<300 {
            guard let record = engine.step() else { break }
            records.append(record)
        }
        #expect(!records.isEmpty)
        for record in records.reversed() {
            engine.unstep(record)
        }
        #expect(engine == pristine)
    }

    @Test func unstepRestoresEndedRound() throws {
        var engine = try makeEngine([(impSource, 0), ("DAT #0, #0", 400)])
        _ = try stepRequired(&engine)
        let fatal = try stepRequired(&engine)
        #expect(engine.outcome != nil)
        engine.unstep(fatal)
        #expect(engine.outcome == nil)
        #expect(engine.aliveCount == 2)
        // Determinism: replaying produces the identical ending.
        let replayed = try stepRequired(&engine)
        #expect(replayed == fatal)
    }

    @Test func fieldValuesStayNormalized() throws {
        var rng = SplitMix64(seed: 5)
        let config = testConfig
        let warriors = [
            randomWarrior(&rng, length: 16, coreSize: config.coreSize),
            randomWarrior(&rng, length: 16, coreSize: config.coreSize),
        ]
        let loaded = try Loader.place(warriors, config: config, addresses: [0, 400])
        var engine = Engine(config: config, warriors: loaded)
        _ = engine.run(maxSteps: 500)
        for cell in engine.core {
            #expect((0..<config.coreSize).contains(cell.aValue))
            #expect((0..<config.coreSize).contains(cell.bValue))
        }
    }
}

@Suite struct DeterminismTests {
    @Test func identicalInputsProduceIdenticalRuns() throws {
        func run() throws -> (records: [StepRecord], engine: Engine) {
            var config = BattleConfig.standard
            config.maxCycles = 2000
            let assembled = [
                try Assembler.assembleOrThrow(impSource, config: config),
                try Assembler.assembleOrThrow(dwarfSource, config: config),
            ]
            let loaded = try Loader.place(assembled, config: config, addresses: [0, 400])
            var engine = Engine(config: config, warriors: loaded)
            let records = engine.run()
            return (records, engine)
        }
        let first = try run()
        let second = try run()
        #expect(first.records == second.records)
        #expect(first.engine == second.engine)
        #expect(first.engine.outcome != nil)
    }
}

@Suite struct LoaderTests {
    private func threeImps(_ config: BattleConfig) throws -> [AssembledWarrior] {
        try (0..<3).map { _ in try Assembler.assembleOrThrow(impSource, config: config) }
    }

    @Test func allWarriorsPlaceRandomlyAndSeedsReproduce() throws {
        let config = BattleConfig.standard
        let warriors = try threeImps(config)
        let a = try Loader.place(warriors, config: config, seed: 12345)
        let b = try Loader.place(warriors, config: config, seed: 12345)
        let c = try Loader.place(warriors, config: config, seed: 54321)
        #expect(a.map(\.loadAddress) == b.map(\.loadAddress))
        #expect(a.map(\.loadAddress) != c.map(\.loadAddress))
        // W1 is no longer pinned at 0 (engine-spec §10, v0.2): across seeds
        // its position varies too.
        let firstAddresses = try (UInt64(1)...20).map {
            try Loader.place(warriors, config: config, seed: $0)[0].loadAddress
        }
        #expect(Set(firstAddresses).count > 1)
        for address in firstAddresses {
            #expect((0..<config.coreSize).contains(address))
        }
    }

    @Test func minimumSeparationHolds() throws {
        let config = BattleConfig.standard
        let warriors = try threeImps(config)
        for seed in UInt64(1)...50 {
            let loaded = try Loader.place(warriors, config: config, seed: seed)
            let addresses = loaded.map(\.loadAddress)
            for i in addresses.indices {
                for j in addresses.indices where i < j {
                    let distance = Loader.circularDistance(
                        addresses[i], addresses[j], coreSize: config.coreSize)
                    #expect(distance >= config.minSeparation)
                }
            }
        }
    }

    @Test func canonicalModePinsFirstWarriorAtZero() throws {
        let config = BattleConfig.standard
        let warriors = try threeImps(config)
        for seed in UInt64(1)...10 {
            let loaded = try Loader.place(
                warriors, config: config, seed: seed, mode: .canonical)
            #expect(loaded[0].loadAddress == 0)
            let addresses = loaded.map(\.loadAddress)
            for i in addresses.indices {
                for j in addresses.indices where i < j {
                    #expect(Loader.circularDistance(
                        addresses[i], addresses[j], coreSize: config.coreSize)
                        >= config.minSeparation)
                }
            }
        }
        let a = try Loader.place(warriors, config: config, seed: 9, mode: .canonical)
        let b = try Loader.place(warriors, config: config, seed: 9, mode: .canonical)
        #expect(a.map(\.loadAddress) == b.map(\.loadAddress))
    }

    @Test func impossiblePlacementThrows() throws {
        let config = BattleConfig(coreSize: 200, minSeparation: 100)
        let warriors = try threeImps(config)
        #expect(throws: PlacementError.self) {
            try Loader.place(warriors, config: config, seed: 1)
        }
    }

    @Test func explicitPlacementNormalizes() throws {
        let config = testConfig
        let warriors = try threeImps(config)
        let loaded = try Loader.place(warriors, config: config, addresses: [0, -1, 801])
        #expect(loaded.map(\.loadAddress) == [0, 799, 1])
    }

    @Test func invalidPinCountAndExtremeAddresses() throws {
        let warriors = try threeImps(.standard)
        #expect(throws: PlacementError.wrongAddressCount) {
            try Loader.place(warriors, config: .standard, seed: 1, pins: [0, nil])
        }
        #expect(Loader.circularDistance(Int.min, Int.max, coreSize: 8) == 1)
        #expect(Loader.circularDistance(0, Int.min, coreSize: 8) == 0)
        #expect(Loader.circularDistance(-1, 1, coreSize: Int.max) == 2)
    }

    @Test func handBuiltWarriorsAndPSpaceRespectCoreBounds() throws {
        var config = BattleConfig(coreSize: 80, pspaceEnabled: true, pspaceSizeOverride: 0)
        let code = [
            Instruction.background,
            Instruction(.ldp, .ab, .immediate, -1, .direct, 1),
            Instruction(.stp, .ab, .immediate, Int.min, .immediate, Int.max)
        ]
        let warrior = LoadedWarrior(id: 0, code: code, orgOffset: 1, loadAddress: Int.max)
        let fresh = Engine(config: config, warriors: [warrior])
        #expect(fresh.pspaces == [[79, 0, 0, 0, 0]])
        config.pspaceSizeOverride = -1
        #expect(config.pspaceSize == 5)
        config.pspaceSizeOverride = 2
        var engine = Engine(config: config, warriors: [warrior], pspaces: [[80, -1, 123]])
        #expect(engine.pspaces == [[0, 79]])
        let pc = config.norm(config.norm(Int.max) + 1)
        #expect(engine.queues[0].front == pc)
        #expect(engine.core[pc].aValue == 79)
        #expect(engine.core[pc + 1].bValue == config.norm(Int.max))
        let original = engine
        let read = try stepRequired(&engine)
        #expect(engine.core[pc + 1].bValue == 79)
        let write = try stepRequired(&engine)
        #expect(engine.pspaces == [[0, config.norm(Int.min)]])
        engine.unstep(write)
        engine.unstep(read)
        #expect(engine == original)
    }
}
