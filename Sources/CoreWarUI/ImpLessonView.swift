import CoreWarKit
import SwiftUI

public struct ImpLessonView: View {
    public static let windowID = "imp-queue"
    @State private var lesson = ImpLesson()
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    public init() {}
    init(lesson: ImpLesson) { _lesson = State(initialValue: lesson) }

    public var body: some View {
        CourseWindow(title: "Can an Imp be everywhere at once?", number: 2, id: Self.windowID, lesson: lesson,
                     index: lesson.stage.rawValue, steps: ImpLesson.Stage.allCases.count,
                     heading: lesson.stage.title, answered: lesson.answered,
                     back: lesson.back, advance: lesson.advance) {
            Text(lesson.stage.text)
            if lesson.stage == .lab { settings }
            if lesson.frame != nil {
                CoursePredictions(prompt: lesson.stage.prompt, options: lesson.stage.options,
                                  feedback: lesson.feedback, answered: lesson.answered) { index in
                    lesson.predict(index)
                    if let feedback = lesson.feedback {
                        let more = lesson.answered && lesson.stage != .lab ? " Press Return to continue." : ""
                        announceFeedback(feedback + more)
                    }
                }
            } else {
                Label("Could not replay this trial. Restart the experiment.", systemImage: "exclamationmark.triangle")
            }
        } diagram: {
            if let frame = lesson.frame { trace(frame) }
        } finish: {
            Button("Next experiment · How does Seeker find Mice?") {
                openWindow(id: SeekerLessonView.windowID)
            }
            Button("Finish experiment") { dismissWindow(id: Self.windowID) }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Launch", selection: Binding(get: { lesson.trial.launch }, set: {
                lesson.configure(ImpTrial($0, deadline: lesson.trial.deadline))
            })) {
                ForEach(ImpTrial.Launch.allCases, id: \.self) { Text($0.rawValue) }
            }.pickerStyle(.segmented)
            Picker("Clock ticks", selection: Binding(get: { lesson.trial.deadline }, set: {
                lesson.configure(ImpTrial(lesson.trial.launch, deadline: $0))
            })) {
                ForEach(ImpTrial.ticks, id: \.self) { Text(String($0)) }
            }
            if let previous = lesson.previous {
                Text("Previous · \(previous)").font(.callout.bold())
            }
        }
    }

    @ViewBuilder private func trace(_ frame: ImpTrial.Frame) -> some View {
        let lab = lesson.stage == .lab
        let count = lab ? 10 : 8
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: count / 2)
        Text("0   \(lesson.trial.launch.rawValue)       1   MOV.I $0, $1")
            .font(.headline.monospaced())
            .accessibilityLabel("Cell 0, \(lesson.trial.launch.rawValue). Cell 1, MOV.I $0, $1.")
        Text(frame.turn == 0 ? "Before turn 1" : "After turn \(frame.turn)")
            .font(.title3.bold())
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(0..<count, id: \.self) { cell in
                let opcode = frame.cells[cell]
                let names = frame.queue.filter { $0.cell == cell }.map(\.name).joined(separator: " ")
                let marked = frame.destination == cell
                VStack(spacing: 3) {
                    Text(String(cell)).font(.caption.bold().monospacedDigit())
                    Text(opcode.mnemonic).font(.headline.monospaced())
                    Text(names.isEmpty ? " " : names).font(.callout.bold())
                }
                .frame(maxWidth: .infinity).padding(.vertical, 5)
                .background(Color.accentColor.opacity(opcode == .mov ? 0.18 : 0.04),
                            in: RoundedRectangle(cornerRadius: 7))
                .overlay {
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(marked ? Color.primary : Color.secondary.opacity(0.5),
                                      lineWidth: marked ? 2.5 : 1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Cell \(cell), \(opcode.mnemonic). \(names) \(marked ? "Written by Imp this turn." : "")")
            }
        }
        Text("Imp queue · front to back").font(.callout)
        Text(frame.order).font(.title2.bold().monospacedDigit())
            .accessibilityLabel("Next for Imp. " + frame.queue.map(\.label).joined(separator: ", then "))
        Text(frame.action).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 36)
        if lab {
            Text(frame.clock).font(.headline)
        } else if lesson.stage == .trail && lesson.choice == nil {
            Text("Look for A in the queue.").font(.callout)
        } else {
            Text("One instruction per turn · \(frame.queue.count) live \(frame.queue.count == 1 ? "process" : "processes")")
                .font(.callout)
        }
        HStack {
            Button("Start") { show(0) }.disabled(frame.turn == 0)
            Button("Previous") { show(frame.turn - 1) }.disabled(frame.turn == 0)
            Button("Next") { show(frame.turn + 1) }.disabled(frame.turn == lesson.end)
            Button("Last") { show(lesson.end) }.disabled(frame.turn == lesson.end)
        }
        Text(lab ? "Clock is a second program. Its DJN counts down once after each Imp turn. Try all three launches with nine ticks."
                 : "Letters mark the processes waiting to run. A heavy outline shows where Imp just wrote.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func show(_ turn: Int) {
        lesson.seek(turn)
        guard let frame = lesson.frame else { return }
        let clock = lesson.stage == .lab ? frame.clock : ""
        announceFeedback("Turn \(frame.turn). \(frame.action) Queue. \(frame.order). \(clock)")
    }
}
