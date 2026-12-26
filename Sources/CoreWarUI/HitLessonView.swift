import SwiftUI

public struct HitLessonView: View {
    public static let windowID = "one-shot"
    @State private var lesson = HitLesson()
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    public init() {}
    init(lesson: HitLesson) { _lesson = State(initialValue: lesson) }

    public var body: some View {
        CourseWindow(title: "Can one hit stop all three Imps?", number: 7, id: Self.windowID, lesson: lesson,
                     index: lesson.stage.rawValue, steps: HitLesson.Stage.allCases.count,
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
            Button("Next experiment · Can one bit win four rounds?") {
                openWindow(id: BitLessonView.windowID)
            }
            Button("Finish experiment") { dismissWindow(id: Self.windowID) }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 7) {
            Picker("Target", selection: Binding(get: { lesson.trial.target }, set: {
                lesson.configure(HitTrial(target: $0, shot: lesson.trial.shot))
            })) {
                ForEach(HitTrial.targets, id: \.self) { Text(String($0)) }
            }.pickerStyle(.segmented)
            CourseNumberControl(title: "Fire on turn", range: HitTrial.shots,
                                value: Binding(get: { lesson.trial.shot }, set: { shot in
                lesson.configure(HitTrial(target: lesson.trial.target, shot: shot))
                announceFeedback("Fire on turn \(shot). Choose Early, Hit or Late.")
            }))
            if let previous = lesson.previous { Text("Previous · \(previous)").font(.callout.bold()) }
        }
    }

    private func action(_ label: String, _ effect: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).bold()
            Text(effect).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }

    private func tile(_ title: String, _ value: String, marked: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        return VStack(spacing: 4) {
            Text(title).font(.callout.bold())
            Text(value).font(.headline.monospaced())
        }
        .frame(maxWidth: .infinity).padding(.vertical, 7)
        .background(Color.accentColor.opacity(marked ? 0.17 : 0.05), in: shape)
        .overlay(shape.strokeBorder(marked ? Color.primary : Color.secondary.opacity(0.5),
                                    lineWidth: marked ? 2.5 : 1))
    }

    @ViewBuilder private func trace(_ frame: HitTrial.Frame) -> some View {
        Text("Turn \(frame.turn)   ·   Target \(lesson.trial.target)   ·   Shot on \(lesson.trial.shot)")
            .font(.title3.bold().monospacedDigit())
        action("1   Imp Ring", frame.ring)
        action("2   One Shot", frame.timer)
        Text("Cell \(lesson.trial.target) during turn \(frame.turn)").font(.headline)
        HStack(spacing: 7) {
            ForEach(frame.states.indices, id: \.self) { i in
                let label = ["Before", "After ring", "End of turn"][i]
                tile(label, frame.states[i], marked: i == 2)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(label), \(frame.states[i])")
            }
        }
        Text("Ring queue · next to run first").font(.callout)
        HStack(spacing: 7) {
            if frame.queue.isEmpty {
                Text(frame.order).bold().frame(height: 48)
            }
            ForEach(frame.queue.indices, id: \.self) { i in
                tile(String(frame.queue[i]), frame.cells[i], marked: i == 0)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Position \(i + 1). Cell \(frame.queue[i]), \(frame.cells[i]).")
            }
        }
        HStack {
            Button("Start") { show(1) }.disabled(lesson.turn == 1)
            Button("Previous") { show(lesson.turn - 1) }.disabled(lesson.turn == 1)
            Button("Next") { show(lesson.turn + 1) }.disabled(lesson.turn == lesson.end)
            Button("Last") { show(lesson.end) }.disabled(lesson.turn == lesson.end)
        }
        Text("Compare the final contents of the target with the next instruction in the queue.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func show(_ turn: Int) {
        lesson.seek(turn)
        if let frame = lesson.frame { announceFeedback(frame.reading(target: lesson.trial.target)) }
    }
}
