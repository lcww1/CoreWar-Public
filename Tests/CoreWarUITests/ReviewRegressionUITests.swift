import Foundation
import Testing
import CoreWarKit
import CoreWarUI

@MainActor
@Suite struct ReviewRegressionUITests {
    @Test func matchPassesRoundsToAssembler() async throws {
        let s = BattleSession()
        s.slots[0].source = "DAT #0, #ROUNDS"
        s.slots[1].source = "JMP 0"
        s.matchRounds = 12
        let match = try await finishedMatch(s)
        #expect(match.assembled[0].code[0].bValue == 12)
    }

    @Test func changingPresetCannotSilentlyRedefineReplay() async throws {
        let s = BattleSession()
        s.slots[0].source = "JMP 0"
        s.slots[1].source = "JMP 0"
        s.applyPreset(.tiny)
        s.matchRounds = 2
        let match = try await finishedMatch(s)
        let round = match.results[1]
        s.applyPreset(.nano)
        try #require(s.match != nil)
        s.replayRound(round)
        #expect(s.loadError == nil)
        #expect(s.seed == match.masterSeed)
        var replay = try #require(s.engine)
        #expect(replay.config == .tiny)
        #expect(replay.warriors.map(\.loadAddress) == round.placements)
        while replay.step() != nil {}
        #expect(replay.outcome == round.outcome)
    }

    @Test func overlappingPinsAttributeTheSurvivingInstruction() {
        let s = BattleSession()
        s.slots[0].source = "JMP 0"
        s.slots[1].source = "MOV 0, 1"
        s.slots[0].pinnedAddress = 0
        s.slots[1].pinnedAddress = 0
        s.loadBattle()
        #expect(s.engine?.core[0].opcode == .mov)
        #expect(s.sourceSite(of: 0)?.warrior == 1)
    }

    @Test func aDeadSiblingCannotHaveQueuedTheFinalDeath() throws {
        let s = BattleSession()
        s.slots[0].source = "SPL 2\nJMP 0\nDAT 0, 0"
        s.slots[0].pinnedAddress = 0
        s.slots[1].source = "MOV.I 2, -19\nJMP 0\nDAT 0, 0"
        s.slots[1].pinnedAddress = 20
        s.applyPreset(.nano)
        for _ in 0..<5 { s.stepOnce() }
        let report = try #require(s.postMortem)
        #expect(report.fatalPC == 2)
        #expect(report.hijackPC == nil)
    }

    @Test func soloSurvivalIsNotATie() {
        let s = BattleSession()
        s.removeWarrior(at: 1)
        s.slots[0].source = "JMP 0"
        s.applyPreset(.nano)
        for _ in 0..<128 { s.stepOnce() }
        #expect(!s.showsStasisBanner, "Use a distinct solo survival message or suppress the tie banner.")
    }

    @Test func startupPreservesUnknownWorkspace() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("workspace.json")
        let original = Data(#"{"version":999,"draft":"unpublished"}"#.utf8)
        try original.write(to: file)
        let s = BattleSession(workspace: WorkspaceStore(fileURL: file))
        s.bootstrapWorkspace()
        let bytes = try Data(contentsOf: file)
        #expect(bytes == original, "A newer workspace should remain intact until explicit migration.")
    }

    // Require execution of both the redirect and the pit, not a visit to the pit's address.
    private func trapCycle(seed: UInt64) throws -> Int? {
        let entries = try ["fang", "imp"].map { id in try #require(Library.entry(id)) }
        let pair = try entries.map { try Assembler.assembleOrThrow($0.source, config: .standard) }
        let loaded = try Loader.place(pair, config: .standard, seed: seed, mode: .random)
        var engine = Engine(config: .standard, warriors: loaded)
        let pit = (loaded[0].loadAddress + 1) % engine.config.coreSize
        var priorJump = false
        while let record = engine.step() {
            guard record.warrior == 1 else { continue }
            if priorJump && record.pc == pit && record.instruction.opcode == .spl { return record.cycle }
            priorJump = record.instruction.opcode == .jmp
        }
        return nil
    }

    @Test func advertisedTrapActuallyFires() throws {
        let scenario = try #require(Library.scenarios.first { $0.id == "the-trap" })
        let cycle = try trapCycle(seed: scenario.seed)
        #expect(cycle == 2554)
    }

    @Test func candidateTrapSeed() throws {
        let s = BattleSession()
        s.applyPreset(.nano)
        s.placementMode = .canonical
        let scenario = try #require(Library.scenarios.first { $0.id == "the-trap" })
        s.applyScenario(scenario)
        #expect(s.config == .standard)
        #expect(s.placementMode == .random)
        #expect(s.seed == 37)
        #expect(s.slots.map(\.loadAddress) == [1287, 4362])
        #expect(s.loadError == nil)
    }

    @Test func firstLessonShowsTheDecidingWrite() throws {
        let s = BattleSession()
        s.loadBattle()
        for _ in 0..<6000 where s.canStep { s.stepOnce() }
        let report = try #require(s.postMortem)
        #expect(report.cycle == 2617)
        #expect(report.fatalPC == 6908)
        #expect(report.plantedBy == 0)
        s.jumpToPlant()
        #expect(s.lastRecord?.instruction.opcode == .mov)
        #expect(s.lastRecord?.cycle == 2617)
        s.jumpToKill()
        #expect(s.lastRecord?.instruction.opcode == .dat)
    }

    @Test func oneDigitTurnsTheWinIntoLockstep() throws {
        let dwarf = Scenarios.dwarfSource.replacingOccurrences(of: "#4,", with: "#5,")
        let pair = try [dwarf, Scenarios.impSource].map {
            try Assembler.assembleOrThrow($0, config: .standard)
        }
        let loaded = try Loader.place(pair, config: .standard, seed: 42, mode: .random)
        var engine = Engine(config: .standard, warriors: loaded)
        var atConversion: [StepRecord] = []
        while let step = engine.step() {
            if step.cycle == 7122 { atConversion.append(step) }
        }
        #expect(atConversion.map(\.pc) == [3413, 3413])
        #expect(atConversion.map(\.instruction) == [pair[1].code[0], pair[1].code[0]])
        #expect(engine.outcome?.survivors == [0, 1])
    }
}
