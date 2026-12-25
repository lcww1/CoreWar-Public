import Testing
import Foundation
@testable import CoreWarUI
@testable import CoreWarKit

private func quickConfig(maxCycles: Int = 60) -> BattleConfig {
    BattleConfig(coreSize: 800, maxCycles: maxCycles, maxProcesses: 800,
                 maxLength: 100, minSeparation: 20)
}

@MainActor
private func loadedSession(maxCycles: Int = 60) -> BattleSession {
    let session = BattleSession()
    session.config = quickConfig(maxCycles: maxCycles)
    session.pauseOnElimination = false
    session.loadBattle()
    return session
}

@MainActor
@Suite struct TimeTravelTests {
    @Test func eliminatingWithoutPausingStillRecordsWhyItDied() throws {
        let session = loadedSession()
        session.slots[0].source = "DAT 0,0"
        session.slots[1].source = "JMP 0"
        session.addWarrior(source: "JMP 0")
        session.inspectorTab = .watch
        session.stepCycle()
        #expect(session.position == 3)
        #expect(session.inspectorTab == .watch)
        let report = try #require(session.postMortem)
        #expect(report.warrior == 0)
        #expect(report.fatalStep == 0)
        // Edits following a death don't invalidate the report.
        session.poke(address: 3, instruction: Instruction(.spl, .b, .direct, 0, .direct, 0))
        #expect(session.postMortem == report)
    }

    @Test func jumpingAcrossAnEliminationRestoresItsReportAfterRewatch() throws {
        let session = BattleSession()
        session.slots[0].source = "JMP 0"
        session.slots[1].source = "DAT 0,0"
        session.loadBattle()
        session.stepCycle()
        let report = try #require(session.postMortem)
        session.rewatch()
        #expect(session.postMortem == nil)
        session.inspectorTab = .cell
        session.seek(to: session.tip)
        #expect(session.postMortem == report)
        #expect(session.inspectorTab == .cell)
        session.stepBack()
        session.poke(address: report.fatalPC, instruction: Instruction(.jmp, .b, .direct, 0, .direct, 0))
        #expect(session.postMortem == nil)
    }

    @Test func editingThePastShowsTheNewOutcomeAfterExploringTheOldOne() async throws {
        let session = loadedSession()
        session.slots[0].source = "JMP 0"
        session.slots[1].source = "DAT 0,0"
        session.loadBattle()
        session.stepCycle()
        try #require(session.showsRoundEndBanner)
        session.roundEndAcknowledged = true
        session.stepBack()
        let address = try #require(session.slots[1].loadAddress)
        session.poke(address: address, instruction: Instruction(.jmp, .b, .direct, 0, .direct, 0))
        let result = await session.finishRecording()
        #expect(result?.survivors == [0, 1])
        #expect(session.showsRoundEndBanner)
    }

    @Test func equivalentPokePreservesTheRecordedFutureAndPostMortem() throws {
        let session = BattleSession()
        session.slots[0].source = "JMP 0"
        session.slots[1].source = "DAT 0, 0"
        session.loadBattle()
        session.stepCycle()
        let report = try #require(session.postMortem)
        let final = session.engine
        session.stepBack()
        let pc = try #require(session.slots[0].loadAddress)
        var same = try #require(session.engine?.core[pc])
        session.poke(address: pc, instruction: same)
        same.aValue -= session.config.coreSize
        same.bValue += session.config.coreSize
        session.poke(address: pc, instruction: same)
        #expect(session.tip == 2)
        #expect(session.position == 1)
        #expect(session.postMortem == report)
        #expect(session.provenance(of: pc) == nil)
        #expect(session.recorder.pokes.isEmpty)
        session.jumpToKill()
        #expect(session.engine == final)
    }

    @Test func pokeExpressionsUseTheWholeRoster() throws {
        let session = loadedSession()
        session.addWarrior()
        let instruction = try session.parseInstruction("DAT #WARRIORS, #0").get()
        #expect(instruction.aValue == 3)
    }

    @Test func cycleStepStopsAtAWriteAndCanFinishThePartialCycle() throws {
        let session = loadedSession()
        let dwarf = try #require(session.slots[0].loadAddress)
        let address = session.config.norm(dwarf + 3)
        session.toggleWatch(address)
        session.inspectorTab = .watch
        session.stepCycle()
        #expect(session.position == 1)
        #expect(session.viewedCycle == 0)
        #expect(session.pinnedCell == address)
        #expect(session.inspectorTab == .cell)
        session.stepCycle()
        #expect(session.position == 2)
        #expect(session.viewedCycle == 1)
    }

    @Test func pauseAtCycleStopsBeforeItsFirstTurn() async {
        let session = loadedSession()
        session.pauseAtCycle = 0
        session.stepOnce()
        #expect(session.position == 0)
        #expect(session.pauseAtCycle == nil)
        session.pauseAtCycle = 1
        session.stepCycle()
        #expect(session.position == 2)
        #expect(session.pauseAtCycle == nil)
        session.pauseAtCycle = 3
        let outcome = await session.finishRecording()
        #expect(outcome == nil)
        #expect(session.phase == .paused)
        #expect(session.viewedCycle == 3)
        #expect(session.position == 6)
        #expect(session.lastRecord?.cycle == 2)
        #expect(session.engine?.nextWarrior == 0)
        #expect(session.pauseAtCycle == nil)
        session.stepOnce()
        #expect(session.lastRecord?.cycle == 3)
    }

    @Test func stepBackReturnsToIdenticalState() {
        let session = loadedSession()
        for _ in 0..<10 { session.stepOnce() }
        let engineAt10 = session.engine
        session.stepOnce()
        session.stepBack()
        #expect(session.position == 10)
        #expect(session.engine == engineAt10)
        #expect(session.isAtTip == false)
        #expect(session.tip == 11)
    }

    @Test func replayForwardMatchesHistoryAndReachesTip() {
        let session = loadedSession()
        for _ in 0..<20 { session.stepOnce() }
        let tipEngine = session.engine
        session.seek(to: 5)
        #expect(session.position == 5)
        #expect(session.viewedCycle == session.engine!.cycle)
        session.seek(to: 20)
        #expect(session.position == 20)
        #expect(session.engine == tipEngine)
        #expect(session.isAtTip)
    }

    @Test func longSeekUsesSnapshotsAndStaysConsistent() async throws {
        let session = loadedSession(maxCycles: Recorder.snapshotStride + 100)
        session.slots[0].source = "JMP 0"
        session.slots[1].source = "JMP 0"
        session.loadBattle()
        _ = await session.finishRecording()
        // Branch exactly at a periodic snapshot. The newer, edited snapshot
        // must win for every later seek, even after a second edit there.
        session.seek(to: Recorder.snapshotStride)
        let before = try #require(session.engine)
        session.poke(address: 3, instruction: Instruction(.spl, .b, .direct, 0, .direct, 0))
        session.poke(address: 3, instruction: Instruction(.jmp, .b, .direct, 4, .direct, 0))
        let edited = try #require(session.engine)
        _ = await session.finishRecording()
        let tip = session.tip
        let tipEngine = session.engine
        try #require(tip > 2 * Recorder.snapshotStride)
        session.seek(to: Recorder.snapshotStride - 1)
        var restored = try #require(session.engine)
        _ = restored.step()
        #expect(restored == before)
        session.seek(to: 3)
        #expect(session.position == 3)
        session.seek(to: Recorder.snapshotStride + 4)
        var expected = edited
        for _ in 0..<4 { _ = expected.step() }
        #expect(session.engine == expected)
        session.seek(to: 3)
        session.seek(to: tip)
        #expect(session.engine == tipEngine)
        #expect(session.phase == .ended)
    }

    @Test func seekToZeroShowsInitialState() {
        let session = loadedSession()
        for _ in 0..<15 { session.stepOnce() }
        session.seek(to: 0)
        #expect(session.position == 0)
        #expect(session.engine?.cycle == 0)
        #expect(session.lastRecord == nil)
        #expect(session.engine?.outcome == nil)
    }

    @Test func provenanceFindsDwarfBombs() {
        let session = loadedSession()
        // Dwarf at slot 0: after 6 steps it has bombed (dwarf+3)+4 and +8.
        for _ in 0..<6 { session.stepOnce() }
        let dwarfBase = session.slots[0].loadAddress!
        let bombAddress = (dwarfBase + 7) % 800
        let provenance = session.provenance(of: bombAddress)
        #expect(provenance?.warrior == 0)
        // The write index also serves scrub-time ownership rebuilds.
        let owners = session.recorder.owners(at: session.position, coreSize: 800)
        #expect(owners[bombAddress] == 0)
    }

    @Test func pokeBranchesTimelineAndKeepsHistoryScrubbable() {
        let session = loadedSession()
        for _ in 0..<12 { session.stepOnce() }
        session.seek(to: 6)
        let target = (session.slots[0].loadAddress! + 200) % 800
        session.poke(address: target, instruction: Instruction(.spl, .b, .direct, 0, .direct, 0))
        // Forward segment discarded; poke recorded at step 6.
        #expect(session.tip == 6)
        #expect(session.recorder.pokes.count == 1)
        #expect(session.engine?.core[target].opcode == .spl)
        // History before the branch still scrubbable; crossing the poke
        // boundary reverts and reapplies the edit.
        session.seek(to: 2)
        #expect(session.engine?.core[target].opcode == .dat)  // background
        session.seek(to: 6)
        #expect(session.engine?.core[target].opcode == .spl)
        // And the branch replays deterministically.
        for _ in 0..<5 { session.stepOnce() }
        session.seek(to: 6)
        session.seek(to: 11)
        #expect(session.position == 11)
    }

    @Test func pokeProvenanceAppearsAndRevertsAcrossItsStep() {
        let session = loadedSession()
        for _ in 0..<12 { session.stepOnce() }
        session.seek(to: 6)
        // One background cell and one inside the dwarf's original load span —
        // both used to misreport as "untouched"/"original code — unmodified"
        // after a poke, because provenance only consulted coreWrites.
        let dwarfBase = session.slots[0].loadAddress!
        let background = (dwarfBase + 200) % 800
        #expect(session.provenance(of: background) == nil)
        #expect(session.provenance(of: dwarfBase) == nil)
        let spl = Instruction(.spl, .b, .direct, 0, .direct, 0)
        session.poke(address: background, instruction: spl)
        session.poke(address: dwarfBase, instruction: spl)
        guard case .poke(_, 6)? = session.provenance(of: background) else {
            Issue.record("poked background cell must report poke provenance")
            return
        }
        guard case .poke(_, 6)? = session.provenance(of: dwarfBase) else {
            Issue.record("poked original-code cell must report poke provenance")
            return
        }
        // The edit remains the provenance after running past its step...
        for _ in 0..<4 { session.stepOnce() }
        guard case .poke(_, 6)? = session.provenance(of: background) else {
            Issue.record("poke provenance must survive running forward")
            return
        }
        // ...vanishes when viewing history from before the edit...
        session.seek(to: 5)
        #expect(session.provenance(of: background) == nil)
        #expect(session.provenance(of: dwarfBase) == nil)
        // ...and reappears when crossing forward over its step again.
        session.seek(to: 6)
        #expect(session.provenance(of: background) != nil)
    }

    @Test func laterWarriorWriteSupersedesEarlierPoke() {
        let session = loadedSession()
        let dwarfBase = session.slots[0].loadAddress!
        let bomb = (dwarfBase + 7) % 800
        // Poke the dwarf's future bomb site before running: the edit is the
        // provenance until the dwarf actually bombs the cell.
        session.poke(address: bomb, instruction: Instruction(.spl, .b, .direct, 0, .direct, 0))
        guard case .poke(_, 0)? = session.provenance(of: bomb) else {
            Issue.record("expected poke provenance before any writes")
            return
        }
        for _ in 0..<6 { session.stepOnce() }
        #expect(session.provenance(of: bomb)?.warrior == 0)
        if case .poke? = session.provenance(of: bomb) {
            Issue.record("a later warrior write must supersede the poke")
        }
    }

    @Test func postMortemAttributesPokedFatalInstruction() {
        let session = BattleSession()
        session.config = quickConfig(maxCycles: 5000)
        session.slots[0].source = """
        ;name Bystander
        JMP 0
        """
        session.slots[1].source = """
        ;name Victim
        JMP 0
        """
        session.slots[0].pinnedAddress = 0
        session.slots[1].pinnedAddress = 400
        session.pauseOnElimination = true
        session.loadBattle()
        // The user, not a warrior, plants the fatal DAT on the victim's cell.
        guard case .success(let dat) = session.parseInstruction("DAT #7, #7") else {
            Issue.record("failed to parse the poked instruction")
            return
        }
        session.poke(address: 400, instruction: dat)
        session.stepOnce()  // bystander spins
        session.stepOnce()  // victim executes the poked DAT and dies
        let pm = session.postMortem
        #expect(pm?.warrior == 1)
        #expect(pm?.plantedBy == nil)   // nobody bombed it...
        #expect(pm?.pokedStep == 0)     // ...the user's edit did
        // "Jump to the plant" lands on the poke, with the edit applied.
        session.jumpToPlant()
        #expect(session.position == 0)
        #expect(session.engine?.core[400].opcode == .dat)
    }

    @Test func mutedWatchpointDoesNotPause() {
        let session = loadedSession()
        let dwarfBase = session.slots[0].loadAddress!
        let bomb = (dwarfBase + 7) % 800
        session.toggleWatch(bomb)
        session.toggleWatchPause(bomb)          // monitor only
        #expect(!session.isWatchPausing(bomb))
        #expect(session.armedWatchCells.isEmpty)
        for _ in 0..<12 { session.stepOnce() }  // well past the first bomb write
        #expect(session.engine!.core[bomb].opcode == .dat)  // write happened
        #expect(session.pinnedCell != bomb)     // ...but no watch trigger fired
        session.toggleWatchPause(bomb)          // re-arm
        #expect(session.isWatchPausing(bomb))
    }

    @Test func individualWatchCanBeRemovedAfterFailedPresetChange() {
        let session = loadedSession()
        session.toggleWatch(101)
        session.toggleWatchPause(101)
        session.slots[0].source = "NOT REDCODE"
        session.applyPreset(.nano)
        #expect(session.phase == .setup)
        session.toggleWatch(101)
        #expect(session.watchedCells.isEmpty)
        #expect(session.mutedWatchCells.isEmpty)
        session.toggleWatch(101)
        #expect(session.watchedCells.isEmpty)
    }

    @Test func watchpointPausesRunAtTheWrite() {
        let session = loadedSession()
        let dwarfBase = session.slots[0].loadAddress!
        let bomb = (dwarfBase + 7) % 800
        session.toggleWatch(bomb)
        // Drive the run loop synchronously via stepCycle equivalents: use
        // executeSteps through the public path — simulate by stepping until
        // pause conditions land. The watch triggers inside batched execution.
        while session.phase != .ended {
            session.stepOnce()
            if session.pinnedCell == bomb { break }
        }
        #expect(session.pinnedCell == bomb)
        #expect(session.inspectorTab == .cell)
        #expect(session.engine!.core[bomb].opcode == .dat)
    }

    @Test func eliminationBuildsPostMortemWithPlantProvenance() {
        let session = BattleSession()
        session.config = quickConfig(maxCycles: 5000)
        // W0 bombs the cell right where W1 sits: MOV.I of a DAT onto W1's code.
        session.slots[0].source = """
        ;name Sniper
        MOV.I $2, $398
        JMP 0
        DAT #7, #7
        """
        session.slots[1].source = """
        ;name Victim
        JMP 0
        """
        session.slots[0].pinnedAddress = 0
        session.slots[1].pinnedAddress = 400
        session.pauseOnElimination = true
        session.loadBattle()
        // Step 1: sniper writes DAT onto 400 (wait: $398 from pc 0 → 398?).
        // Place so the bomb lands exactly on the victim's JMP at 400:
        // sniper at 0, MOV.I $2, $400 would target 400. Use 400 directly.
        session.slots[0].source = """
        ;name Sniper
        MOV.I $2, $400
        JMP 0
        DAT #7, #7
        """
        session.loadBattle()
        session.stepOnce()  // sniper plants the bomb on the victim's only cell
        session.stepOnce()  // victim executes the planted DAT and dies
        let pm = session.postMortem
        #expect(pm != nil)
        #expect(pm?.warrior == 1)
        #expect(pm?.fatalPC == 400)
        #expect(pm?.plantedBy == 0)
        #expect(session.inspectorTab == .postMortem)
        #expect(session.phase == .ended)  // last standing ends the round
        // Jumps land on meaningful positions.
        session.jumpToPlant()
        #expect(session.position == 1)
        session.jumpToKill()
        #expect(session.position == 2)
    }

    @Test func placementPinsAreHonored() throws {
        let config = quickConfig()
        let warriors = [
            try Assembler.assembleOrThrow(Scenarios.dwarfSource, config: config),
            try Assembler.assembleOrThrow(Scenarios.impSource, config: config),
        ]
        let loaded = try Loader.place(
            warriors, config: config, seed: 1, pins: [nil, 123])
        #expect(loaded[1].loadAddress == 123)
        let both = try Loader.place(
            warriors, config: config, seed: 1, pins: [700, 100])
        #expect(both.map(\.loadAddress) == [700, 100])
    }

    @Test func shrinkingCoreClearsStalePinnedCellAndWatches() {
        // Regression: clicking the Tiny preset with a cell pinned in the
        // 8000-cell core crashed CellInspector with index-out-of-range.
        let session = BattleSession()
        session.config = .standard
        session.loadBattle()
        session.pinnedCell = 5_000
        session.toggleWatch(6_000)
        session.toggleWatch(50)
        session.config = .tiny
        session.loadBattle()
        #expect(session.pinnedCell == nil)
        #expect(session.watchedCells == [50])
        #expect(session.provenance(of: 5_000) == nil)  // out-of-range is nil, not a crash
        // A pin inside the new core survives.
        session.pinnedCell = 100
        session.config = .nano
        session.loadBattle()
        #expect(session.pinnedCell == nil)  // 100 ≥ 80
    }

    @Test func mirrorImpsTriggerStasisDetection() {
        // Two imps can never interact destructively: the state is periodic
        // with period = coreSize cycles. Detection must fire well before the
        // cycle limit and must not declare a winner.
        let session = BattleSession()
        session.config = BattleConfig(
            coreSize: 800, maxCycles: 8000, maxProcesses: 800,
            maxLength: 100, minSeparation: 20)
        session.slots[0].source = Scenarios.impSource
        session.slots[1].source = Scenarios.impSource
        session.pauseOnElimination = false
        session.loadBattle()
        while session.stasisInfo == nil && session.phase != .ended {
            session.stepOnce()
        }
        let info = session.stasisInfo
        #expect(info != nil)
        #expect(session.phase == .paused)          // paused, not ended: tie is proven, not declared
        #expect(session.engine?.outcome == nil)
        #expect((info?.period ?? 0) % 800 == 0)    // period is a multiple of coreSize
        // Both warriors report full conversion state: alive, executing.
        let reports = session.conversionReports()
        #expect(reports.count == 2)
        #expect(reports.allSatisfy { $0.processes == 1 })
    }

    /// The reported loop: stasis banner → "Run to the formal tie" → Tie
    /// banner → "Explore the core" → the stasis banner resurrected over the
    /// ended round, its run-to-tie button a guaranteed no-op (runToEnd's
    /// guard rejects .ended). The prediction banner must die with the round.
    @Test func stasisBannerYieldsToTheFormalTieForGood() {
        let session = BattleSession()
        session.config = BattleConfig(
            coreSize: 800, maxCycles: 8000, maxProcesses: 800,
            maxLength: 100, minSeparation: 20)
        session.slots[0].source = Scenarios.impSource
        session.slots[1].source = Scenarios.impSource
        session.pauseOnElimination = false
        session.loadBattle()
        while session.stasisInfo == nil && session.phase != .ended {
            session.stepOnce()
        }
        #expect(session.showsStasisBanner == true)
        #expect(session.showsRoundEndBanner == false)

        // "Run to the formal tie" — acknowledged immediately, no lingering
        // banner during the dash to the cycle limit. (The async run task is
        // cancelled and replaced with deterministic stepping.)
        session.runToFormalTie()
        #expect(session.stasisAcknowledged == true)
        #expect(session.showsStasisBanner == false)
        session.pause()
        while session.phase != .ended {
            session.stepOnce()
        }
        #expect(session.showsRoundEndBanner == true)
        #expect(session.showsStasisBanner == false)

        // "Explore the core" — the stasis banner must NOT resurrect.
        session.roundEndAcknowledged = true
        #expect(session.showsRoundEndBanner == false)
        #expect(session.showsStasisBanner == false)
        // The proof itself is still on record — only the banner is moot.
        #expect(session.stasisInfo != nil)
    }

    /// Even unacknowledged (user pressed Space instead of a banner button),
    /// stasis must not outlive the round it predicted.
    @Test func unacknowledgedStasisBannerStillDiesWithTheRound() {
        let session = BattleSession()
        session.config = BattleConfig(
            coreSize: 800, maxCycles: 8000, maxProcesses: 800,
            maxLength: 100, minSeparation: 20)
        session.slots[0].source = Scenarios.impSource
        session.slots[1].source = Scenarios.impSource
        session.pauseOnElimination = false
        session.loadBattle()
        while session.stasisInfo == nil && session.phase != .ended {
            session.stepOnce()
        }
        #expect(session.showsStasisBanner == true)
        while session.phase != .ended {
            session.stepOnce()
        }
        session.roundEndAcknowledged = true
        #expect(session.stasisAcknowledged == false)
        #expect(session.showsStasisBanner == false)  // ended round: prediction moot
    }

    @Test func stasisDetectionResetsOnReload() {
        let session = BattleSession()
        session.config = BattleConfig(
            coreSize: 800, maxCycles: 8000, maxProcesses: 800,
            maxLength: 100, minSeparation: 20)
        session.slots[0].source = Scenarios.impSource
        session.slots[1].source = Scenarios.impSource
        session.pauseOnElimination = false
        session.loadBattle()
        while session.stasisInfo == nil && session.phase != .ended {
            session.stepOnce()
        }
        #expect(session.stasisInfo != nil)
        session.loadBattle()
        #expect(session.stasisInfo == nil)
        #expect(session.stasisAcknowledged == false)
    }

    @Test func conversionReportCountsIntactCellsAndAuthorship() {
        let session = BattleSession()
        session.config = quickConfig(maxCycles: 5000)
        session.slots[0].source = """
        ;name Sniper
        MOV.I $2, $400
        JMP 0
        DAT #7, #7
        """
        session.slots[1].source = """
        ;name Victim
        JMP 0
        """
        session.slots[0].pinnedAddress = 0
        session.slots[1].pinnedAddress = 400
        session.pauseOnElimination = false
        session.loadBattle()
        var reports = session.conversionReports()
        #expect(reports[1].intactCells == 1)               // untouched so far
        #expect(reports[1].executingCodeWrittenBy == nil)  // original code
        session.stepOnce()  // sniper overwrites the victim's only cell
        reports = session.conversionReports()
        #expect(reports[1].intactCells == 0)
        #expect(reports[1].executingCodeWrittenBy == 0)    // about to run Sniper's write
        #expect(reports[0].intactCells == 3)
    }

    @Test func parseInstructionRoundTrips() {
        let session = loadedSession()
        switch session.parseInstruction("MOV.I $0, $1") {
        case .success(let instruction):
            #expect(instruction == Instruction(.mov, .i, .direct, 0, .direct, 1))
        case .failure(let failure):
            Issue.record("unexpected failure: \(failure.message)")
        }
        if case .success = session.parseInstruction("not code") {
            Issue.record("expected failure for invalid instruction")
        }
    }
}
