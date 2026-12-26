import CoreWarKit
import Observation

/// A fresh Tiny battle for each prediction. One turn is Seeker's instruction
/// followed by Mice's instruction. Turn 1 corresponds to engine cycle 0.
struct SeekerTrial: Equatable {
    static let strides = [5, 7, 11]
    static let bases = 29...35
    static let window = 12...51
    static var config: BattleConfig {
        var config = BattleConfig.tiny
        config.maxCycles = 73
        return config
    }

    var stride = 7
    var base = 31

    struct Check: Encodable {
        let turn: Int
        let cell: Int
        let opcode: String
        let b: Int
        var write: Int?

        var action: String {
            if let write { return "Flag · Seeker writes DAT here on turn \(write)." }
            return "Skip · Seeker adds the stride again."
        }
    }

    // These same read-time snapshots drive the website's offline replay.
    struct Replay: Encodable {
        let stride, base: Int
        let checks: [Check]
        let split: Bool
        let turn, cell: Int

        var openingCount: Int { checks.prefix { window.contains($0.cell) }.count }
        var firstFlag: String {
            if let first = checks.first(where: { $0.b != 0 }) { return "First flag on turn \(first.turn)" }
            return "No flags"
        }
        var result: String {
            split ? "Mice queues a child at \(cell) on turn \(turn). Both survive to the limit."
                  : "Mice stops at \(cell) on turn \(turn). Seeker wins."
        }
        var summary: String { "Stride \(stride) · load \(base) · \(split ? "split" : "stop") on \(turn)" }
    }

    enum TraceError: Error { case invalidSetup, missingEvent }

    func programs() throws -> [String] {
        guard Self.strides.contains(stride), Self.bases.contains(base),
              let mice = Library.entry("mice") else { throw TraceError.invalidSetup }
        return [Library.scannerTemplate(stride: stride), mice.source]
    }

    func run() throws -> Replay {
        let config = Self.config
        let code = try programs().map { try Assembler.assembleOrThrow($0, config: config, warriorCount: 2) }
        let loaded = try Loader.place(code, config: config, addresses: [0, base])
        var engine = Engine(config: config, warriors: loaded)
        var checks = [Check]()
        while let step = engine.step() {
            let turn = step.cycle + 1
            for event in step.events {
                switch (step.warrior, event) {
                case (0, let .operandResolved(.b, _, _, _, cell, read)) where step.instruction.opcode == .jmz:
                    checks.append(Check(turn: turn, cell: cell, opcode: read.opcode.mnemonic, b: read.bValue))
                case (0, let .coreWrite(cell, _, after, .moveDest)):
                    guard let last = checks.last, last.cell == cell, last.b != 0,
                          last.turn + 1 == turn, after.opcode == .dat else { throw TraceError.missingEvent }
                    checks[checks.count - 1].write = turn
                case (1, let .taskQueued(_, cell, .split)):
                    return Replay(stride: stride, base: base, checks: checks, split: true, turn: turn, cell: cell)
                case (1, let .processDied(_, cell, _)):
                    return Replay(stride: stride, base: base, checks: checks, split: false, turn: turn, cell: cell)
                default: break
                }
            }
        }
        throw TraceError.missingEvent
    }
}

@MainActor @Observable final class SeekerLesson: CourseLesson {
    enum Stage: Int, CaseIterable {
        case start, field, cost, shift, speed, lab
        var title: String {
            switch self {
            case .start: "Where does the search start?"
            case .field: "What can Seeker see?"
            case .cost: "What does a flag cost?"
            case .shift: "Move Mice one cell"
            case .speed: "Is quicker always better?"
            case .lab: "Beat the first split"
            }
        }
        var text: String {
            switch self {
            case .start: "Mice is copying itself. Can Seeker stop it before it starts a second process? Seeker’s pointer holds 12. On turn 1 it adds a stride of 7. On turn 2 it checks the new address."
            case .field: "Seeker tests the second number in each cell, the B-field. It flags a cell if B is nonzero. Compare these readings.\n26    DAT    B = 0\n33    DAT    B = 561\n40    JMP    B = 0"
            case .cost: "Seeker flags cell 33 on turn 6. A skip takes two turns to reach the next check. After a flag, Seeker must write DAT, jump back, add 7 and check. Each action takes one turn."
            case .shift: "Load Mice at 32 instead of 31. On turn 10, cell 40 now holds SEQ with B = 792. Mice will run cell 40 on turn 11. Seeker acts first each turn. Running DAT stops a process."
            case .speed: "Load Mice at 31 again. Stride 7 flagged data on turn 6. Stride 5 first flags data on turn 8, then flags cell 37 on turn 12. Mice will run 37 on turn 14."
            case .lab: "Can you find a split with no flags? Try stride 11. Change one setting at a time. Will Mice stop early or split on turn 73?"
            }
        }
        var prompt: String {
            switch self {
            case .start: "Which cell does Seeker check first?"
            case .field: "Which cell triggers a write?"
            case .cost: "On which turn does it check cell 40?"
            case .shift: "Will Mice stop or split?"
            case .speed: "Which stride stops Mice before it splits?"
            case .lab: "Predict what happens to Mice."
            }
        }
        var options: [String] {
            switch self {
            case .start: ["7", "12", "19"]
            case .field: ["26", "33", "40"]
            case .cost: ["8", "9", "10"]
            case .shift, .lab: ["Stop", "Split"]
            case .speed: ["5", "7", "Both"]
            }
        }
        var opening: Int {
            switch self {
            case .start, .lab: 0
            case .field: 1
            case .cost: 3
            case .shift: 4
            case .speed: 5
            }
        }
    }

    private(set) var stage = Stage.start
    private(set) var trial = SeekerTrial()
    private(set) var replay: SeekerTrial.Replay?
    private(set) var position = 0
    private(set) var choice: Int?
    private(set) var previous: String?

    init() { replay = try? trial.run() }

    var correct: Int {
        switch stage {
        case .start, .cost: 2
        case .field: 1
        case .shift, .speed: 0
        case .lab: replay?.split == true ? 1 : 0
        }
    }
    var answered: Bool { choice == correct }
    var end: Int {
        guard answered || (stage == .lab && choice != nil) else { return stage.opening }
        switch stage {
        case .start: return 1
        case .field: return 3
        case .cost, .shift: return 4
        case .speed, .lab: return replay?.checks.count ?? 0
        }
    }
    var window: ClosedRange<Int> {
        let first = SeekerTrial.window
        let page = ((check?.cell ?? first.lowerBound) - first.lowerBound) / first.count
        let start = first.lowerBound + page * first.count
        return start...(start + first.count - 1)
    }
    var check: SeekerTrial.Check? {
        guard let replay, position > 0, position <= replay.checks.count else { return nil }
        return replay.checks[position - 1]
    }
    var feedback: String? {
        guard choice != nil, let replay else { return nil }
        switch stage {
        case .start: return answered ? "12 + 7 = 19. Adding 7 again takes the search to 26."
            : "Start with the pointer and add one stride before reading."
        case .field: return answered ? "Seeker flags data at 33 and skips a working jump at 40. It only tests B."
            : "Ignore the instruction names. Which second number differs from zero?"
        case .cost: return answered ? "Write on 7, jump on 8, add on 9, check on 10. The jump at 40 escapes. On turn 73 Mice splits, starting a child."
            : "Count four actions after turn 6. Writing and jumping cost two extra turns."
        case .shift: return answered ? "Seeker replaces SEQ with DAT on turn 11. Mice runs it that very turn and stops. The search addresses stayed the same."
            : "B is nonzero. What will be in cell 40 after Seeker acts on turn 11?"
        case .speed: return answered ? "Stride 5 writes DAT at 37 on turn 13. Mice runs it on turn 14. Stride 5 flags later but stops Mice in time."
            : "Stride 7 let Mice split. For stride 5, compare the write on turn 13 with the read on turn 14."
        case .lab: return (answered ? "Correct. " : "Look again. ") + replay.result
        }
    }
    func predict(_ index: Int) {
        guard stage.options.indices.contains(index), replay != nil else { return }
        choice = index
        seek(stage == .lab ? replay?.openingCount ?? 0 : end)
    }
    func seek(_ value: Int) { position = max(0, min(end, value)) }
    func configure(_ new: SeekerTrial) {
        guard stage == .lab, new != trial else { return }
        if choice != nil { previous = replay?.summary }
        load(new)
    }
    private func load(_ new: SeekerTrial) {
        trial = new
        replay = try? new.run()
        position = stage.opening
        choice = nil
    }
    func restart() { go(.start) }
    func advance() {
        if answered, let next = Stage(rawValue: stage.rawValue + 1) { go(next) }
    }
    func back() {
        if let previous = Stage(rawValue: stage.rawValue - 1) { go(previous) }
    }
    private func go(_ step: Stage) {
        stage = step
        previous = nil
        load(SeekerTrial(stride: stage == .speed ? 5 : 7, base: stage == .shift ? 32 : 31))
    }
}
