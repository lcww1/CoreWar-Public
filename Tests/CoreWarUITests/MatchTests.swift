import Testing
import Foundation
@testable import CoreWarUI
@testable import CoreWarKit

// Run the real session task. Snapshot capture and other main-actor tests can
// delay progress without implying that a match has failed.
@MainActor
func finishedMatch(_ session: BattleSession) async throws -> MatchState {
    session.runMatch()
    let task = try #require(session.matchTask)
    await task.value
    try #require(!session.isMatchRunning)
    let match = try #require(session.match)
    try #require(match.results.count == session.matchRounds)
    return match
}

@MainActor
@Suite struct MatchTests {

    /// Fast match config: tiny core, short rounds, P-space on.
    private var config: BattleConfig {
        BattleConfig(coreSize: 800, maxCycles: 300, maxProcesses: 800,
                     maxLength: 100, minSeparation: 20,
                     pspaceEnabled: true)
    }

    private func session() -> BattleSession {
        let session = BattleSession()
        session.config = config
        session.pauseOnElimination = false
        return session
    }

    /// Drive a match synchronously through the internal round computation.
    private func runRounds(
        _ session: BattleSession, sources: [String], rounds: Int, masterSeed: UInt64
    ) throws -> [MatchRoundResult] {
        let assembled = try sources.map {
            try Assembler.assembleOrThrow($0, config: session.config,
                                          warriorCount: sources.count, rounds: rounds)
        }
        var runner = MatchRunner(warriors: assembled, config: session.config, seed: masterSeed)
        var results: [MatchRoundResult] = []
        for _ in 0..<rounds { results.append(try runner.nextRound()) }
        return results
    }

    @Test func matchesAreDeterministicAndRotateFirstMover() throws {
        let session = self.session()
        let sources = [Scenarios.dwarfSource, Scenarios.impSource]
        let first = try runRounds(session, sources: sources, rounds: 6, masterSeed: 99)
        let second = try runRounds(session, sources: sources, rounds: 6, masterSeed: 99)
        #expect(first.map(\.outcome) == second.map(\.outcome))
        #expect(first.map(\.placements) == second.map(\.placements))
        #expect(first.map(\.startingSlot) == [0, 1, 0, 1, 0, 1])
        let different = try runRounds(session, sources: sources, rounds: 6, masterSeed: 100)
        #expect(first.map(\.placements) != different.map(\.placements))
    }

    @Test func pspaceCarriesBetweenRoundsWithCellZeroResults() throws {
        let session = self.session()
        // Saver stores 42 into P-space cell 3 and loops forever.
        let saver = """
        ;name Saver
        STP.AB #42, #3
        JMP $0, $0
        """
        let results = try runRounds(
            session, sources: [saver, Scenarios.impSource], rounds: 2, masterSeed: 7)
        // Round 1 enters with virgin P-space (cell 0 = CORESIZE-1, V11a)...
        #expect(results[0].pspacesBefore[0][3] == 0)
        #expect(results[0].pspacesBefore[0][0] == config.coreSize - 1)
        // ...round 2 sees the STP write and the round-1 result in cell 0.
        #expect(results[1].pspacesBefore[0][3] == 42)
        let survivors = results[0].outcome.survivors
        let expectedCell0 = survivors.contains(0) ? survivors.count : 0
        #expect(results[1].pspacesBefore[0][0] == expectedCell0)
    }

    @Test func replayRoundReproducesTheRecordedOutcome() async throws {
        let session = self.session()
        session.slots[0].source = Scenarios.dwarfSource
        session.slots[1].source = Scenarios.impSource
        session.matchRounds = 4
        session.loadBattle()
        // Run the match through the public API and wait for completion.
        let match = try await finishedMatch(session)
        #expect(match.results.count == 4)
        #expect(match.wins.reduce(0, +) + match.ties == 4)
        // Replay round 3 in the sandbox and run it out: identical outcome.
        let recorded = match.results[2]
        session.replayRound(recorded)
        #expect(session.phase == .loaded)
        #expect(session.engine?.nextWarrior == recorded.startingSlot)
        while session.phase != .ended {
            session.stepOnce()
        }
        #expect(session.engine?.outcome == recorded.outcome)
    }

    @Test func replayRevalidatesCurrentBuffersUnderRestoredRules() async throws {
        let s = session()
        s.slots[0].source = ";assert CORESIZE == 800\nJMP 0"
        s.slots[1].source = "DAT 0,0"
        s.matchRounds = 2
        let previous = try await finishedMatch(s)
        s.applyPreset(.nano)
        try #require(!s.slots[0].diagnostics.isEmpty)
        s.slots[1].source = ";assert CORESIZE == 80\nJMP 0"
        s.replayRound(previous.results[1])
        #expect(s.slots[0].diagnostics.isEmpty)
        #expect(!s.slots[1].diagnostics.isEmpty)
        #expect(s.slots[1].isEdited)
        #expect(s.engine?.nextWarrior == 1)
    }

    @Test func replayRetainsAssemblyContextAcrossNewMatchAndNoOpDrops() async throws {
        let s = session()
        s.slots[0].source = "JMP 0"
        s.slots[1].source = "DAT #0, #ROUNDS"
        s.matchRounds = 4
        let first = try await finishedMatch(s)
        s.replayRound(first.results[1])
        s.stepOnce()
        #expect(!s.replayIsFromPreviousMatch)
        s.moveWarrior(from: 0, before: 1)
        s.moveWarrior(from: 1, before: 2)
        #expect(s.position == 1)
        #expect(s.match?.results.count == 4)
        s.matchRounds = 1
        _ = try await finishedMatch(s)
        #expect(s.replayingRound == 2)
        #expect(s.replayIsFromPreviousMatch)
        #expect(s.assembledPreview(for: 1)?.code.first?.bValue == 4)
        let during = try s.parseInstruction("DAT 0, #ROUNDS").get()
        #expect(during.bValue == 4)
        s.reset()
        #expect(s.replayingRound == nil)
        let after = try s.parseInstruction("DAT 0, #ROUNDS").get()
        #expect(after.bValue == 1)
    }

    @Test func startingSlotRotatesWhoMovesFirst() throws {
        let imp = try Assembler.assembleOrThrow(Scenarios.impSource, config: config)
        let loaded = try Loader.place([imp, imp], config: config, addresses: [0, 400])
        var engine = Engine(config: config, warriors: loaded, startingSlot: 1)
        #expect(engine.nextWarrior == 1)
        let record = engine.step()
        #expect(record?.warrior == 1)   // warrior 2 moves first this round
        #expect(engine.step()?.warrior == 0)
    }

    @Test func roundEndAcknowledgmentResetsOnLoad() {
        let session = BattleSession()
        session.config = config
        session.loadBattle()
        #expect(!session.roundEndAcknowledged)
        session.roundEndAcknowledged = true
        session.loadBattle()
        #expect(!session.roundEndAcknowledged)  // fresh battle, fresh banner
    }

    @Test func pspaceToggleDoesNotDisturbPresetIdentity() {
        // Regression: enabling P-space made the preset picker fall back to
        // "Standard" while the core size stayed put.
        let session = BattleSession()
        session.applyPreset(.tiny)
        #expect(session.config.coreSize == 800)
        session.config.pspaceEnabled = true
        session.loadBattle()
        #expect(session.config.coreSize == 800)  // core untouched
        #expect(BattleSession.sameBattleParameters(session.config, .tiny))   // still reads as Tiny
        #expect(!BattleSession.sameBattleParameters(session.config, .standard))
        // And switching presets preserves the P-space choice.
        session.applyPreset(.nano)
        #expect(session.config.coreSize == 80)
        #expect(session.config.pspaceEnabled)
    }

    @Test func cancelMatchStopsCleanly() async throws {
        let session = self.session()
        session.config.maxCycles = 80_000   // long rounds so cancel lands mid-match
        session.slots[0].source = Scenarios.impSource
        session.slots[1].source = Scenarios.impSource
        session.matchRounds = 500
        session.loadBattle()
        session.runMatch()
        let running = session.matchTask
        await Task.yield()
        session.cancelMatch()
        #expect(!session.isMatchRunning)
        let done = session.match?.results.count ?? 0
        await running?.value
        #expect(session.match?.results.count == done)
    }

    @Test func aCancelledMatchCannotPublishIntoItsReplacement() async throws {
        let s = session()
        s.matchRounds = 5
        s.slots[0].source = "DAT 0,0"
        s.slots[1].source = "JMP 0"
        s.runMatch()
        let old = try #require(s.matchTask)
        s.cancelMatch()
        s.slots[0].source = "JMP 0"
        s.runMatch()
        let replacement = try #require(s.matchTask)
        await old.value
        #expect(s.isMatchRunning || s.match?.results.count == 5)
        await replacement.value
        #expect(!s.isMatchRunning)
        #expect(s.match?.results.map(\.id) == [0, 1, 2, 3, 4])
        #expect(s.match?.ties == 5)
        s.runMatch()
        let discarded = try #require(s.matchTask)
        s.removeWarrior(at: 1)
        await discarded.value
        #expect(s.match == nil)
        #expect(s.matchTask == nil)
    }

    @Test func rewatchRestoresStarterAndPSpaceWithoutReplacingEditedSource() async throws {
        let s = session()
        s.slots[0].source = "STP.AB #42, #3\nJMP 0"
        s.slots[1].source = "JMP 0"
        s.matchRounds = 2
        s.runMatch()
        await s.matchTask?.value
        let round = try #require(s.match?.results.last)
        s.slots[0].source = "DAT 0,0"
        s.seed = 12345
        s.replayRound(round)
        let start = try #require(s.engine)
        #expect(start.nextWarrior == 1)
        #expect(start.pspaces[0][3] == 42)
        #expect(start.pspaces[0][0] == 2)
        for _ in 0..<600 { s.stepOnce() }
        #expect(s.engine?.outcome == round.outcome)
        let length = s.tip
        s.rewatch()
        #expect(s.tip == length)
        #expect(s.position == 0)
        #expect(s.engine == start)
        #expect(s.slots[0].isEdited)
        #expect(s.slots[0].source == "DAT 0,0")
        #expect(s.seed == 12345)
        s.seek(to: length)
        #expect(s.engine?.outcome == round.outcome)
    }

    @Test func recorderStopsBeforeAnUnrecordedTurnAndStillRewinds() throws {
        let s = BattleSession(recorder: Recorder(limit: 2))
        s.loadBattle()
        let initial = try #require(s.engine)
        s.stepOnce()
        s.stepOnce()
        let final = try #require(s.engine)
        s.stepOnce()
        #expect(s.position == 2)
        #expect(s.tip == 2)
        #expect(s.engine == final)
        #expect(s.loadError != nil)
        s.seek(to: 0)
        #expect(s.engine == initial)
        s.stepCycle()
        #expect(s.engine == final)
    }
}
