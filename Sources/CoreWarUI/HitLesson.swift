import CoreWarKit
import Observation

/// Keep the 80-cell ring from experiment 6. Replace only the stationary
/// opponent with a timer, a single copy of DAT and a jump in place.
struct HitTrial: Equatable {
    static let targets = [58, 5, 32]
    static let shots = 5...11
    var target = 58
    var shot = 7
    var config: BattleConfig { RingTrial().config }

    enum TraceError: Error { case invalidSetup, missingEvent }
    enum Result: String, CaseIterable {
        case early = "Early", hit = "Hit", late = "Late"
    }

    func programs() throws -> [String] {
        guard Self.targets.contains(target), Self.shots.contains(shot),
              let ring = Library.entry("impring") else { throw TraceError.invalidSetup }
        let timer = """
        ;redcode-94
        ;name One Shot
        ;assert 1
        wait DJN.B $wait, #\(shot - 1)
             MOV.I $bomb, $\(target - (RingTrial.marker + 1))
             JMP   $0
        bomb DAT   $0, $0
             END
        """
        return [ring.source, timer]
    }

    struct Frame: Encodable {
        let turn, pc: Int
        let ring, timer: String
        let write: Int?
        let fired: Bool
        let states: [String]
        let queue: [Int]
        let cells: [String]

        var order: String {
            queue.isEmpty ? "Empty · ring stopped" : queue.map(String.init).joined(separator: " → ")
        }
        func reading(target: Int) -> String {
            let items = zip(queue, cells).map { "\($0), \($1)" }.joined(separator: ", then ")
            return "Turn \(turn). \(ring) \(timer) Cell \(target) ends as \(states[2]). " +
                (items.isEmpty ? "Queue empty." : "Queue. \(items).")
        }
    }
    struct Replay {
        let frames: [Frame]
        let outcome: RoundOutcome
        let result: Result
        let reveal: Int
        let explanation: String
    }

    func run() throws -> Replay {
        let code = try programs().map { try Assembler.assembleOrThrow($0, config: config, warriorCount: 2) }
        let loaded = try Loader.place(code, config: config, addresses: [0, RingTrial.marker])
        var engine = Engine(config: config, warriors: loaded)
        var frames = [Frame]()
        while engine.outcome == nil {
            let before = engine.core[target].opcode.mnemonic
            guard let first = engine.step(), first.warrior == 0 else { throw TraceError.missingEvent }
            let middle = engine.core[target].opcode.mnemonic
            var write: Int?
            var child: Int?
            for event in first.events {
                switch event {
                case let .coreWrite(address, _, _, _): write = address
                case let .taskQueued(_, address, .split): child = address
                default: break
                }
            }
            let ring: String
            if let write {
                ring = "MOV at \(first.pc) copies MOV to \(write)."
            } else if let child {
                ring = "SPL at \(first.pc) starts a child at \(child)."
            } else if first.instruction.opcode == .dat {
                ring = "DAT at \(first.pc) stops one Imp."
            } else { throw TraceError.missingEvent }
            var fired = false
            let timer: String
            if engine.outcome == nil {
                guard let second = engine.step(), second.warrior == 1 else { throw TraceError.missingEvent }
                switch second.instruction.opcode {
                case .djn:
                    let left = engine.core[second.pc].bValue
                    timer = left == 0 ? "Countdown at zero. Fires next turn." : "Countdown drops to \(left)."
                case .mov:
                    fired = second.events.contains {
                        if case let .coreWrite(address, _, value, _) = $0 {
                            return address == target && value.opcode == .dat
                        }
                        return false
                    }
                    guard fired else { throw TraceError.missingEvent }
                    timer = "Writes DAT at \(target)."
                case .jmp: timer = "Jumps in place at \(second.pc)."
                default: throw TraceError.missingEvent
                }
            } else { timer = "No move. The round has ended." }
            let queue = engine.queues[0].toArray()
            frames.append(Frame(turn: first.cycle + 1, pc: first.pc, ring: ring, timer: timer,
                                write: write, fired: fired, states: [before, middle, engine.core[target].opcode.mnemonic],
                                queue: queue, cells: queue.map { engine.core[$0].opcode.mnemonic }))
        }
        guard let outcome = engine.outcome, let strike = frames.first(where: \.fired),
              let copy = frames.first(where: { $0.write == target }),
              let read = frames.first(where: { $0.pc == target }) else { throw TraceError.missingEvent }
        let result: Result
        let explanation: String
        if strike.turn < copy.turn {
            result = .early
            explanation = "MOV replaces DAT at \(target) on turn \(copy.turn). Imp runs MOV on turn \(read.turn)."
        } else if strike.turn < read.turn {
            result = .hit
            explanation = "DAT replaces MOV at \(target) on turn \(strike.turn). The last Imp stops on turn \(frames.count)."
        } else {
            result = .late
            explanation = "Imp runs MOV at \(target) on turn \(read.turn) before One Shot writes DAT."
        }
        return Replay(frames: frames, outcome: outcome, result: result, reveal: max(strike.turn, read.turn),
                      explanation: explanation)
    }
}

@MainActor @Observable final class HitLesson: CourseLesson {
    enum Stage: Int, CaseIterable {
        case early, replace, stop, collapse, late, lab

        var title: String {
            switch self {
            case .early: "Fire one turn early"
            case .replace: "Two writes, one cell"
            case .stop: "Read the queue"
            case .collapse: "Follow the missing copies"
            case .late: "Fire one turn later"
            case .lab: "Find the right moment"
            }
        }
        var text: String {
            switch self {
            case .early: "Three Imps take turns copying MOV 27 cells ahead. One Shot acts second and writes DAT just once. An Imp that runs DAT stops. One Shot fires at 58 on turn 6. On turn 7 the Imp at 31 copies MOV to 58."
            case .replace: "Keep the target at 58. Delay the shot to turn 7. The Imp at 31 copies MOV to 58 first. One Shot then writes DAT to that same cell. The next Imp is waiting at 58."
            case .stop: "The turn 7 shot has landed. All three processes are still waiting. Only the first runs on turn 8. It reads cell 58 and finds DAT instead of the MOV it needed."
            case .collapse: "The stopped Imp never copied MOV to 5. A spare MOV from the launcher is still there, so 5 can copy to 32 and 32 to 59. But nobody runs at 59 to supply 6. Without a MOV at 6, who will supply 33?"
            case .late: "Replay with the shot on turn 8. Imp reads cell 58 first and copies MOV to 5. Only then does One Shot write DAT at 58. Compare the queue with the turn 7 shot."
            case .lab: "The ring reads 58, 5 and 32 on turns 8, 9 and 10 respectively. Early means the ring repairs the cell. Hit means an Imp runs DAT. Late means Imp has already read the cell. Find a hit for each target."
            }
        }
        var prompt: String {
            switch self {
            case .early: "What is at 58 after turn 7?"
            case .replace: "What is at 58 after both writes?"
            case .stop, .late: "How many Imps remain after turn 8?"
            case .collapse: "How many Imps survive turn 12?"
            case .lab: "What happens to this shot?"
            }
        }
        var options: [String] {
            switch self {
            case .early, .replace: ["DAT", "MOV", "JMP"]
            case .stop, .late: ["1", "2", "3"]
            case .collapse: ["0", "1", "2"]
            case .lab: HitTrial.Result.allCases.map(\.rawValue)
            }
        }
        var opening: Int { [6, 6, 7, 8, 7, 4][rawValue] }
        var shot: Int { [6, 7, 7, 7, 8, 7][rawValue] }
    }

    private(set) var stage = Stage.early
    private(set) var trial = HitTrial(shot: Stage.early.shot)
    private(set) var replay: HitTrial.Replay?
    private(set) var turn = Stage.early.opening
    private(set) var choice: Int?
    private(set) var previous: String?

    init() { replay = try? trial.run() }
    var correct: Int {
        switch stage {
        case .early, .stop: 1
        case .replace, .collapse: 0
        case .late: 2
        case .lab: HitTrial.Result.allCases.firstIndex { $0 == replay?.result } ?? -1
        }
    }
    var answered: Bool { choice == correct }
    var end: Int {
        guard answered || (stage == .lab && choice != nil) else { return stage.opening }
        switch stage {
        case .early, .replace: return 7
        case .stop: return 8
        case .collapse, .late, .lab: return replay?.frames.count ?? stage.opening
        }
    }
    var frame: HitTrial.Frame? {
        guard let replay, replay.frames.indices.contains(turn - 1) else { return nil }
        return replay.frames[turn - 1]
    }
    var feedback: String? {
        guard choice != nil, let replay else { return nil }
        switch stage {
        case .early: return answered ? "31 + 27 = 58. The copy arrives after the shot. The first Imp will find MOV."
            : "One Shot fires only once. Who writes to 58 on turn 7?"
        case .replace: return answered ? "DAT wins the last write. The queue still has three entries. The damage comes when an Imp reads 58."
            : "Read the two moves in order. Which instruction was written last?"
        case .stop: return answered ? "Two remain. Their next addresses are 5 and 32. A single DAT stops only the process that runs it."
            : "Cross out just the first entry in the queue."
        case .collapse: return answered ? "All three stop. Use Previous twice to see 6 and 33 waiting on DAT. One Shot never fired again."
            : "Trace the missing copies. What will the Imps at 6 and 33 run?"
        case .late: return answered ? "All three survive. Cell 58 holds DAT in both trials, but this time Imp has already moved. Choose Last to check."
            : "Does the write at 58 happen before or after the Imp there runs?"
        case .lab: return (answered ? "Correct. " : "Look again. ") + replay.explanation
        }
    }
    func predict(_ index: Int) {
        guard stage.options.indices.contains(index), let replay else { return }
        choice = index
        seek(stage == .lab ? replay.reveal : (stage == .late && answered ? 8 : end))
    }
    func seek(_ value: Int) { turn = max(1, min(end, value)) }
    func configure(_ new: HitTrial) {
        guard stage == .lab, new != trial else { return }
        if choice != nil, let replay {
            previous = "Cell \(trial.target) · Shot \(trial.shot) · \(replay.result.rawValue)"
        }
        load(new)
    }
    private func load(_ new: HitTrial) {
        trial = new
        replay = try? new.run()
        choice = nil
        turn = stage.opening
    }
    func restart() { go(.early) }
    func advance() {
        if answered, let next = Stage(rawValue: stage.rawValue + 1) { go(next) }
    }
    func back() {
        if let previous = Stage(rawValue: stage.rawValue - 1) { go(previous) }
    }
    private func go(_ step: Stage) {
        stage = step
        previous = nil
        load(HitTrial(shot: stage.shot))
    }
}
