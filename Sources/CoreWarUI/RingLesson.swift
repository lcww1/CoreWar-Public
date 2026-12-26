import CoreWarKit
import Observation

/// The launcher needs six cells, one more than the Nano length limit.
/// A stationary second warrior keeps time without interfering with the ring.
struct RingTrial: Equatable {
    static let sizes = 77...83
    static let spacings = [26, 27, 28]
    static let marker = 40
    var size = 80
    var spacing = 27
    var config: BattleConfig {
        BattleConfig(coreSize: size, maxCycles: 13, maxProcesses: 80, maxLength: 6, minSeparation: 6)
    }

    enum TraceError: Error { case invalidSetup, missingEvent }
    enum Result: String, CaseIterable {
        case short = "Short", exact = "Exact", long = "Long"
    }

    func programs() throws -> [String] {
        guard Self.sizes.contains(size), Self.spacings.contains(spacing),
              var ring = Library.entry("impring")?.source else { throw TraceError.invalidSetup }
        if spacing * 3 != size + 1 {
            // Test deliberately imperfect spacing, keeping the six instructions intact.
            guard let setup = ring.range(of: ";assert (CORESIZE+1) % 3 == 0\nS       EQU     (CORESIZE+1)/3")
            else { throw TraceError.invalidSetup }
            ring.replaceSubrange(setup, with: ";assert CORESIZE == \(size)\nS       EQU     \(spacing)")
        }
        return [ring, ";redcode-94\n;name Marker\n;assert 1\nJMP $0\n"]
    }

    struct Frame: Encodable {
        let turn, pc: Int
        let opcode: String
        let write: Int?
        let queue: [Int]
        let cells: [String]
        let moves: [Int]
        let effect: String

        var reading: String {
            let items = zip(queue, cells).map { "\($0), \($1)" }.joined(separator: ", then ")
            return "Turn \(turn). \(effect) " + (items.isEmpty ? "Queue empty." : "Queue. \(items).")
        }
    }

    struct Replay {
        let frames: [Frame]
        let outcome: RoundOutcome
        let result: Result
        let explanation: String
    }

    func run() throws -> Replay {
        let code = try programs().map { try Assembler.assembleOrThrow($0, config: config, warriorCount: 2) }
        let loaded = try Loader.place(code, config: config, addresses: [0, Self.marker])
        var engine = Engine(config: config, warriors: loaded)
        var frames = [Frame]()
        while engine.outcome == nil {
            guard let step = engine.step(), step.warrior == 0 else { throw TraceError.missingEvent }
            var write: Int?
            var child: Int?
            for event in step.events {
                switch event {
                case let .coreWrite(address, _, _, _): write = address
                case let .taskQueued(_, address, .split): child = address
                default: break
                }
            }
            let effect: String
            if let write, step.cycle < 2 {
                effect = "Cell \(step.pc) copies MOV from 5 to \(write)."
            } else if let child {
                effect = "SPL at \(step.pc) starts a child at \(child)."
            } else if let write {
                let sum = step.pc + spacing
                let wrap = sum >= size ? " − \(size)" : ""
                effect = "MOV writes to \(write). \(step.pc) + \(spacing)\(wrap) = \(write)."
            } else if step.instruction.opcode == .dat {
                effect = "DAT at \(step.pc) stops this process."
            } else { throw TraceError.missingEvent }
            let queue = engine.queues[0].toArray()
            frames.append(Frame(turn: step.cycle + 1, pc: step.pc, opcode: step.instruction.opcode.mnemonic,
                                write: write, queue: queue, cells: queue.map { engine.core[$0].opcode.mnemonic },
                                moves: engine.core.indices.filter { engine.core[$0].opcode == .mov }, effect: effect))
            if engine.outcome == nil {
                guard engine.step()?.warrior == 1 else { throw TraceError.missingEvent }
            }
        }
        guard let outcome = engine.outcome, frames.count >= 8,
              let landing = frames[6].write, let needed = frames[6].queue.first else {
            throw TraceError.missingEvent
        }
        let result: Result = landing == needed ? .exact : landing < needed ? .short : .long
        let total = "3 × \(spacing) = \(3 * spacing). Aim for \(size) + 1."
        let fate = result == .exact ? "All three keep going." : "Try Last to see the collapse."
        return Replay(frames: frames, outcome: outcome, result: result,
                      explanation: "Turn 7 writes to \(landing). The first Imp needs \(needed). \(total) \(fate)")
    }
}

@MainActor @Observable final class RingLesson: CourseLesson {
    enum Stage: Int, CaseIterable {
        case wrap, move, rescue, lap, extra, lab

        var title: String {
            switch self {
            case .wrap: "Copy across zero"
            case .move: "Write far, move one"
            case .rescue: "Save the first Imp"
            case .lap: "A lap and one more cell"
            case .extra: "Add one cell to the core"
            case .lab: "Find three working rings"
            }
        }
        var text: String {
            switch self {
            case .wrap: "Three Imps take turns. The queue shows where each will run. A MOV copies itself 27 cells ahead. The first Imp is at 57. Cells run from 0 to 79, so subtract 80 when you cross zero."
            case .move: "On turn 5 the copy at 4 replaces a jump just in time. On turn 6 the second Imp runs MOV there and writes to 31. Each process advances only one cell before going to the back of the queue."
            case .rescue: "After turn 6 the first Imp waits at 58. That cell still holds DAT, which stops a process. On turn 7 the third Imp acts first. It copies its MOV from 31, with the same spacing of 27."
            case .lap: "Follow the copies. They go from 57 to 4 to 31 to 58. Three lots of 27 make 81, one more than a lap. After turn 7 the first Imp waits at 58. Give each Imp one more turn."
            case .extra: "Keep spacing 27 but use 81 cells. The first Imp now starts at 58 and needs a copy at 59. On turn 7 the third Imp writes from 31. Where does the copy land?"
            case .lab: "Compare the turn 7 copy with the cell the first Imp needs. Short lands before it, Exact hits it and Long goes past. Find a core size for each spacing that keeps all three running."
            }
        }
        var prompt: String {
            switch self {
            case .wrap: "Where does 57 write?"
            case .move: "Where will the second Imp wait?"
            case .rescue: "What runs at 58 on turn 8?"
            case .lap: "Which cell runs on turn 11?"
            case .extra: "What runs at 59 on turn 8?"
            case .lab: "How does the turn 7 copy land?"
            }
        }
        var options: [String] {
            switch self {
            case .wrap: ["3", "4", "5"]
            case .move: ["5", "31", "32"]
            case .rescue, .extra: ["DAT", "JMP", "MOV"]
            case .lap: ["58", "59", "60"]
            case .lab: RingTrial.Result.allCases.map(\.rawValue)
            }
        }
        var opening: Int {
            switch self {
            case .wrap: 4
            case .move: 5
            case .rescue, .extra, .lab: 6
            case .lap: 7
            }
        }
    }

    private(set) var stage = Stage.wrap
    private(set) var trial = RingTrial()
    private(set) var replay: RingTrial.Replay?
    private(set) var turn = Stage.wrap.opening
    private(set) var choice: Int?
    private(set) var previous: String?

    init() { replay = try? trial.run() }

    var correct: Int {
        switch stage {
        case .wrap, .lap: 1
        case .move, .extra: 0
        case .rescue: 2
        case .lab: RingTrial.Result.allCases.firstIndex { $0 == replay?.result } ?? -1
        }
    }
    var answered: Bool { choice == correct }
    var end: Int {
        guard answered || (stage == .lab && choice != nil) else { return stage.opening }
        switch stage {
        case .wrap: return 5
        case .move: return 6
        case .rescue: return 8
        case .lap: return 10
        case .extra, .lab: return replay?.frames.count ?? stage.opening
        }
    }
    var frame: RingTrial.Frame? {
        guard let replay, replay.frames.indices.contains(turn - 1) else { return nil }
        return replay.frames[turn - 1]
    }
    var feedback: String? {
        guard choice != nil, let replay else { return nil }
        switch stage {
        case .wrap: return answered ? "57 + 27 = 84. Subtract 80 to get 4. The first Imp waits at 58."
            : "Start at 57. Add 27, then subtract the number of cells in the core."
        case .move: return answered ? "The second Imp waits at 5. The third is ready at 31. Check the queue for the first Imp."
            : "The copy travels 27 cells. The process at 4 advances by just one."
        case .rescue: return answered ? "31 + 27 = 58. The third Imp replaces DAT with MOV just in time. Choose Next to watch it run."
            : "Read the queue in order. The Imp at 31 writes before the one at 58 reads."
        case .lap: return answered ? "All three move forward one cell. The first Imp is at 59 and the others are at 6 and 33."
            : "Three turns give each process one move. Count one cell on from 58."
        case .extra: return answered ? "The copy lands at 58 again. Cell 59 stays DAT. Choose Last to see how many Imps survive."
            : "Add 27 to 31. Does the copy reach 59?"
        case .lab: return (answered ? "Correct. " : "Look again. ") + replay.explanation
        }
    }
    func predict(_ index: Int) {
        guard stage.options.indices.contains(index), replay != nil else { return }
        choice = index
        switch stage {
        case .lab: seek(7)
        case .rescue where answered: seek(7)
        case .extra where answered: seek(8)
        default: seek(end)
        }
    }
    func seek(_ value: Int) { turn = max(1, min(end, value)) }
    func configure(_ new: RingTrial) {
        guard stage == .lab, new != trial else { return }
        if choice != nil, let replay {
            previous = "\(trial.size) cells · Spacing \(trial.spacing) · \(replay.result.rawValue)"
        }
        load(new)
    }
    private func load(_ new: RingTrial) {
        trial = new
        replay = try? new.run()
        choice = nil
        turn = stage.opening
    }
    func restart() { go(.wrap) }
    func advance() {
        if answered, let next = Stage(rawValue: stage.rawValue + 1) { go(next) }
    }
    func back() {
        if let previous = Stage(rawValue: stage.rawValue - 1) { go(previous) }
    }
    private func go(_ step: Stage) {
        stage = step
        previous = nil
        load(RingTrial(size: stage == .extra ? 81 : 80))
    }
}
