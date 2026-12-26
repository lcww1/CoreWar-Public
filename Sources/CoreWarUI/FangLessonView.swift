import SwiftUI

public struct FangLessonView: View {
    public static let windowID = "fang-trap"
    @State private var lesson = FangLesson()
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    public init() {}
    init(lesson: FangLesson) { _lesson = State(initialValue: lesson) }

    public var body: some View {
        CourseWindow(title: "How does Fang trap an Imp?", number: 5, id: Self.windowID, lesson: lesson,
                     index: lesson.stage.rawValue, steps: FangLesson.Stage.allCases.count,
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
            Button("Next experiment · How do three Imps form a ring?") {
                openWindow(id: RingLessonView.windowID)
            }
            Button("Finish experiment") { dismissWindow(id: Self.windowID) }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 7) {
            Picker("Stride", selection: Binding(get: { lesson.trial.stride }, set: {
                lesson.configure(FangTrial(stride: $0, start: lesson.trial.start))
            })) {
                ForEach(FangTrial.strides, id: \.self) { Text(String($0)) }
            }.pickerStyle(.segmented)
            Picker("Imp starts at", selection: Binding(get: { lesson.trial.start }, set: {
                lesson.configure(FangTrial(stride: lesson.trial.stride, start: $0))
            })) {
                ForEach(FangTrial.starts, id: \.self) { Text(String($0)) }
            }
            if let previous = lesson.previous { Text("Previous · \(previous)").font(.callout.bold()) }
        }
    }

    private func action(_ label: String, _ step: FangTrial.Action) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label).bold()
                Spacer()
                Text(step.label).font(.body.monospaced())
            }
            Text(step.effect).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label). Cell \(step.label). \(step.effect)")
    }

    @ViewBuilder private func trace(_ frame: FangTrial.Frame) -> some View {
        Text("Turn \(frame.turn)   ·   Stride \(lesson.trial.stride)   ·   Imp from \(lesson.trial.start)")
            .font(.title3.bold().monospacedDigit())
        action("1   Fang", frame.fang)
        action("2   Imp", frame.imp)
        Text("After both moves   ·   Pointer = \(frame.pointer)").font(.headline)
        HStack(spacing: 5) {
            ForEach(frame.cells.indices, id: \.self) { index in
                let cell = frame.aim + index - 2
                let op = frame.cells[index]
                let shape = RoundedRectangle(cornerRadius: 7)
                VStack(spacing: 4) {
                    Text(String(cell)).font(.callout.bold().monospacedDigit())
                    Text(op).font(.headline.monospaced())
                }
                .frame(maxWidth: .infinity).padding(.vertical, 7)
                .background(Color.accentColor.opacity(op == "JMP" ? 0.22 : 0.05), in: shape)
                .overlay(shape.strokeBorder(index == 2 ? Color.primary : Color.secondary.opacity(0.5),
                                            lineWidth: index == 2 ? 2.5 : 1))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Cell \(cell), \(op). \(index == 2 ? "Target" : "")")
            }
        }
        Text("Imp queue · next address first").font(.callout)
        Text(frame.order).font(.title2.bold().monospacedDigit())
            .accessibilityLabel("Imp queue. " + frame.queue.map(String.init).joined(separator: ", then "))
        HStack {
            Button("Start") { show(1) }.disabled(lesson.turn == 1)
            Button("Previous") { show(lesson.turn - 1) }.disabled(lesson.turn == 1)
            Button("Next") { show(lesson.turn + 1) }.disabled(lesson.turn == lesson.end)
            Button("Last") { show(lesson.end) }.disabled(lesson.turn == lesson.end)
        }
        Text(frame.turn > 9 ? "The outline stays on the second target. Both warriors survive the 14-turn experiment."
             : "The outline follows Fang’s target. Read the two moves in order, then check what remains in the target cell.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func show(_ turn: Int) {
        lesson.seek(turn)
        guard let frame = lesson.frame else { return }
        announceFeedback("Turn \(turn). Fang \(frame.fang.effect) Imp \(frame.imp.effect) Target \(frame.aim) holds \(frame.cells[2]). Imp queue \(frame.order).")
    }
}
