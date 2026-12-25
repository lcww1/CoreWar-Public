import Testing
import CoreWarKit
@testable import CoreWarUI

@MainActor
struct IntroLessonTests {
    @Test func feedbackFollowsTheCurrentGuess() {
        let lesson = IntroLesson()
        #expect(lesson.predictionFeedback == nil)
        lesson.predict(4291)
        #expect(lesson.predictionFeedback?.contains("source") == true)
        lesson.predict(4290)
        #expect(lesson.predictionFeedback?.contains("forward") == true)
        lesson.predict(4292)
        #expect(lesson.predictionFeedback?.contains("4292") == true)
        lesson.followPointer()
        #expect(lesson.predictionFeedback == nil)
        lesson.predict(3416)
        #expect(lesson.predictionFeedback?.contains("3416") == true)
        lesson.predict(3420)
        #expect(lesson.predictionFeedback?.contains("first hit") == true)
        lesson.predict(3424)
        #expect(lesson.predictionFeedback?.contains("3424") == true)
    }

    @Test func predictionsAndFatalWrite() async throws {
        let lesson = IntroLesson()
        let battle = lesson.session
        #expect(!battle.workspaceRestoreAttempted)
        #expect(battle.slots.map(\.loadAddress) == [3413, 4291])
        #expect(battle.selectedWarrior == 1)
        #expect(battle.lessonCellHistory(4291).contains("Imp’s original program"))
        #expect(battle.lessonCellHistory(4292).contains("Neither warrior"))
        lesson.predict(4291)
        lesson.followPointer()
        #expect(lesson.page == .copy)
        #expect(battle.position == 0)
        lesson.predict(4292)
        #expect(battle.position == 2)
        #expect(battle.engine?.core[4292] == battle.engine?.core[4291])
        lesson.followPointer()
        #expect(lesson.page == .pointer)
        #expect(battle.position == 3)
        #expect(battle.pinnedCell == 3420)
        lesson.predict(3416)
        await lesson.runOriginal()
        #expect(battle.position == 3)
        lesson.predict(3424)
        #expect(battle.position == 9)
        #expect(battle.pinnedCell == 3424)
        await lesson.runOriginal()
        try #require(lesson.failure == nil)
        #expect(lesson.outcome?.survivors == [0])
        #expect(lesson.outcome?.cycle == 2617)
        #expect(lesson.currentMoment == .kill)
        #expect(battle.lastRecord?.pc == 6908)
        #expect(battle.lastRecord?.instruction.opcode == .dat)
        lesson.stepBack()
        #expect(lesson.currentMoment == .plant)
        #expect(battle.lastRecord?.warrior == 0)
        #expect(battle.engine?.core[6908].opcode == .dat)
        #expect(battle.lessonCellHistory(6908) == "Dwarf last wrote this cell in cycle 2617.")
        lesson.stepBack()
        #expect(lesson.currentMoment == .before)
        #expect(battle.lastRecord?.cycle == 2616)
        #expect(battle.lastRecord?.warrior == 1)
        #expect(battle.engine?.core[6908].opcode == .mov)
        #expect(battle.lessonCellHistory(6908) == "Imp last wrote this cell in cycle 2616.")
        lesson.show(.plant)
        #expect(lesson.currentMoment == .plant)
        lesson.show(.kill)
        #expect(battle.position == battle.tip)
    }

    @Test func oneDigitChangesWinnerToTie() async throws {
        let lesson = IntroLesson()
        lesson.predict(4292)
        lesson.followPointer()
        lesson.predict(3424)
        await lesson.runOriginal()
        let first = lesson.session
        lesson.edit()
        for invalid in ["4", "55", "-1", ""] {
            lesson.digit = invalid
            await lesson.runVariation()
            #expect(lesson.session === first)
        }
        lesson.digit = "5"
        await lesson.runVariation()
        try #require(lesson.failure == nil)
        let second = lesson.session
        #expect(second.seed == first.seed)
        #expect(second.slots.map(\.loadAddress) == first.slots.map(\.loadAddress))
        #expect(second.slots[1].source == first.slots[1].source)
        let source = second.slots[0].source
        #expect(source.contains("ADD.AB  #5, $3"))
        #expect(source.replacingOccurrences(of: "#5", with: "#4") == first.slots[0].source)
        #expect(lesson.outcome?.survivors == [0, 1])
        #expect(lesson.outcome?.cycle == 80_000)
        #expect(second.tip == 160_000)
        #expect(lesson.currentMoment == .bothCopy)
        lesson.show(.takeover)
        #expect(second.lastRecord?.cycle == 7121)
        #expect(second.lastRecord?.warrior == 1)
        #expect(second.engine?.core[3413].opcode == .mov)
        for (turn, warrior) in [(IntroLesson.Moment.firstCopy, 0), (.bothCopy, 1)] {
            lesson.show(turn)
            #expect(second.lastRecord?.cycle == 7122)
            #expect(second.lastRecord?.warrior == warrior)
            #expect(second.lastRecord?.pc == 3413)
            #expect(second.lastRecord?.instruction.opcode == .mov)
        }
        lesson.show(.limit)
        #expect(second.engine?.outcome == lesson.outcome)
        #expect(second.pinnedCell == 4291)
        #expect(second.engine?.queues[0].front == second.pinnedCell)
        #expect(second.engine?.queues[1].front == second.pinnedCell)
        lesson.show(.takeover)
        #expect(second.pinnedCell == 3413)
        lesson.restart()
        #expect(lesson.page == .copy)
        #expect(lesson.session.position == 0)
        #expect(lesson.session.slots[0].source == Scenarios.dwarfSource)
        #expect(lesson.checkpoints.isEmpty)
        #expect(lesson.outcome == nil)
    }

    @Test func restartDuringRecordingCannotReplaceTheNewLessonOrFreePlay() async throws {
        let free = BattleSession()
        free.loadBattle()
        free.stepOnce()
        free.slots[0].source = ";name My unsaved draft"
        free.toggleWatch(42)
        let lesson = IntroLesson()
        lesson.predict(4292)
        lesson.followPointer()
        lesson.predict(3424)
        await lesson.runOriginal()
        lesson.edit()
        try #require(lesson.page == .edit)
        lesson.digit = "5"
        let run = Task { await lesson.runVariation() }
        while lesson.page == .edit { await Task.yield() }
        let previous = lesson.session
        lesson.restart()
        await run.value
        #expect(!previous.isRunning)
        #expect(lesson.page == .copy)
        #expect(lesson.outcome == nil)
        #expect(lesson.failure == nil)
        #expect(lesson.session.position == 0)
        #expect(lesson.session !== previous)
        #expect(free.slots[0].source == ";name My unsaved draft")
        #expect(free.watchedCells == [42])
        #expect(free.position == 1)
        #expect(free.tip == 1)
    }
}
