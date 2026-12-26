import SwiftUI

public struct BitLessonView: View {
    public static let windowID = "one-bit"
    @State private var lesson = BitLesson()
    @Environment(\.dismissWindow) private var dismissWindow

    public init() {}
    init(lesson: BitLesson) { _lesson = State(initialValue: lesson) }

    public var body: some View {
        CourseWindow(title: "Can one bit win four rounds?", number: 8, id: Self.windowID, lesson: lesson,
                     index: lesson.stage.rawValue, steps: BitLesson.Stage.allCases.count,
                     heading: lesson.stage.title, answered: lesson.answered,
                     back: lesson.back, advance: lesson.advance) {
            Text(lesson.stage.text)
            if lesson.stage == .lab { settings }
            if lesson.rounds != nil {
                CoursePredictions(prompt: lesson.stage.prompt, options: lesson.stage.options,
                                  feedback: lesson.feedback, answered: lesson.answered) { index in
                    lesson.predict(index)
                    if let feedback = lesson.feedback {
                        let more = lesson.answered && lesson.stage != .lab ? " Press Return to continue." : ""
                        announceFeedback(feedback + more)
                    }
                }
            } else {
                Label("Could not run this match. Restart the experiment.", systemImage: "exclamationmark.triangle")
            }
        } diagram: {
            if let rounds = lesson.rounds { scoreboard(rounds) }
        } finish: {
            Button("Finish experiment") { dismissWindow(id: Self.windowID) }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Rule", selection: Binding(get: { lesson.trial.rule }, set: { rule in
                var trial = lesson.trial
                trial.rule = rule
                lesson.configure(trial)
            })) {
                ForEach(BitTrial.Rule.allCases, id: \.self) { Text($0.rawValue) }
            }.pickerStyle(.segmented)
            Picker("Target", selection: Binding(get: { lesson.trial.target }, set: { target in
                var trial = lesson.trial
                trial.target = target
                lesson.configure(trial)
            })) {
                ForEach(BitTrial.targets, id: \.self) { Text(String($0)) }
            }.pickerStyle(.segmented)
            CourseNumberControl(title: "Base turn", range: BitTrial.bases,
                                value: Binding(get: { lesson.trial.base }, set: { base in
                var trial = lesson.trial
                trial.base = base
                lesson.configure(trial)
                announceFeedback("Base turn \(base). Predict the number of wins.")
            }))
            if let previous = lesson.previous {
                Text("Previous · \(previous)").font(.callout.bold())
            }
        }
    }

    private func row(_ values: [String]) -> some View {
        HStack(spacing: 4) {
            ForEach(values.indices, id: \.self) { column in
                Text(values[column]).frame(minWidth: [48, 62, 24, 36, 31, 47][column], maxWidth: .infinity)
            }
        }.padding(.horizontal, 5)
    }

    @ViewBuilder private func scoreboard(_ rounds: [BitTrial.Round]) -> some View {
        VStack(spacing: 7) {
            Text("\(lesson.trial.rule.rawValue)   ·   Target \(lesson.trial.target)   ·   Base turn \(lesson.trial.base)")
                .font(.title3.bold().monospacedDigit())
            row(["Round", "First", "In", "Shot", "Out", "Result"])
                .font(.callout.bold()).accessibilityHidden(true)
            ForEach(rounds, id: \.number) { round in
                let shown = round.number <= lesson.number
                let selected = round.number == lesson.number
                let data = shown ? [String(round.bit), String(round.shot), String(round.saved), round.result]
                                 : ["·", "·", "·", "·"]
                row([String(round.number), round.first] + data)
                    .monospacedDigit()
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 5)
                        .fill(Color.accentColor.opacity(selected ? 0.17 : 0.04)))
                    .overlay(RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(selected ? Color.primary : Color.clear, lineWidth: 2))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(shown ? round.summary : "Round \(round.number). \(round.first) first. Pending.")
            }
            Text("In and Out show the bit before and after each round.")
                .font(.callout).foregroundStyle(.secondary)
        }
        if let round = lesson.current {
            VStack(alignment: .leading, spacing: 5) {
                Text("Round \(round.number)  ·  Cell \(lesson.trial.target) in order").bold()
                ForEach(round.events, id: \.self) { event in Text(event).monospacedDigit() }
                Text(round.ending).bold()
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
            .accessibilityElement(children: .combine)
            HStack {
                Button("Start") { show(1) }.disabled(lesson.number == 1)
                Button("Previous") { show(lesson.number - 1) }.disabled(lesson.number == 1)
                Button("Next") { show(lesson.number + 1) }.disabled(lesson.number == lesson.end)
                Button("Last") { show(lesson.end) }.disabled(lesson.number == lesson.end)
            }
        } else {
            VStack(alignment: .leading, spacing: 7) {
                Text("Where is the gap?").bold()
                Text("Ring first   ·   Fire on the copy turn, after MOV.")
                Text("One Bit first   ·   Fire on the read turn, before Ring.")
                Text("Predict to reveal all four rounds.").bold()
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private func show(_ number: Int) {
        lesson.seek(number)
        if let round = lesson.current {
            announceFeedback(round.summary + " " + round.events.joined(separator: ". ") + ". " + round.ending)
        }
    }
}
