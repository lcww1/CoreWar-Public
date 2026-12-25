import CoreWarKit
import Testing
@testable import CoreWarUI

@MainActor
struct CellNavigationTests {
    @Test func processHistoryDescribesTheViewedCycleAndSampledRecording() {
        let session = BattleSession()
        #expect(session.processHistorySummary == "No process history")
        session.slots[0].source = "SPL 0\nJMP 0"
        session.slots[1].source = "JMP 0"
        session.applyPreset(.nano)
        for _ in 0..<10 { session.stepCycle() }
        let history = session.processHistorySummary
        #expect(history.contains("Processes at cycle 10"))
        #expect(history.contains("W2, 1 live, sampled peak 1"))
        let count = session.engine?.queues[0].count ?? 0
        #expect(count > 1)
        session.seek(to: 0)
        #expect(session.processHistorySummary.contains("Processes at cycle 0"))
        #expect(session.processHistorySummary.contains("W1, 1 live, sampled peak \(count)"))
    }

    @Test func manualEditsRemainUnownedAcrossReplayUntilWrittenAgain() throws {
        let session = BattleSession()
        session.loadBattle()
        session.stepOnce()
        let target = 3416
        #expect(session.render.owner[target] == 0)
        session.poke(address: target, instruction: .background)
        #expect(session.render.owner[target] == RenderModel.userEdit)
        session.stepBack()
        #expect(session.render.owner[target] == 0)
        session.stepOnce()
        #expect(session.render.owner[target] == RenderModel.userEdit)
        for _ in 0..<6 { session.stepOnce() }
        #expect(session.render.owner[target] == 0)
        session.seek(to: 1)
        #expect(session.render.owner[target] == RenderModel.userEdit)
        #expect(session.cellOwnerLabel(target) == "Edited")
    }

    @Test func editReportsUseTheVisibleCycleAndActualWriter() throws {
        let session = BattleSession()
        session.loadBattle()
        session.stepCycle()
        let edit = Instruction(.jmp, .b, .direct, 0, .direct, 0)
        session.poke(address: 3414, instruction: edit)
        #expect(session.provenance(of: 3414) == .poke(cycle: 1, step: 2))
        #expect(session.conversionReports().first?.nextCode == .userEdit)
        session.stepOnce()
        session.poke(address: 4292, instruction: .background)
        session.stepOnce()
        #expect(session.conversionReports().last?.nextCode == .eliminated)
    }

    @Test func addressingModesRemainDistinctAtAnyPunctuationVerbosity() {
        #expect(Set(AddressMode.allCases.map(\.spokenName)).count == 8)
        let move = Instruction(.mov, .i, .direct, 2, .bIndirect, 2)
        #expect(move.spokenDescription == "MOV.I, direct 2, B indirect 2")
        let add = Instruction(.add, .ab, .immediate, 5, .direct, 3)
        #expect(add.spokenDescription == "ADD.AB, immediate 5, direct 3")
    }

    @Test func goToCellRevealsInspectorAndPausesWithoutMovingTime() {
        let session = BattleSession()
        session.requestCellAddress()
        #expect(!session.addressFocusRequested)
        session.loadBattle()
        session.battleFocusMode = true
        session.inspectorTab = .watch
        session.stepOnce()
        session.toggleRun()
        session.requestCellAddress()
        #expect(session.addressFocusRequested)
        #expect(!session.battleFocusMode)
        #expect(session.inspectorTab == .cell)
        #expect(!session.isRunning)
        #expect(session.position == 1)
        #expect(session.pinnedCell == 4291)
        #expect(session.coreSummary.hasPrefix("Cell 4291, MOV.I, direct 0, direct 1"))
        #expect(session.coreSummary.contains("Next W2 Imp at 4291"))
        #expect(session.cellSummary(4291).contains("MOV.I"))
        #expect(session.cellSummary(4291).contains("W2 Imp queued here"))
        #expect(session.cellOwnerLabel(4291) == "W2")
        session.inspectCell(-1)
        session.inspectCell(session.config.coreSize)
        session.revealCell(80_000)
        #expect(session.pinnedCell == 4291)
    }

    @Test func nearbyCellsWrapAndTrackCurrentRecording() {
        let session = BattleSession()
        session.loadBattle()
        session.inspectCell(0)
        #expect(session.nearbyAddresses == [7998, 7999, 0, 1, 2])
        session.moveInspection(by: -1)
        #expect(session.pinnedCell == 7999)
        session.moveInspection(by: 1)
        #expect(session.pinnedCell == 0)
        session.inspectCell(4292)
        #expect(session.cellOwnerLabel(4292) == "Untouched")
        session.stepCycle()
        #expect(session.cellOwnerLabel(4292) == "W2")
        session.stepBack()
        #expect(session.cellOwnerLabel(4292) == "Untouched")
        session.toggleWatch(4292)
        #expect(session.cellSummary(4292).contains("Pauses on write"))
        session.toggleWatchPause(4292)
        #expect(session.cellSummary(4292).contains("Monitored"))
        session.poke(address: 4292, instruction: .background)
        #expect(session.cellOwnerLabel(4292) == "Untouched")
        #expect(session.tip == 2)
        session.poke(address: 4292, instruction: Instruction(.jmp, .b, .direct, 0, .direct, 0))
        #expect(session.cellOwnerLabel(4292) == "Edited")
    }

    @Test func loadPulsesMarkBothEntriesAndExpireOnScrub() {
        let session = BattleSession()
        session.loadBattle()
        #expect(session.render.pulses.map(\.address) == [3413, 4291])
        session.stepCycle()
        session.stepBack()
        #expect(session.render.pulses.isEmpty)
        session.reset()
        #expect(session.render.pulses.map(\.warrior) == [0, 1])
        session.slots[0].source = "bad instruction"
        session.loadBattle()
        #expect(session.render.pulses.isEmpty)
        #expect(session.nearbyAddresses.isEmpty)
    }
}
