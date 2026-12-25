import CoreWarKit
import Foundation
import Observation

/// A private battle with no workspace bootstrap, library writes or links to
/// the student's sandbox. Every checkpoint is a position in a real recording.
@MainActor @Observable
final class IntroLesson {
    enum Page: Int, CaseIterable {
        case copy, pointer, loss, edit, compare
        var title: String {
            switch self {
            case .copy: "Where will Imp go?"
            case .pointer: "Follow the pointer"
            case .loss: "Why did Imp die?"
            case .edit: "Change one digit"
            case .compare: "Two warriors, one move"
            }
        }
    }

    enum Moment: String, CaseIterable {
        case before = "Imp’s write"
        case plant = "Plant"
        case kill = "Kill"
        case takeover = "Takeover"
        case firstCopy = "Dwarf’s turn"
        case bothCopy = "Imp’s turn"
        case limit = "Final score"
    }

    private(set) var page = Page.copy
    private(set) var session = IntroLesson.makeBattle()
    private(set) var choice: Int?
    private(set) var checkpoints: [Moment: Int] = [:]
    private(set) var outcome: RoundOutcome?
    private(set) var failure: String?
    var digit = "4"

    private static func makeBattle(digit: String = "4") -> BattleSession {
        let battle = BattleSession()
        battle.config = .standard
        battle.seed = 42
        battle.placementMode = .random
        let changed = digit != "4"
        battle.slots[0].source = Scenarios.dwarfSource.replacingOccurrences(
            of: "ADD.AB  #4,", with: "ADD.AB  #\(digit),")
        battle.selectedWarrior = changed ? 0 : 1
        battle.loadBattle()
        battle.revealCell(changed ? 3413 : 4291)
        return battle
    }

    var isRunning: Bool { session.isRunning }
    var answers: [Int] { page == .copy ? [4290, 4291, 4292] : [3416, 3424, 3420] }
    var answered: Bool { choice == (page == .copy ? 4292 : 3424) }
    var currentMoment: Moment? { checkpoints.first { $0.value == session.position }?.key }

    /// Compute feedback after recording the choice. The spoken hint and the
    /// visible hint must refer to the same answer, including on a retry.
    var predictionFeedback: String? {
        switch (page, choice) {
        case (.copy, 4290): "Imp moves forward. Try adding one to 4291."
        case (.copy, 4291): "4291 is the source. Add one to find the destination."
        case (.copy, 4292): "Imp copied itself to 4292. It will execute that copy next."
        case (.pointer, 3416): "3416 holds the pointer. The next target is four cells past 3420."
        case (.pointer, 3420): "3420 was the first hit. Move four cells farther."
        case (.pointer, 3424): "The second bomb landed at 3424. Will one reach Imp in time?"
        default: nil
        }
    }

    func predict(_ answer: Int) {
        guard (page == .copy || page == .pointer), !answered, answers.contains(answer) else { return }
        choice = answer
        guard answered else { return }
        // A cycle contains one turn per warrior. The second bomb is Dwarf's
        // fifth turn, after Imp has had four turns.
        let count = page == .copy ? 2 : 9
        while session.position < count && session.canStep { session.stepOnce() }
        guard session.lastRecord?.events.contains(where: {
            if case .coreWrite(let address, _, _, _) = $0 { return address == answer }
            return false
        }) == true else { unexpectedResult(); return }
        session.revealCell(answer)
    }

    func followPointer() {
        guard page == .copy, answered else { return }
        session.stepOnce()
        guard session.lastRecord?.events.contains(where: {
            if case .operandResolved(.b, _, _, 3416, 3420, _) = $0 { return true }
            return false
        }) == true else { unexpectedResult(); return }
        page = .pointer
        choice = nil
        session.selectedWarrior = 0
        session.revealCell(3420)
    }

    func runOriginal() async {
        guard page == .pointer, answered else { return }
        page = .loss
        let battle = session
        let result = await battle.finishRecording()
        guard battle === session else { return }
        guard result?.survivors == [0], let report = battle.postMortem,
              report.warrior == 1, report.fatalPC == 6908, report.cycle == 2617,
              report.plantedBy == 0, let plant = report.plantedStep,
              plant + 1 == report.fatalStep, plant > 0,
              battle.recorder.records[plant - 1].warrior == 1,
              battle.recorder.lastWrite(at: report.fatalPC, before: plant) == plant - 1
        else { unexpectedResult(); return }
        outcome = result
        checkpoints = [.before: plant, .plant: plant + 1, .kill: report.fatalStep + 1]
        show(.kill)
    }

    func edit() {
        guard page == .loss, outcome != nil else { return }
        show(.kill)
        page = .edit
        session.selectedWarrior = 0
        digit = "4"
    }

    func runVariation() async {
        guard page == .edit, digit == "5" else { return }
        let battle = Self.makeBattle(digit: digit)
        session = battle
        page = .compare
        outcome = nil
        checkpoints = [:]
        let result = await battle.finishRecording()
        guard battle === session else { return }
        let records = battle.recorder.records
        guard result?.reason == .cycleLimit, result?.cycle == 80_000, result?.survivors == [0, 1],
              let entry = battle.slots[0].loadAddress, entry == 3413,
              let step = records.firstIndex(where: { $0.cycle == 7121 && $0.warrior == 1 }),
              records.indices.contains(step + 2),
              battle.recorder.lastWrite(at: entry, before: step + 1) == step,
              records[step + 1].cycle == 7122, records[step + 2].cycle == 7122,
              records[step + 1].warrior == 0, records[step + 2].warrior == 1,
              records[step + 1].pc == entry, records[step + 2].pc == entry,
              records[step].instruction.opcode == .mov,
              records[step + 1].instruction == records[step].instruction,
              records[step + 2].instruction == records[step].instruction
        else { unexpectedResult(); return }
        outcome = result
        checkpoints = [.takeover: step + 1, .firstCopy: step + 2,
                       .bothCopy: step + 3, .limit: battle.tip]
        show(.bothCopy)
    }

    func show(_ moment: Moment) {
        guard !isRunning, let position = checkpoints[moment] else { return }
        switch moment {
        case .plant: session.jumpToPlant()
        case .kill: session.jumpToKill()
        default: session.seek(to: position)
        }
        pinEvidence()
    }

    func stepBack() {
        guard page == .loss, session.canStepBack, let first = checkpoints.values.min(),
              session.position > first else { return }
        session.stepBack()
        pinEvidence()
    }

    private func pinEvidence() {
        if page == .loss { session.revealCell(6908) }
        else if page == .compare {
            // The final score follows the surviving processes, which have
            // moved on from the entry point shown in the takeover replay.
            let next = session.engine?.queues[0].front
            session.revealCell(currentMoment == .limit ? (next ?? 3413) : 3413)
        }
    }

    func restart() {
        session.pause()
        session = Self.makeBattle()
        page = .copy
        choice = nil
        failure = nil
        outcome = nil
        checkpoints = [:]
        digit = "4"
    }

    private func unexpectedResult() {
        failure = "This battle differed from the lesson recording. Restart to try again."
    }
}

extension BattleSession {
    func lessonCellHistory(_ address: Int) -> String {
        switch provenance(of: address) {
        case .write(let id, let cycle, _):
            return "\(slots[id].displayName) last wrote this cell in cycle \(cycle)."
        case .poke(let cycle, _):
            return "You edited this cell in cycle \(cycle)."
        case nil:
            if let id = originalCodeOwner(of: address) {
                return "This is part of \(slots[id].displayName)’s original program."
            }
            return "Neither warrior has written here. Empty cells start with DAT, which kills a process that runs it."
        }
    }
}
