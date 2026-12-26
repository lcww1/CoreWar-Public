import CoreWarKit
import Observation

/// A tiny, isolated Nano match. Both warriors take one turn per cycle.
/// The classroom labels count pairs of instructions from 1 (engine cycle 0).
struct ImpTrial: Equatable {
    enum Launch: String, CaseIterable {
        case solo = "JMP $1", pair = "SPL $2", far = "SPL $3"
    }

    static let ticks = 7...13
    static let clock = 8
    static var config: BattleConfig {
        var config = BattleConfig.nano
        config.maxCycles = 20
        return config
    }
    let launch: Launch
    let deadline: Int

    init(_ launch: Launch, deadline: Int = 9) {
        precondition(Self.ticks.contains(deadline))
        self.launch = launch
        self.deadline = deadline
    }

    var programs: [String] {
        [";redcode-94\n;name Imp team\n;assert 1\n\(launch.rawValue)\nMOV.I $0, $1",
         ";redcode-94\n;name Clock\n;assert 1\nDJN.B $0, #\(deadline)\nDAT #0, #0"]
    }

    struct Process: Equatable {
        let name: String
        let cell: Int
        var label: String { "\(name) at \(cell)" }
    }
    struct Frame {
        let turn: Int
        let cells: [Opcode]
        let queue: [Process]
        let action: String
        let clock: String
        let writer: String?
        let destination: Int?
        let clockInstruction: Opcode?

        var order: String { queue.map(\.label).joined(separator: " → ") }
        var farthest: Int? { cells.lastIndex(of: .mov) }
    }
    struct Replay {
        let frames: [Frame]
        let outcome: RoundOutcome
        var saved: Bool { outcome.survivors == [0, 1] }
        var decision: Int { frames.count - 1 }
    }
    enum TraceError: Error { case invalidTurn }

    // Attach A and B to real queue events. A copied instruction never creates a label.
    func run() throws -> Replay {
        let config = Self.config
        let code = try programs.map { try Assembler.assembleOrThrow($0, config: config, warriorCount: 2) }
        let loaded = try Loader.place(code, config: config, addresses: [0, Self.clock])
        var engine = Engine(config: config, warriors: loaded)
        var queue = [Process(name: "A", cell: 0)]
        var frames = [Frame(turn: 0, cells: engine.core.prefix(10).map(\.opcode), queue: queue,
                            action: "A starts at cell 0. Cell 1 holds the first MOV.",
                            clock: "Clock at 8 · \(deadline) ticks left", writer: nil, destination: nil,
                            clockInstruction: nil)]
        for turn in 1...config.maxCycles {
            guard !queue.isEmpty, let imp = engine.step(), imp.warrior == 0,
                  let tick = engine.step(), tick.warrior == 1 else { throw TraceError.invalidTurn }
            let actor = queue.removeFirst()
            guard actor.cell == imp.pc else { throw TraceError.invalidTurn }
            var destination: Int?
            var duplicate = false
            for event in imp.events {
                switch event {
                case let .taskQueued(_, cell, reason):
                    queue.append(Process(name: reason == .split ? "B" : actor.name, cell: cell))
                case let .coreWrite(address, before, _, .moveDest):
                    destination = address
                    duplicate = before.opcode == .mov
                default: break
                }
            }
            guard queue.map(\.cell) == engine.queues[0].toArray() else { throw TraceError.invalidTurn }
            let action: String
            switch imp.instruction.opcode {
            case .jmp: action = "A jumps to 1. There is still one process."
            case .spl: action = "A queues its next cell first. B joins behind A."
            case .dat: action = "\(actor.name) runs DAT at \(imp.pc) and stops. A runs next."
            case .mov:
                guard let destination else { throw TraceError.invalidTurn }
                action = "\(actor.name) copies MOV from \(imp.pc) to \(destination)." +
                    (duplicate ? " That cell already held MOV." : "")
            default: throw TraceError.invalidTurn
            }
            let clock: String
            switch tick.instruction.opcode {
            case .djn:
                let remaining = engine.core[Self.clock].bValue
                clock = remaining > 0 ? "Clock at 8 · \(remaining) ticks left" : "Clock moves to 9 · time is up"
            case .mov: clock = "Clock runs MOV at 8 and copies to 9."
            case .dat: clock = "Clock runs DAT at 9 and stops."
            default: throw TraceError.invalidTurn
            }
            frames.append(Frame(turn: turn, cells: engine.core.prefix(10).map(\.opcode), queue: queue,
                                action: action, clock: clock, writer: actor.name, destination: destination,
                                clockInstruction: tick.instruction.opcode))
            // Keep the trace through the decisive instruction. Run to the actual score.
            if tick.instruction.opcode != .djn { break }
        }
        while engine.outcome == nil { _ = engine.step() }
        guard let outcome = engine.outcome else { throw TraceError.invalidTurn }
        return Replay(frames: frames, outcome: outcome)
    }
}

@MainActor @Observable
final class ImpLesson {
    enum Stage: Int, CaseIterable {
        case trail, split, share, speed, distance, lab

        var title: String {
            switch self {
            case .trail: "Count the runners"
            case .split: "Who goes first?"
            case .share: "Two places in the queue"
            case .speed: "Twice as fast?"
            case .distance: "Move B one cell"
            case .lab: "Can you save Clock?"
            }
        }
        var text: String {
            switch self {
            case .trail: "A process is a runner with a next cell to execute. A starts at 0. JMP sends it to 1. Each MOV copies itself one cell ahead and A follows. After four turns, cells 1 to 4 all hold MOV."
            case .split: "Replace JMP with SPL. It gives A a child called B at cell 2. The queue is a waiting line. A joins at cell 1, then B joins at cell 2. Each warrior still gets one instruction per cycle."
            case .share: "B is waiting for cell 2, which holds DAT. Running DAT stops a process. A goes first, running MOV at 1 on turn 2. Both processes read the same memory. Will cell 2 still hold DAT when B gets there?"
            case .speed: "After turn 3, B has written MOV to 3. A is still at 2. Take turns from the front of the queue. A solo Imp would reach cell 6 on turn 6."
            case .distance: "Change SPL $2 to SPL $3. A still writes to 2 on turn 2. B now runs DAT at 3 on turn 3 and stops. A gets every remaining turn. How far does the team get?"
            case .lab: "Write MOV to cell 8 by the last tick and Clock runs it. Otherwise Clock moves to 9 and runs DAT next turn."
            }
        }
        var prompt: String {
            switch self {
            case .trail: "How many Imp processes are alive?"
            case .split: "Who takes Imp’s turn 2?"
            case .share: "What does B run on turn 3?"
            case .speed, .distance: "Furthest MOV cell after turn 6?"
            case .lab: "What will Clock do?"
            }
        }
        var options: [String] {
            switch self {
            case .trail: ["0", "1", "4"]
            case .split: ["A", "B", "Both"]
            case .share: ["DAT", "SPL", "MOV"]
            case .speed, .distance: ["4", "5", "6"]
            case .lab: ["Copy", "Stop"]
            }
        }
        var opening: Int {
            switch self {
            case .trail: 4
            case .split, .lab: 0
            case .share: 1
            case .speed: 3
            case .distance: 2
            }
        }
    }

    private(set) var stage = Stage.trail
    private(set) var trial = ImpTrial(.solo)
    private(set) var replay: ImpTrial.Replay?
    private(set) var turn = 4
    private(set) var choice: Int?
    private(set) var previous: String?

    init() { replay = try? trial.run() }

    var end: Int {
        switch stage {
        case .trail: 4
        case .split: 1
        case .share: 3
        case .speed, .distance: 6
        case .lab: choice == nil ? 0 : replay?.decision ?? 0
        }
    }
    var frame: ImpTrial.Frame? {
        guard let replay, replay.frames.indices.contains(turn) else { return nil }
        return replay.frames[turn]
    }
    var correct: Int {
        switch stage {
        case .trail, .distance: 1
        case .split, .speed: 0
        case .share: 2
        case .lab: replay?.saved == true ? 0 : 1
        }
    }
    var answered: Bool { choice == correct }
    var feedback: String? {
        guard choice != nil, let replay else { return nil }
        switch stage {
        case .trail: return answered ? "Four copies, one process. Only A has a place in the queue."
            : "Read the queue. Each entry is one process. A MOV in memory is just an instruction."
        case .split: return answered ? "A takes turn 2. B waits for turn 3. After its turn a surviving process goes to the back."
            : "SPL puts the parent in line before the child. Only the front entry runs."
        case .share: return answered ? "On turn 2 the queue reads B at 2, A at 2. B finds A’s fresh MOV on turn 3. Step back once to see both at cell 2."
            : "Use Next to reach turn 2. Read cell 2 again after A writes to it."
        case .speed: return answered ? "B writes to 3 and 4. A repeats both writes. This is concurrency. Both processes make progress, but only one runs each turn."
            : "Track the destination on each turn. If a cell already holds MOV, copying there adds no distance."
        case .distance: return answered ? "A reaches 5. The solo launch reaches 6, the pair reaches 4. Losing B frees turns for A."
            : "After B stops, A starts turn 4 at cell 2. Give it one move on each of turns 4, 5 and 6."
        case .lab:
            let result = replay.saved
                ? "Clock copies on turn \(replay.decision). Both survive 20 turns and tie."
                : "Clock stops in cell 9 on turn \(replay.decision). Imp wins."
            return (answered ? "Correct. " : "Look again. ") + result
        }
    }

    func predict(_ index: Int) {
        guard stage.options.indices.contains(index), replay != nil else { return }
        choice = index
        if answered || stage == .lab { turn = end }
    }
    func seek(_ value: Int) { turn = max(0, min(end, value)) }
    func configure(_ new: ImpTrial) {
        guard stage == .lab, new != trial else { return }
        if choice != nil, let replay {
            previous = "\(trial.launch.rawValue) · \(trial.deadline) ticks · \(replay.saved ? "copied" : "stopped")"
        }
        load(new)
    }
    private func load(_ new: ImpTrial) {
        trial = new
        replay = try? new.run()
        turn = stage.opening
        choice = nil
    }
    func restart() { go(.trail) }
    func advance() {
        if answered, let next = Stage(rawValue: stage.rawValue + 1) { go(next) }
    }
    func back() {
        if let previous = Stage(rawValue: stage.rawValue - 1) { go(previous) }
    }
    private func go(_ step: Stage) {
        stage = step
        previous = nil
        load(ImpTrial(stage == .trail ? .solo : stage == .distance ? .far : .pair))
    }
}
