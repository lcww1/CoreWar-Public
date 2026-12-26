import CoreWarKit
import Observation

/// Repeat the duel from experiment 7. Only the starter and the contents of
/// private memory carry information about the round number into the fight.
struct BitTrial: Equatable {
    enum Rule: String, CaseIterable { case fixed = "Fixed", flip = "Flip" }
    enum TraceError: Error { case invalidSetup, missingEvent }
    static let targets = HitTrial.targets
    static let bases = 6...10
    static let rounds = 4
    static let config = BattleConfig(coreSize: 80, maxCycles: 13, maxProcesses: 80,
                                     maxLength: 8, minSeparation: 40, pspaceEnabled: true)
    var target = 58
    var base = 7
    var rule = Rule.flip

    func programs() throws -> [String] {
        guard Self.targets.contains(target), Self.bases.contains(base),
              let ring = Library.entry("impring") else { throw TraceError.invalidSetup }
        // delay.A receives the bit. Keep delay.B pointing at the countdown.
        let shooter = """
        ;redcode-94
        ;name One Bit
        ;assert 1
               LDP.A  #1, $delay
        delay  ADD.AB #0, $wait
               SUB.A  $delay, $save
        save   STP.AB #\(rule == .flip ? 1 : 0), #1
        wait   DJN.B  $wait, #\(base - 5)
               MOV.I  $bomb, $\(target - 45)
               JMP    $0
        bomb   DAT    $0, $0
               END
        """
        return [ring.source, shooter]
    }

    struct Round: Encodable {
        let number: Int
        let first: String
        let bit, shot, saved: Int
        let events: [String]
        let win, early: Bool
        let last: Int

        var result: String { win ? "Win" : "Tie" }
        var summary: String {
            "Round \(number). \(first) first. Bit in \(bit). Shot on turn \(shot). Bit out \(saved). \(result)."
        }
        var ending: String { win ? "Last Imp stops on turn \(last)." : "Both warriors survive turn \(last)." }
    }

    // Derive the display from actual execution, including the order of writes
    // within each cycle. Each prediction starts an independent match.
    func run(trace: ((StepRecord) -> Void)? = nil) throws -> [Round] {
        let code = try programs().map {
            try Assembler.assembleOrThrow($0, config: Self.config, warriorCount: 2, rounds: Self.rounds)
        }
        var match = MatchRunner(warriors: code, config: Self.config, seed: 42)
        return try (1...Self.rounds).map { number in
            var steps = [StepRecord]()
            let round = try match.nextRound(addresses: [0, 40]) { steps.append($0) }
            var events = [String]()
            var shot: Int?
            var saved: Int?
            var loaded = false, early = false
            for step in steps {
                trace?(step)
                let turn = step.cycle + 1
                if step.warrior == 0 && step.pc == target {
                    events.append("Turn \(turn) · Ring reads \(step.instruction.opcode.mnemonic)")
                }
                for event in step.events {
                    switch event {
                    case .pspaceRead(1, 1): loaded = true
                    case .pspaceWrite(1, 1, _, let value): saved = value
                    case .coreWrite(let cell, _, let value, _) where cell == target:
                        if step.warrior == 1 {
                            shot = turn
                            early = events.isEmpty
                        }
                        let who = step.warrior == 0 ? "Ring" : "One Bit"
                        events.append("Turn \(turn) · \(who) writes \(value.opcode.mnemonic)")
                    default: break
                    }
                }
            }
            guard loaded, let shot, let saved, events.count == 3, let last = steps.last else {
                throw TraceError.missingEvent
            }
            return Round(number: number, first: round.startingSlot == 0 ? "Ring" : "One Bit",
                         bit: round.pspacesBefore[1][1], shot: shot, saved: saved, events: events,
                         win: round.outcome.survivors == [1], early: early, last: last.cycle + 1)
        }
    }
}

@MainActor @Observable final class BitLesson: CourseLesson {
    enum Stage: Int, CaseIterable {
        case swap, fixed, save, flip, offset, lab

        var title: String {
            switch self {
            case .swap: "Who goes first?"
            case .fixed: "Repeat the same shot"
            case .save: "Keep one bit"
            case .flip: "Pass the bit on"
            case .offset: "Start one turn later"
            case .lab: "Win at all three targets"
            }
        }
        var text: String {
            switch self {
            case .swap: "Imp Ring writes MOV to cell 58 on turn 7 and reads it on turn 8. One Bit wins by slipping DAT between them. It fires on turn 7 again in round 2, but now One Bit goes first."
            case .fixed: "The core resets each round. Ring goes first in rounds 1 and 3. One Bit goes first in rounds 2 and 4. Fixed fires on turn 7 every time. A miss gives a tie."
            case .save: "One bit holds 0 or 1. It starts at 0 in private memory called P-space. One Bit adds that bit to its base turn of 7. Flip saves 1 minus the bit. The saved bit survives when the core resets."
            case .flip: "The bit goes from the Out column to In on the next row. Round 2 began with 1. Subtract it from 1 to get the bit that One Bit will use next."
            case .offset: "Keep Flip and move the base from 7 to 8. Now the shots alternate between turns 8 and 9. Ring still writes on turn 7 and reads on turn 8. Check who acts first."
            case .lab: "Ring writes to 58, 5 and 32 on turns 7, 8 and 9. It reads one turn later. Fixed uses the base turn. Flip adds one on even rounds."
            }
        }
        var prompt: String {
            switch self {
            case .swap: "What will Ring read in round 2?"
            case .save: "When will One Bit fire in round 2?"
            case .flip: "Which bit enters round 3?"
            case .fixed, .offset, .lab: "How many rounds will One Bit win?"
            }
        }
        var options: [String] {
            switch self {
            case .swap: ["DAT", "MOV", "JMP"]
            case .save: ["6", "7", "8"]
            case .flip: ["0", "1", "2"]
            case .fixed, .offset, .lab: ["0", "2", "4"]
            }
        }
        var opening: Int { [1, 2, 1, 2, 0, 0][rawValue] }
        var trial: BitTrial {
            switch self {
            case .swap, .fixed: BitTrial(rule: .fixed)
            case .offset: BitTrial(base: 8)
            case .save, .flip, .lab: BitTrial()
            }
        }
    }

    private(set) var stage = Stage.swap
    private(set) var trial = Stage.swap.trial
    private(set) var rounds: [BitTrial.Round]?
    private(set) var number = Stage.swap.opening
    private(set) var choice: Int?
    private(set) var previous: String?

    init() { rounds = try? trial.run() }
    var wins: Int { rounds?.filter(\.win).count ?? 0 }
    var correct: Int {
        switch stage {
        case .swap: 1
        case .save: 2
        case .flip: 0
        case .fixed, .offset, .lab: stage.options.firstIndex(of: String(wins)) ?? -1
        }
    }
    var answered: Bool { choice == correct }
    var end: Int {
        guard answered || (stage == .lab && choice != nil) else { return stage.opening }
        return stage == .swap || stage == .save ? 2 : BitTrial.rounds
    }
    var current: BitTrial.Round? { rounds?.prefix(number).last }
    var feedback: String? {
        guard choice != nil else { return nil }
        switch stage {
        case .swap: return answered ? "Ring writes MOV over DAT later on turn 7. The shot was too early."
            : "On turn 7, One Bit writes first. What does Ring write second?"
        case .fixed: return answered ? "Two wins. Going first spoils the turn 7 shot in rounds 2 and 4."
            : "Rounds 3 and 4 repeat rounds 1 and 2."
        case .save: return answered ? "7 + 1 = 8. One Bit fires first on turn 8, just before Ring reads."
            : "Read Out in round 1 and add that number to 7."
        case .flip: return answered ? "1 − 1 = 0. The shots repeat 7, 8, 7, 8. All four win."
            : "Flip saves the opposite bit. Look at Out in round 2."
        case .offset: return answered ? "No wins. Every shot arrives after the read. The bit tracks turn order, but cannot fix a late start."
            : "Compare the shot with the read in each round. Ring goes first in round 1."
        case .lab:
            let prefix = (answered ? "Correct. " : "Look again. ") + "\(wins) wins. "
            if let miss = rounds?.first(where: { !$0.win }) {
                return prefix + "In round \(miss.number) the shot came " + (miss.early ? "before the copy." : "after the read.")
            }
            return prefix + "Every shot lands between the copy and the read."
        }
    }
    func predict(_ index: Int) {
        guard stage.options.indices.contains(index), rounds != nil else { return }
        choice = index
        seek(end)
    }
    func seek(_ value: Int) { number = min(end, max(1, value)) }
    func configure(_ new: BitTrial) {
        guard stage == .lab, new != trial else { return }
        if choice != nil { previous = "\(trial.rule.rawValue) · Cell \(trial.target) · Base \(trial.base) · \(wins) wins" }
        load(new)
    }
    private func load(_ new: BitTrial) {
        trial = new
        rounds = try? new.run()
        choice = nil
        number = stage.opening
    }
    func restart() { go(.swap) }
    func advance() {
        if answered, let next = Stage(rawValue: stage.rawValue + 1) { go(next) }
    }
    func back() {
        if let previous = Stage(rawValue: stage.rawValue - 1) { go(previous) }
    }
    private func go(_ step: Stage) {
        stage = step
        previous = nil
        load(step.trial)
    }
}
