import CoreWarKit
import Observation

/// Isolated Tiny battles. One hop takes 46 Gemini instructions. Run one
/// more turn so the student sees which instruction the jump actually reached.
struct GeminiTrial: Equatable {
    enum Plan: String, CaseIterable {
        case follow = "Follow", fixed = "Fixed", reset = "Reset"

        var hint: String {
            switch self {
            case .follow: "Follow the copy. Gaps start at 100 and grow by one."
            case .fixed: "Jump 100 from the current entry. Let the copy drift."
            case .reset: "Restore 99 in each copy, then jump 100 from the entry."
            }
        }
    }
    static let hops = 2...8
    static let idle = 760
    var plan = Plan.follow
    var goal = 2
    var config: BattleConfig {
        var config = BattleConfig.tiny
        config.maxCycles = goal * 46 + 1
        return config
    }

    enum TraceError: Error { case invalidSetup, missingEvent }

    func programs() throws -> [String] {
        guard Self.hops.contains(goal), let original = Library.entry("gemini")?.source,
              let end = original.range(of: "        SUB.AB  #7, $dst") else { throw TraceError.invalidSetup }
        // Keep the library's copy loop. In both fixed variants the last
        // jump reaches start + GAP, measured from the current program.
        let code: String
        switch plan {
        case .follow: code = original
        case .fixed, .reset:
            let prepare = plan == .fixed ? "SUB.AB  #7, $dst" : "MOV.AB  #GAP-1, $dst+GAP"
            code = original[..<end.lowerBound] + "        \(prepare)\n        JMP     $start+GAP\n        END"
        }
        return [code, ";redcode-94\n;name Idle\n;assert 1\nJMP $0"]
    }

    enum Moment: String, Encodable { case start, first, add, copy, prepare, jump, land, stop }

    struct Frame: Encodable {
        let hop, turn, origin: Int
        let moment: Moment
        let pointer: Int       // current destination pointer's B-field
        let base: Int?         // first actual write of this hop
        let stored: Int?       // B-field in the new copy, once written
        let landing: Int?      // jump target or actual PC on the next turn

        var copied: Int {
            switch moment {
            case .start: 0
            case .first, .add: 1
            case .copy: 2
            default: 9
            }
        }
        var note: String {
            switch moment {
            case .start: "Gemini runs MOV at 2. Its destination pointer lives at 1."
            case .first: "MOV copies the first cell. The destination pointer has yet to move."
            case .add: "Two ADDs advance the pointers. The destination pointer now holds \(pointer)."
            case .copy: "MOV copies the destination pointer itself. The copy inherits \(pointer)."
            case .prepare: stored == 99
                ? "All nine cells are in place. Reset restores 99 in the copy’s pointer."
                : "All nine cells are in place. Subtracting 7 aims the old pointer at the new MOV."
            case .jump: "The jump chooses cell \(landing ?? 0). The next turn runs what is there."
            case .land: "Gemini runs MOV at \(landing ?? 0) and begins copying again."
            case .stop: "Gemini runs DAT at \(landing ?? 0) and stops. The new MOV is one cell ahead."
            }
        }
    }

    struct Replay {
        let frames: [Frame]
        let outcome: RoundOutcome
        var stopped: Bool { frames.last?.moment == .stop }
        var address: Int? { frames.last?.landing }
        var path: String {
            (["2"] + frames.filter { $0.moment == .jump }.compactMap { $0.landing.map(String.init) })
                .joined(separator: " → ")
        }
    }

    func run() throws -> Replay {
        let config = self.config
        let code = try programs().map { try Assembler.assembleOrThrow($0, config: config, warriorCount: 2) }
        let loaded = try Loader.place(code, config: config, addresses: [0, Self.idle])
        var engine = Engine(config: config, warriors: loaded)
        var hop = 1, origin = 0
        var base: Int?
        var frames = [Frame(hop: 1, turn: 0, origin: 0, moment: .start, pointer: engine.core[1].bValue,
                            base: nil, stored: nil, landing: nil)]
        // Use the actual MOV destinations, self-modified fields and queue.
        // Keep just the moments needed to reconstruct the drift.
        while let step = engine.step() {
            guard step.warrior == 0 else { continue }
            let turn = step.cycle + 1
            var landing: Int?
            let moment: Moment
            if step.instruction.opcode == .dat || turn == config.maxCycles {
                guard step.instruction.opcode == .dat || step.instruction.opcode == .mov else {
                    throw TraceError.missingEvent
                }
                moment = step.instruction.opcode == .dat ? .stop : .land
                landing = step.pc
            } else if step.instruction.opcode == .mov && step.pc == origin + 2 {
                guard let dest = step.events.compactMap({ event -> Int? in
                    if case let .coreWrite(cell, _, _, .moveDest) = event { return cell }
                    return nil
                }).first else { throw TraceError.missingEvent }
                if base == nil {
                    base = dest
                    moment = .first
                } else if let base, dest == base + 1 {
                    moment = .copy
                } else { continue }
            } else if step.pc == origin + 4 && engine.core[origin].bValue == 1 {
                moment = .add
            } else if step.pc == origin + 7 {
                moment = .prepare
            } else if step.pc == origin + 8 {
                moment = .jump
                landing = engine.queues[0].front
            } else { continue }

            guard let target = base, target + 8 < config.coreSize else { throw TraceError.missingEvent }
            let stored = moment == .first || moment == .add ? nil : engine.core[target + 1].bValue
            frames.append(Frame(hop: hop, turn: turn, origin: origin, moment: moment,
                                pointer: engine.core[origin + 1].bValue, base: target,
                                stored: stored, landing: landing))
            if moment == .jump && hop < goal && landing == target + 2 {
                hop += 1
                origin = target
                base = nil
            }
        }
        guard let outcome = engine.outcome, let last = frames.last,
              last.moment == .land || last.moment == .stop else { throw TraceError.missingEvent }
        return Replay(frames: frames, outcome: outcome)
    }
}

@MainActor @Observable final class GeminiLesson: CourseLesson {
    enum Stage: Int, CaseIterable {
        case address, copy, drift, fixed, repair, lab

        var title: String {
            switch self {
            case .address: "Where does the copy begin?"
            case .copy: "Catch the pointer changing"
            case .drift: "Measure the next hop"
            case .fixed: "Try a fixed jump"
            case .repair: "Repair the copy"
            case .lab: "Predict the landing"
            }
        }
        var text: String {
            switch self {
            case .address: "Gemini copies its nine cells, then jumps into the copy. A pointer tells MOV where to write. Add the pointer’s own address to the number it holds. Cell 1 holds 99."
            case .copy: "MOV copies one cell at a time. First it copies cell 0 to 100. Two ADDs increase both pointers by one. On turn 6, MOV copies cell 1 to 101. Which value does it read from cell 1?"
            case .drift: "Gemini jumps to MOV at 102. The new destination pointer at 101 holds 100. Add those two numbers to find where Gemini will put the first cell of its next copy."
            case .fixed: "The second copy begins at 201. The first two cells hold data (DAT), then comes MOV. Normally Gemini follows the pointer to MOV. Instead, jump exactly 100 cells from the last entry, 102. Running DAT stops Gemini."
            case .repair: "Keep the fixed jump. To put MOV at 202, the second copy must begin at 200. Before the first jump, reset the copied destination pointer at 101. Which number makes it point to 200?"
            case .lab: "Start at MOV in cell 2. Try all three rules at hop 2. Then try hop 8. After cell 799, wrap to 0."
            }
        }
        var prompt: String {
            switch self {
            case .address: "Where does the first write land?"
            case .copy: "What number gets copied into 101?"
            case .drift: "Where does the second copy begin?"
            case .fixed: "What runs after the second jump?"
            case .repair: "What should cell 101 hold?"
            case .lab: "Where will MOV run, or will Gemini stop?"
            }
        }
        var opening: Int {
            switch self {
            case .address, .lab: 0
            case .copy: 1
            case .drift, .repair: 3
            case .fixed: 9
            }
        }
    }

    private(set) var stage = Stage.address
    private(set) var trial = GeminiTrial()
    private(set) var replay: GeminiTrial.Replay?
    private(set) var position = 0
    private(set) var choice: Int?
    private(set) var previous: String?

    init() { replay = try? trial.run() }

    var options: [String] {
        switch stage {
        case .address: return ["99", "100", "101"]
        case .copy: return ["100", "99", "101"]
        case .drift: return ["199", "200", "201"]
        case .fixed: return ["MOV", "DAT"]
        case .repair: return ["99", "100", "101"]
        case .lab:
            let n = trial.goal, direct = 2 + 100 * n
            return [String(direct % 800), String((direct + n * (n - 1) / 2) % 800), "Stop"]
        }
    }
    var correct: Int {
        switch stage {
        case .address, .fixed: return 1
        case .copy, .repair: return 0
        case .drift: return 2
        case .lab:
            guard let replay, let address = replay.address, !replay.stopped else { return 2 }
            return options.firstIndex(of: String(address)) ?? -1
        }
    }
    var answered: Bool { choice == correct }
    var end: Int {
        guard answered || (stage == .lab && choice != nil) else { return stage.opening }
        switch stage {
        case .address: return 1
        case .copy: return 3
        case .drift: return 6
        case .fixed, .repair, .lab: return (replay?.frames.count ?? 1) - 1
        }
    }
    var frame: GeminiTrial.Frame? {
        guard let replay, replay.frames.indices.contains(position) else { return nil }
        return replay.frames[position]
    }
    var feedback: String? {
        guard choice != nil, let replay else { return nil }
        switch stage {
        case .address: return answered ? "1 + 99 = 100. The copy goes into 100 to 108. Its first instruction to run is MOV at 102."
            : "Count 99 cells forward from cell 1. MOV uses the pointer’s address as its starting point."
        case .copy: return answered ? "Cell 101 inherits 100. Use Previous to see the change on turn 3. The original pointer began at 99."
            : "The destination pointer has already increased once by the time MOV copies it."
        case .drift: return answered ? "101 + 100 = 201. The gaps between copies grow from 100 to 101. MOV will be at 203."
            : "Count forward from cell 101. Its new value is 100."
        case .fixed: return answered ? "102 + 100 = 202. That is DAT. Gemini stops on turn 93, one cell short of MOV at 203."
            : "The fixed jump lands at 202. The new copy starts at 201 with two DAT cells."
        case .repair: return answered ? "101 + 99 = 200. The same jump to 202 now reaches MOV. Compare turns 6 and 45 to see the repair."
            : "Subtract the pointer’s address, 101, from the target address, 200."
        case .lab:
            let result = replay.stopped ? "Gemini runs DAT at 202 on turn 93. It never makes a third jump."
                : "MOV runs at \(replay.address ?? 0) on turn \(trial.config.maxCycles). Gemini keeps going."
            return (answered ? "Correct. " : "Look again. ") + result
        }
    }
    func predict(_ index: Int) {
        guard options.indices.contains(index), replay != nil else { return }
        choice = index
        seek(end)
    }
    func seek(_ value: Int) { position = max(0, min(end, value)) }
    func configure(_ new: GeminiTrial) {
        guard stage == .lab, new != trial else { return }
        if choice != nil, let replay, let address = replay.address {
            previous = "\(trial.plan.rawValue) · hop \(trial.goal) · " + (replay.stopped ? "DAT at 202" : "MOV at \(address)")
        }
        load(new)
    }
    private func load(_ new: GeminiTrial) {
        trial = new
        replay = try? new.run()
        choice = nil
        position = stage.opening
    }
    func restart() { go(.address) }
    func advance() {
        if answered, let next = Stage(rawValue: stage.rawValue + 1) { go(next) }
    }
    func back() {
        if let previous = Stage(rawValue: stage.rawValue - 1) { go(previous) }
    }
    private func go(_ step: Stage) {
        stage = step
        previous = nil
        load(GeminiTrial(plan: step == .fixed ? .fixed : step == .repair ? .reset : .follow))
    }
}
