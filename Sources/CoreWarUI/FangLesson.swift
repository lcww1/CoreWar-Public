import CoreWarKit
import Observation

/// One turn is Fang's instruction followed by Imp's instruction. The question
/// is about the second throw, not who wins a full-length match.
struct FangTrial: Equatable {
    static let strides = [11, 12, 13]
    static let starts = 20...26
    static var config: BattleConfig {
        var config = BattleConfig.tiny
        config.maxCycles = 14
        return config
    }
    var stride = 11
    var start = 21

    enum TraceError: Error { case invalidSetup, missingEvent }
    enum Result: String, CaseIterable {
        case erase = "Erase", trap = "Trap", past = "Past"
    }

    func programs() throws -> [String] {
        guard Self.strides.contains(stride), Self.starts.contains(start),
              let fang = Library.entry("fang"), let imp = Library.entry("imp"),
              let range = fang.source.range(of: "STEP    EQU     11") else { throw TraceError.invalidSetup }
        return [fang.source.replacingCharacters(in: range, with: "STEP    EQU     \(stride)"), imp.source]
    }

    struct Action: Encodable {
        let pc: Int
        let instruction: String
        let effect: String
        let write: Int?
        var label: String { "\(pc)   \(instruction.prefix { !$0.isWhitespace })" }

        init(_ step: StepRecord) throws {
            pc = step.pc
            var ir = step.instruction
            ir.aValue = signed(ir.aValue)
            ir.bValue = signed(ir.bValue)
            instruction = ir.description
            var change: (address: Int, value: Instruction)?
            var next: Int?
            for event in step.events {
                switch event {
                case let .coreWrite(cell, _, after, _): change = (cell, after)
                case let .taskQueued(_, cell, .jump): next = cell
                default: break
                }
            }
            write = change?.address
            if let change {
                switch change.address {
                case 0: effect = "Pointer moves to \(change.value.bValue)."
                case 7: effect = "Jump distance becomes \(signed(change.value.aValue))."
                default:
                    if change.value.opcode == .jmp {
                        effect = "Writes JMP \(signed(change.value.aValue)) at \(change.address)."
                    } else {
                        effect = "Copies MOV to \(change.address)."
                    }
                }
            } else if let next {
                effect = next == 1 ? "Jumps to the pit at 1." : "Jumps back to \(next)."
            } else if ir.opcode == .spl {
                effect = "Parent goes to 2, child to 1."
            } else { throw TraceError.missingEvent }
        }
    }

    struct Frame: Encodable {
        let turn: Int
        let fang, imp: Action
        let pointer: Int
        let aim: Int
        let cells: [String]
        let queue: [Int]
        var order: String { queue.map(String.init).joined(separator: " → ") }
    }
    struct Replay {
        let frames: [Frame]
        let outcome: RoundOutcome
        let result: Result
        let reveal: Int
        let explanation: String
    }

    private static func signed(_ value: Int) -> Int {
        DecodeLine.signed(value, config.coreSize)
    }

    func run() throws -> Replay {
        let config = Self.config
        let code = try programs().map { try Assembler.assembleOrThrow($0, config: config, warriorCount: 2) }
        let loaded = try Loader.place(code, config: config, addresses: [0, start])
        var engine = Engine(config: config, warriors: loaded)
        var frames = [Frame]()
        var aim = 0
        for turn in 1...config.maxCycles {
            guard let first = engine.step(), first.warrior == 0,
                  let second = engine.step(), second.warrior == 1 else { throw TraceError.missingEvent }
            // Freeze the view on the second target as the loop moves on.
            let pointer = engine.core[0].bValue
            if turn <= 9 { aim = pointer }
            guard aim >= 2, aim + 2 < config.coreSize else { throw TraceError.missingEvent }
            frames.append(Frame(turn: turn, fang: try Action(first), imp: try Action(second),
                                pointer: pointer, aim: aim,
                                cells: engine.core[(aim - 2)...(aim + 2)].map { $0.opcode.mnemonic },
                                queue: engine.queues[1].toArray()))
        }
        let throwFrame = frames[8]
        guard let outcome = engine.outcome, let target = throwFrame.fang.write,
              target == throwFrame.aim else { throw TraceError.missingEvent }
        if throwFrame.imp.pc == target && throwFrame.queue == [1] {
            return Replay(frames: frames, outcome: outcome, result: .trap, reveal: 10,
                          explanation: "Imp runs JMP at \(target) on turn 9. It splits at 1 on turn 10.")
        }
        if let erased = frames.dropFirst(8).first(where: { $0.imp.write == target }) {
            return Replay(frames: frames, outcome: outcome, result: .erase, reveal: erased.turn + 1,
                          explanation: "Imp writes MOV at \(target) on turn \(erased.turn) and runs it on turn \(erased.turn + 1).")
        }
        guard throwFrame.imp.pc > target else { throw TraceError.missingEvent }
        return Replay(frames: frames, outcome: outcome, result: .past, reveal: 9,
                      explanation: "Imp is already at \(throwFrame.imp.pc) when Fang writes behind it at \(target).")
    }
}

@MainActor @Observable final class FangLesson: CourseLesson {
    enum Stage: Int, CaseIterable {
        case aim, offset, catchImp, pit, erase, lab

        var title: String {
            switch self {
            case .aim: "Where will Fang throw next?"
            case .offset: "Aim the jump"
            case .catchImp: "Who gets there first?"
            case .pit: "Whose processes are they?"
            case .erase: "Move Imp back one cell"
            case .lab: "Catch Imp on turn 9"
            }
        }
        var text: String {
            switch self {
            case .aim: "A pointer in cell 0 tells Fang where to write a jump trap. It starts at 7. Fang adds 11 before each throw. On turn 4 it writes the first trap at 18. Five turns later it throws again."
            case .offset: "Fang wants any process that runs the jump at 29 to go to a pit at cell 1. A jump counts from its own address. Add the signed distance to 29 to reach 1."
            case .catchImp: "Imp starts at 21. Each MOV copies itself one cell ahead and Imp follows. After eight turns, Imp is ready to run cell 29. Fang acts first on turn 9. It writes its jump at 29, then Imp reads that cell."
            case .pit: "Imp jumps to Fang’s pit at 1. It runs SPL, which starts a child. The parent continues at 2 and the child waits at 1. A warrior gets one instruction each turn, however many processes it has."
            case .erase: "Restart Imp at 20. On turn 9, Fang writes JMP at 29. Imp now runs MOV at 28 and copies itself one cell ahead. On turn 10 Imp runs cell 29."
            case .lab: "Try starts 20, 21 and 22 with stride 11. Erase means Imp replaces the jump. Trap means Imp runs it. Past means Imp has already passed it. Can you catch Imp with each stride?"
            }
        }
        var prompt: String {
            switch self {
            case .aim: "Which cell gets the second trap?"
            case .offset: "Which distance belongs in JMP?"
            case .catchImp: "What does Imp run on turn 9?"
            case .pit: "Whose queue holds the two processes?"
            case .erase: "What does Imp run on turn 10?"
            case .lab: "What happens to the second trap?"
            }
        }
        var options: [String] {
            switch self {
            case .aim: ["18", "22", "29"]
            case .offset: ["−28", "−29", "+1"]
            case .catchImp, .erase: ["MOV", "JMP", "SPL"]
            case .pit: ["Fang", "Imp", "Both"]
            case .lab: FangTrial.Result.allCases.map(\.rawValue)
            }
        }
        var opening: Int {
            switch self {
            case .aim: 4
            case .offset: 6
            case .catchImp, .erase, .lab: 8
            case .pit: 9
            }
        }
    }

    private(set) var stage = Stage.aim
    private(set) var trial = FangTrial()
    private(set) var replay: FangTrial.Replay?
    private(set) var turn = Stage.aim.opening
    private(set) var choice: Int?
    private(set) var previous: String?

    init() { replay = try? trial.run() }

    var correct: Int {
        switch stage {
        case .aim: 2
        case .offset, .erase: 0
        case .catchImp, .pit: 1
        case .lab: FangTrial.Result.allCases.firstIndex { $0 == replay?.result } ?? -1
        }
    }
    var answered: Bool { choice == correct }
    var end: Int {
        guard answered || (stage == .lab && choice != nil) else { return stage.opening }
        switch stage {
        case .aim: return 6
        case .offset: return 8
        case .catchImp: return 9
        case .pit: return 11
        case .erase: return 10
        case .lab: return FangTrial.config.maxCycles
        }
    }
    var frame: FangTrial.Frame? {
        guard let replay, replay.frames.indices.contains(turn - 1) else { return nil }
        return replay.frames[turn - 1]
    }
    var feedback: String? {
        guard choice != nil, let replay else { return nil }
        switch stage {
        case .aim: return answered ? "18 + 11 = 29. Fang reads the pointer to decide where to write. This is indirect addressing."
            : "The first throw already used 18. Add the stride once more."
        case .offset: return answered ? "29 − 28 = 1. Fang prepares JMP −28 on turn 8, then copies it to 29 on turn 9."
            : "Count backwards from 29 to 1. A jump of −29 would land at 0."
        case .catchImp: return answered ? "Imp runs the new JMP and heads to cell 1. The queue shows the address Imp will run next."
            : "Read cell 29 after Fang’s write. Imp uses whatever is there now."
        case .pit: return answered ? "Both belong to Imp. The parent runs Fang’s ADD next. Choose Next to see both warriors change the same pointer."
            : "The pit belongs to Fang’s program. Which warrior took the turn that started the child?"
        case .erase: return answered ? "Imp runs MOV. Step back to turn 9. Fang writes the trap and Imp erases it on the same turn."
            : "Imp writes after Fang on turn 9. What is left in cell 29?"
        case .lab: return (answered ? "Correct. " : "Look again. ") + replay.explanation
        }
    }
    func predict(_ index: Int) {
        guard stage.options.indices.contains(index), let replay else { return }
        choice = index
        seek(stage == .lab ? replay.reveal : (stage == .pit && answered ? 10 : end))
    }
    func seek(_ value: Int) { turn = max(1, min(end, value)) }
    func configure(_ new: FangTrial) {
        guard stage == .lab, new != trial else { return }
        if choice != nil, let replay {
            previous = "Stride \(trial.stride) · Imp \(trial.start) · \(replay.result.rawValue)"
        }
        load(new)
    }
    private func load(_ new: FangTrial) {
        trial = new
        replay = try? new.run()
        choice = nil
        turn = stage.opening
    }
    func restart() { go(.aim) }
    func advance() {
        if answered, let next = Stage(rawValue: stage.rawValue + 1) { go(next) }
    }
    func back() {
        if let previous = Stage(rawValue: stage.rawValue - 1) { go(previous) }
    }
    private func go(_ step: Stage) {
        stage = step
        previous = nil
        load(FangTrial(start: stage == .erase ? 20 : 21))
    }
}
