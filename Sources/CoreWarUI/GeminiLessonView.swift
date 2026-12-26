import SwiftUI

public struct GeminiLessonView: View {
    public static let windowID = "gemini-drift"
    @State private var lesson = GeminiLesson()
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    public init() {}
    init(lesson: GeminiLesson) { _lesson = State(initialValue: lesson) }

    public var body: some View {
        CourseWindow(title: "Why does Gemini drift?", number: 4, id: Self.windowID, lesson: lesson,
                     index: lesson.stage.rawValue, steps: GeminiLesson.Stage.allCases.count,
                     heading: lesson.stage.title, answered: lesson.answered,
                     back: lesson.back, advance: lesson.advance) {
            Text(lesson.stage.text)
            if lesson.stage == .lab { settings }
            if lesson.frame != nil {
                CoursePredictions(prompt: lesson.stage.prompt, options: lesson.options,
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
            Button("Next experiment · How does Fang trap an Imp?") {
                openWindow(id: FangLessonView.windowID)
            }
            Button("Finish experiment") { dismissWindow(id: Self.windowID) }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 7) {
            Picker("Rule", selection: Binding(get: { lesson.trial.plan }, set: {
                lesson.configure(GeminiTrial(plan: $0, goal: lesson.trial.goal))
            })) {
                ForEach(GeminiTrial.Plan.allCases, id: \.self) { Text($0.rawValue) }
            }.pickerStyle(.segmented)
            Text(lesson.trial.plan.hint).font(.callout)
            Picker("Hop", selection: Binding(get: { lesson.trial.goal }, set: {
                lesson.configure(GeminiTrial(plan: lesson.trial.plan, goal: $0))
            })) {
                ForEach(GeminiTrial.hops, id: \.self) { Text(String($0)) }
            }
            if let previous = lesson.previous { Text("Previous · \(previous)").font(.callout.bold()) }
        }
    }

    @ViewBuilder private func trace(_ frame: GeminiTrial.Frame) -> some View {
        Text("\(lesson.trial.plan.rawValue)   ·   Hop \(frame.hop)   ·   Turn \(frame.turn)")
            .font(.title3.bold().monospacedDigit())
        Text("Copying from").font(.headline)
        row(base: frame.origin, pointer: frame.pointer, count: 9)
        Label("New copy   ·   \(frame.copied) of 9 cells written", systemImage: "arrow.down")
            .font(.headline)
        row(base: frame.base, pointer: frame.stored, count: frame.copied, landing: frame.landing)
        Text(frame.note).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.center)
            .frame(minHeight: 36)
        HStack {
            Button("Start") { show(0) }.disabled(lesson.position == 0)
            Button("Previous") { show(lesson.position - 1) }.disabled(lesson.position == 0)
            Button("Next") { show(lesson.position + 1) }.disabled(lesson.position == lesson.end)
            Button("Last") { show(lesson.end) }.disabled(lesson.position == lesson.end)
        }
        if lesson.stage == .lab, lesson.choice != nil, let replay = lesson.replay {
            Text("Jump path · \(replay.path)").font(.callout.bold().monospacedDigit())
                .fixedSize(horizontal: false, vertical: true)
        }
        Text("Key turns only. Each row shows the first three cells. B is the number in the destination pointer. An outline marks the landing.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func row(base: Int?, pointer: Int?, count: Int, landing: Int? = nil) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { index in
                let name = ["Source", "Destination", "Entry"][index]
                let address = base.map { String($0 + index) } ?? "?"
                let marked = landing != nil && base.map({ $0 + index }) == landing
                let value = index >= count ? "—" : index == 2 ? "MOV" : "DAT"
                let detail = index == 1 && pointer != nil ? "B = \(pointer ?? 0)" : ""
                let shape = RoundedRectangle(cornerRadius: 7)
                VStack(spacing: 3) {
                    Text(name).font(.caption.bold())
                    Text(address).font(.title3.bold().monospacedDigit())
                    Text(value).font(.body.monospaced())
                    Text(detail.isEmpty ? " " : detail).font(.callout.bold().monospacedDigit())
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6)
                .background(Color.accentColor.opacity(index == 1 ? 0.18 : 0.04), in: shape)
                .overlay(shape.strokeBorder(marked ? Color.primary : Color.secondary.opacity(0.5),
                                            lineWidth: marked ? 3 : 1))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(name), cell \(address). \(index >= count ? "Not copied" : value). \(detail) \(marked ? "Jump target" : "")")
            }
        }
    }

    private func show(_ position: Int) {
        lesson.seek(position)
        if let frame = lesson.frame { announceFeedback("Hop \(frame.hop), turn \(frame.turn). \(frame.note)") }
    }
}
