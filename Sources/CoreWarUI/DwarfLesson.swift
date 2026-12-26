import CoreWarKit
import Foundation
import Observation

/// A stationary pointer experiment. This is a diagram, not a 20-cell battle.
struct MarkingRing {
    static let size = 20
    let stride: Int

    static func gcd(_ a: Int, _ b: Int) -> Int {
        var x = a, y = b
        while y != 0 { (x, y) = (y, x % y) }
        return x
    }

    var divisor: Int { Self.gcd(Self.size, stride) }
    var count: Int { Self.size / divisor }

    // Includes the repeated zero when the circuit is complete.
    func path(through index: Int) -> [Int] {
        (0...min(max(0, index), count)).map { ($0 * stride) % Self.size }
    }
}

/// The two supplied programs, with explicit placements and Dwarf moving first.
/// k counts DAT drops starting at zero. Never extrapolate past a hit or takeover.
struct DwarfRace: Hashable, Sendable {
    enum Stride: Int, CaseIterable, Sendable { case four = 4, five = 5 }
    static let starts = 4289...4294
    static let dwarf = 3413
    let stride: Stride
    let start: Int

    init(_ stride: Stride, start: Int) {
        precondition(Self.starts.contains(start))
        self.stride = stride
        self.start = start
    }

    struct Drop: Equatable {
        let k: Int
        let target: Int
        let imp: Int
        var gap: Int { imp - target }
        var cycle: Int { 1 + 3 * k }
    }

    var closing: Int { stride.rawValue - 3 }
    var initialGap: Int { start + 1 - (Self.dwarf + 3 + stride.rawValue) }
    var crossing: Int { (initialGap + closing - 1) / closing }

    func drop(_ k: Int) -> Drop {
        precondition((0...crossing).contains(k))
        return Drop(k: k, target: Self.dwarf + 3 + stride.rawValue * (k + 1),
                    imp: start + 1 + 3 * k)
    }

    var hits: Bool { initialGap.isMultiple(of: MarkingRing.gcd(8000, closing)) }

    // An isolated Standard round, without the UI recorder, persistence or free-play session.
    func simulate() async throws -> RoundOutcome {
        let source = Scenarios.dwarfSource.replacingOccurrences(of: "ADD.AB  #4,",
                                                                with: "ADD.AB  #\(stride.rawValue),")
        let pair = try [source, Scenarios.impSource].map {
            try Assembler.assembleOrThrow($0, config: .standard, warriorCount: 2)
        }
        let loaded = try Loader.place(pair, config: .standard, addresses: [Self.dwarf, start])
        var engine = Engine(config: .standard, warriors: loaded)
        while true {
            try Task.checkCancellation()
            for _ in 0..<1024 {
                _ = engine.step()
                if let outcome = engine.outcome { return outcome }
            }
            await Task.yield()
        }
    }
}

@MainActor @Observable
final class DwarfLesson {
    enum Stage: Int, CaseIterable {
        case ring, pattern, speed, miss, shift, lab

        var title: String {
            switch self {
            case .ring: "How far does four reach?"
            case .pattern: "Can you reach every cell?"
            case .speed: "Now the target moves"
            case .miss: "Can the gap reach zero?"
            case .shift: "Move Imp one cell"
            case .lab: "Test your rule"
            }
        }
        var text: String {
            switch self {
            case .ring: "Each step is called a stride. Mark 0, then add four each time. After 19, wrap back to 0. Count the different cells you mark before the first repeat, including cell 0 once."
            case .pattern: "Compare strides on the same 20 cells. Which stride will mark every cell before returning to zero? Try the controls and look for a common factor."
            case .speed: "Dwarf lays a stop instruction (DAT) every three cycles. Imp copies itself one cell per cycle. Between drops, Dwarf’s target advances five cells and Imp advances three. How much does the gap shrink?"
            case .miss: "Dwarf starts at 3413. Imp starts at 4291. At the first drop, Dwarf targets 3421 and Imp is about to run 4292. The gap is 871. If it shrinks by two, can Dwarf hit Imp?"
            case .shift: "Keep the stride at five. Start Imp at 4292 instead. Its first threatened cell is now 4293. The gap starts at 872. How many more drops, after the first, will close it?"
            case .lab: "Choose a stride and an Imp start. Predict a hit or a miss, then check the actual battle. Compare two runs that differ in only one setting."
            }
        }
        var choices: [String] {
            switch self {
            case .ring: ["4", "5", "20"]
            case .pattern: ["3", "4", "5"]
            case .speed: ["5", "3", "2"]
            case .miss: ["Yes", "No"]
            case .shift: ["435", "436", "872"]
            case .lab: ["Hit", "Miss"]
            }
        }
        var prompt: String {
            switch self {
            case .ring: "How many distinct cells?"
            case .pattern: "Which stride covers all 20?"
            case .speed: "Cells gained per drop?"
            case .miss: "Will Dwarf catch Imp?"
            case .shift: "How many more drops?"
            case .lab: "Predict, then run"
            }
        }
    }

    private(set) var stage: Stage = .ring
    private(set) var choice: Int?
    private(set) var ring = MarkingRing(stride: 4)
    private(set) var mark = 2
    private(set) var race = DwarfRace(.five, start: 4291)
    private(set) var selectedDrop = 0
    private(set) var result: String?
    private(set) var previousTrial: DwarfRace?
    private var completedTrial: DwarfRace?
    private(set) var running = false
    private var run: Task<Void, Never>?

    var correctIndex: Int {
        switch stage {
        case .ring, .miss, .shift: 1
        case .pattern: 0
        case .speed: 2
        case .lab: race.hits ? 0 : 1
        }
    }
    var answered: Bool { choice == correctIndex }
    var feedback: String? {
        guard let choice else { return nil }
        if stage == .lab { return result }
        switch stage {
        case .ring:
            return answered ? "Five cells. The next mark returns to 0, so the same five repeat."
                : "Count 0 as your first mark. Stop just before it appears a second time."
        case .pattern:
            return answered ? "Three and 20 share only the factor 1. A loop ends after a whole number of laps. Divide 20 by the greatest common divisor (GCD) of 20 and the stride to count distinct cells."
                : "Both 20 and \(stage.choices[choice]) can be divided by \(stage.choices[choice]). Try a stride that shares no factor above one with 20."
        case .speed:
            return answered ? "Dwarf gains 5 − 3 = 2 cells. For a moving target, use the difference between the two steps."
                : "Count how many cells Imp moves while Dwarf goes through ADD, MOV and JMP. Subtract that from five."
        case .miss:
            return answered ? "The gap jumps from +1 to −1. Subtracting two keeps it odd, even across a lap of 8,000. Imp overwrites old traps. Both survive to 80,000 cycles."
                : "Start at 871 and subtract two repeatedly. Can an odd number become even by adding a lap of 8,000?"
        case .shift:
            return answered ? "872 ÷ 2 = 436. At cycle 1309 Dwarf writes DAT into 5601 just before Imp runs it. The same code now wins."
                : "The gap closes by two each time. Divide 872 by two. The first drop is numbered zero."
        case .lab: return nil
        }
    }

    func changeStride(_ stride: Int) {
        guard stage == .pattern, (1...10).contains(stride) else { return }
        ring = MarkingRing(stride: stride)
        mark = ring.count
    }

    func moveMark(to index: Int) { mark = min(max(0, index), ring.count) }
    func moveDrop(to k: Int) { selectedDrop = min(race.crossing, max(0, k)) }

    func configure(_ trial: DwarfRace) {
        guard stage == .lab, trial != race else { return }
        cancel()
        if let completedTrial {
            previousTrial = completedTrial
            self.completedTrial = nil
        }
        race = trial
        selectedDrop = 0
        choice = nil
        result = nil
    }

    func predict(_ index: Int) {
        guard stage.choices.indices.contains(index), !running else { return }
        choice = index
        switch stage {
        case .ring: if answered { mark = ring.count }
        case .pattern: if let stride = Int(stage.choices[index]) { changeStride(stride) }
        case .speed: if answered { selectedDrop = 1 }
        case .miss, .shift: if answered { selectedDrop = race.crossing }
        case .lab: runTrial()
        }
    }

    private func runTrial() {
        running = true
        result = nil
        let trial = race
        run = Task { [weak self] in
            do {
                let outcome = try await trial.simulate()
                guard !Task.isCancelled, let self else { return }
                self.running = false
                self.run = nil
                self.selectedDrop = trial.crossing
                let drop = trial.drop(trial.crossing)
                let agrees = trial.hits
                    ? outcome.survivors == [0] && outcome.cycle == drop.cycle
                    : outcome.survivors == [0, 1] && outcome.reason == .cycleLimit
                let summary = trial.hits
                    ? "Dwarf wins at cell \(drop.target), cycle \(outcome.cycle)."
                    : "The addresses pass one cell apart. Both survive to cycle \(outcome.cycle). It’s a tie."
                if agrees { self.completedTrial = trial }
                self.result = agrees ? (self.answered ? "Correct. " : "Look again. ") + summary
                    : "The engine and the predicted trace disagree. Restart the experiment."
            } catch {
                guard !Task.isCancelled else { return }
                self?.running = false
                self?.result = "The practice battle could not run. Restart the experiment."
            }
        }
    }

    func advance() {
        guard answered, let next = Stage(rawValue: stage.rawValue + 1) else { return }
        go(to: next)
    }
    func back() {
        if let previous = Stage(rawValue: stage.rawValue - 1) { go(to: previous) }
    }
    func restart() { go(to: .ring) }
    func cancel() {
        run?.cancel()
        run = nil
        running = false
    }

    private func go(to newStage: Stage) {
        cancel()
        stage = newStage
        previousTrial = nil
        completedTrial = nil
        choice = nil
        result = nil
        ring = MarkingRing(stride: 4)
        mark = stage == .ring ? 2 : ring.count
        race = DwarfRace(.five, start: stage == .shift ? 4292 : 4291)
        selectedDrop = 0
    }
}
