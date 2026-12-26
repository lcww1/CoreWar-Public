import SwiftUI

public struct SeekerLessonView: View {
    public static let windowID = "seeker-scan"
    @State private var lesson = SeekerLesson()
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    public init() {}
    init(lesson: SeekerLesson) { _lesson = State(initialValue: lesson) }

    public var body: some View {
        CourseWindow(title: "How does Seeker find Mice?", number: 3, id: Self.windowID, lesson: lesson,
                     index: lesson.stage.rawValue, steps: SeekerLesson.Stage.allCases.count,
                     heading: lesson.stage.title, answered: lesson.answered,
                     back: lesson.back, advance: lesson.advance) {
            Text(lesson.stage.text)
            if lesson.stage == .lab { settings }
            if lesson.replay != nil {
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
            if let replay = lesson.replay { trace(replay) }
        } finish: {
            Button("Next experiment · Why does Gemini drift?") {
                openWindow(id: GeminiLessonView.windowID)
            }
            Button("Finish experiment") { dismissWindow(id: Self.windowID) }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Stride", selection: Binding(get: { lesson.trial.stride }, set: {
                lesson.configure(SeekerTrial(stride: $0, base: lesson.trial.base))
            })) {
                ForEach(SeekerTrial.strides, id: \.self) { Text(String($0)) }
            }.pickerStyle(.segmented)
            Picker("Load Mice at", selection: Binding(get: { lesson.trial.base }, set: {
                lesson.configure(SeekerTrial(stride: lesson.trial.stride, base: $0))
            })) {
                ForEach(SeekerTrial.bases, id: \.self) { Text(String($0)) }
            }
            if let previous = lesson.previous { Text("Previous · \(previous)").font(.callout.bold()) }
        }
    }

    @ViewBuilder private func trace(_ replay: SeekerTrial.Replay) -> some View {
        let load = replay.base...(replay.base + 13)
        let window = lesson.window
        let visited = replay.checks.prefix(lesson.position).filter { window.contains($0.cell) }
        let selected = lesson.check?.cell ?? 12
        Text("Stride \(replay.stride)   ·   Mice loaded at \(load.lowerBound)–\(load.upperBound)")
            .font(.headline.monospacedDigit())
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 8), spacing: 5) {
            ForEach(window, id: \.self) { cell in
                let read = visited.first { $0.cell == cell }
                let marker = read == nil ? "" : read?.b == 0 ? "·" : "!"
                let shape = RoundedRectangle(cornerRadius: 6)
                Text("\(cell)\(marker)").underline(load.contains(cell)).font(.body.bold().monospacedDigit())
                    .frame(maxWidth: .infinity, minHeight: 31)
                    .background(Color.accentColor.opacity(load.contains(cell) ? 0.17 : 0.04), in: shape)
                    .overlay(shape.strokeBorder(cell == selected ? Color.primary : Color.secondary.opacity(0.5),
                                                lineWidth: cell == selected ? 2.5 : 1))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cells \(window.lowerBound) to \(window.upperBound). Checks in view. " + visited.map {
            "Cell \($0.cell) \($0.b == 0 ? "skipped" : "flagged")"
        }.joined(separator: ", "))
        Text("Underlined = Mice at load   · = skip   ! = flag").font(.callout)
        if let read = lesson.check {
            Text("Check \(lesson.position)   ·   Turn \(read.turn)   ·   Cell \(read.cell)").font(.headline)
            Text("\(read.opcode)     B = \(read.b)").font(.title2.bold().monospaced())
            Text(read.action)
        } else {
            Text("Before turn 1").font(.headline)
            Text("Pointer = 12").font(.title2.bold().monospaced())
            Text("The outline shows the pointer’s initial value.")
        }
        HStack {
            Button("Start") { show(0) }.disabled(lesson.position == 0)
            Button("Previous") { show(lesson.position - 1) }.disabled(lesson.position == 0)
            Button("Next") { show(lesson.position + 1) }.disabled(lesson.position == lesson.end)
            Button("Last") { show(lesson.end) }.disabled(lesson.position == lesson.end)
        }
        if lesson.stage == .lab && lesson.choice != nil {
            Text("\(replay.firstFlag) · \(replay.checks.count) checks in all").font(.headline)
        }
        Text("Cells \(window.lowerBound)–\(window.upperBound) of 800. Each reading shows the cell as Seeker saw it.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func show(_ position: Int) {
        lesson.seek(position)
        if let read = lesson.check {
            announceFeedback("Turn \(read.turn), cell \(read.cell), \(read.opcode), B equals \(read.b). \(read.action)")
        } else { announceFeedback("Before turn 1. Pointer 12.") }
    }
}
