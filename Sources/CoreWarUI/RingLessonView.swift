import SwiftUI

public struct RingLessonView: View {
    public static let windowID = "imp-ring"
    @State private var lesson = RingLesson()
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    public init() {}
    init(lesson: RingLesson) { _lesson = State(initialValue: lesson) }

    public var body: some View {
        CourseWindow(title: "How do three Imps form a ring?", number: 6, id: Self.windowID, lesson: lesson,
                     index: lesson.stage.rawValue, steps: RingLesson.Stage.allCases.count,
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
            Button("Next experiment · Can one hit stop all three Imps?") {
                openWindow(id: HitLessonView.windowID)
            }
            Button("Finish experiment") { dismissWindow(id: Self.windowID) }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 7) {
            Picker("Spacing", selection: Binding(get: { lesson.trial.spacing }, set: {
                lesson.configure(RingTrial(size: lesson.trial.size, spacing: $0))
            })) {
                ForEach(RingTrial.spacings, id: \.self) { Text(String($0)) }
            }.pickerStyle(.segmented)
            CourseNumberControl(title: "Core size", range: RingTrial.sizes,
                                value: Binding(get: { lesson.trial.size }, set: { size in
                lesson.configure(RingTrial(size: size, spacing: lesson.trial.spacing))
                announceFeedback("Core size \(size). Turn 6. Choose Short, Exact or Long.")
            }))
            if let previous = lesson.previous { Text("Previous · \(previous)").font(.callout.bold()) }
        }
    }

    @ViewBuilder private func trace(_ frame: RingTrial.Frame) -> some View {
        Text("Turn \(frame.turn)   ·   \(lesson.trial.size) cells   ·   Spacing \(lesson.trial.spacing)")
            .font(.title3.bold().monospacedDigit())
        RingDiagram(frame: frame, size: lesson.trial.size)
        Text(frame.effect).font(.headline).monospacedDigit()
        Text("Process queue · next to run first").font(.callout)
        HStack(spacing: 7) {
            if frame.queue.isEmpty {
                Text("Queue empty · all three Imps stopped").bold().frame(height: 48)
            }
            ForEach(frame.queue.indices, id: \.self) { index in
                let cell = frame.queue[index]
                let op = frame.cells[index]
                let shape = RoundedRectangle(cornerRadius: 7)
                VStack(spacing: 3) {
                    Text(String(cell)).font(.title3.bold().monospacedDigit())
                    Text(op).font(.headline.monospaced())
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6)
                .background(Color.accentColor.opacity(index == 0 ? 0.17 : 0.06), in: shape)
                .overlay(shape.strokeBorder(index == 0 ? Color.primary : Color.secondary.opacity(0.5),
                                            lineWidth: index == 0 ? 2.5 : 1))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Position \(index + 1). Cell \(cell), \(op).")
            }
        }
        HStack {
            Button("Start") { show(1) }.disabled(lesson.turn == 1)
            Button("Previous") { show(lesson.turn - 1) }.disabled(lesson.turn == 1)
            Button("Next") { show(lesson.turn + 1) }.disabled(lesson.turn == lesson.end)
            Button("Last") { show(lesson.end) }.disabled(lesson.turn == lesson.end)
        }
        Text("Count clockwise from the top. Thick marks show MOV, the arrow shows a copy and numbers mark waiting processes.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func show(_ turn: Int) {
        lesson.seek(turn)
        if let frame = lesson.frame { announceFeedback(frame.reading) }
    }
}

private struct RingDiagram: View {
    let frame: RingTrial.Frame
    let size: Int

    private func point(_ cell: Int, _ radius: CGFloat) -> CGPoint {
        let angle = 2 * Double.pi * Double(cell) / Double(size)
        return CGPoint(x: 125 + sin(angle) * radius, y: 95 - cos(angle) * radius)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for cell in 0..<size {
                    let marked = frame.moves.contains(cell)
                    var tick = Path()
                    tick.move(to: point(cell, marked ? 59 : 63))
                    tick.addLine(to: point(cell, 70))
                    context.stroke(tick, with: .color(marked ? .primary : .secondary), lineWidth: marked ? 4 : 1)
                }
                if let write = frame.write {
                    let from = point(frame.turn <= 2 ? 5 : frame.pc, 55), to = point(write, 55)
                    let angle = atan2(to.y - from.y, to.x - from.x)
                    var line = Path()
                    line.move(to: from)
                    line.addLine(to: to)
                    for offset in [-0.5, 0.5] {
                        line.move(to: to)
                        line.addLine(to: CGPoint(x: to.x - 10 * cos(angle + offset), y: to.y - 10 * sin(angle + offset)))
                    }
                    context.stroke(line, with: .color(.accentColor), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
                for cell in frame.queue {
                    let p = point(cell, 68)
                    let dot = Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10))
                    context.fill(dot, with: .color(.primary))
                }
            }
            ForEach(frame.queue, id: \.self) { cell in
                Text(String(cell)).font(.headline.monospacedDigit()).position(point(cell, 85))
            }
        }
        .frame(width: 250, height: 190)
        .accessibilityHidden(true) // The action, addresses and queue are also presented as text.
    }
}
