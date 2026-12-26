import SwiftUI

private struct DwarfLessonKey: FocusedValueKey {
    typealias Value = DwarfLesson
}

extension FocusedValues {
    var dwarfLesson: DwarfLesson? {
        get { self[DwarfLessonKey.self] }
        set { self[DwarfLessonKey.self] = newValue }
    }
}

public struct DwarfLessonView: View {
    public static let windowID = "dwarf-miss"
    @State private var lesson = DwarfLesson()
    @Environment(\.dismissWindow) private var dismissWindow
    @AccessibilityFocusState private var readingTitle: Bool

    public init() {}
    init(lesson: DwarfLesson) { _lesson = State(initialValue: lesson) }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "graduationcap.fill").font(.title).foregroundStyle(.tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text("Why does Dwarf miss?").font(.title2.bold())
                    Text("Computing course  ·  10 minutes  ·  Experiment 1")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Restart", systemImage: "arrow.counterclockwise") { lesson.restart() }
                Button("Close") { close() }
            }.padding(18)
            Divider()
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        let progress = "Step \(lesson.stage.rawValue + 1) of \(DwarfLesson.Stage.allCases.count)"
                        Text(progress).font(.headline).foregroundStyle(.secondary)
                        ProgressView(value: Double(lesson.stage.rawValue + 1),
                                     total: Double(DwarfLesson.Stage.allCases.count)).accessibilityHidden(true)
                        Text(lesson.stage.title).font(.title.bold())
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityLabel("\(progress). \(lesson.stage.title)")
                            .accessibilityFocused($readingTitle)
                            .task {
                                await Task.yield()
                                if !Task.isCancelled { readingTitle = true }
                            }
                        Text(lesson.stage.text)
                        if lesson.stage == .lab { settings }
                        predictions
                        if lesson.stage == .lab {
                            Text("Can you find a win and a tie with the same stride? Explain which starting gaps allow a hit.")
                        }
                    }
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(22)
                }
                .id(lesson.stage)
                .frame(minWidth: 380, idealWidth: 416, maxWidth: 470)
                Divider()
                ScrollView {
                    VStack(spacing: 9) {
                        if lesson.stage == .ring || lesson.stage == .pattern { ringPanel }
                        else { racePanel }
                    }.frame(maxWidth: .infinity).padding(14)
                }.id(lesson.stage)
            }
            Divider()
            HStack {
                Button("Back") { lesson.back() }.disabled(lesson.stage == .ring)
                Spacer()
                if lesson.stage == .lab {
                    Button("Finish experiment") { close() }.disabled(lesson.running)
                } else {
                    Button("Continue") { lesson.advance() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!lesson.answered)
                }
            }.padding(16)
        }
        .frame(minWidth: 810, minHeight: 590)
        .focusedSceneValue(\.dwarfLesson, lesson)
        .onChange(of: lesson.result) { _, message in if let message { announceFeedback(message) } }
        .onDisappear { lesson.restart() }
    }

    private var predictions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(lesson.stage.prompt, systemImage: "cursorarrow.click").font(.headline)
            Text(lesson.stage.choices.count == 3 ? "Choose an answer or press 1, 2 or 3." : "Choose an answer or press 1 or 2.")
            HStack {
                ForEach(Array(lesson.stage.choices.enumerated()), id: \.offset) { index, value in
                    let key = String(index + 1)
                    Button {
                        lesson.predict(index)
                        if let feedback = lesson.feedback {
                            announceFeedback(feedback + (lesson.answered ? " Press Return to continue." : ""))
                        }
                    } label: {
                        HStack {
                            Text(key).font(.caption.bold()).frame(width: 16, height: 18)
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder())
                            Text(value).font(.title3.bold().monospacedDigit())
                        }.frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(KeyEquivalent(Character(key)), modifiers: [])
                    .accessibilityLabel("Choose \(value)")
                    .accessibilityHint("Press \(key)")
                    .disabled(lesson.running)
                }
            }
            if lesson.running {
                ProgressView("Running the Standard battle…").controlSize(.small)
            } else if let message = lesson.feedback {
                Label(message, systemImage: lesson.answered ? "checkmark.circle" : "arrow.uturn.backward")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
    }

    private var settings: some View {
        VStack(alignment: .leading) {
            if let previous = lesson.previousTrial {
                Text("Previous trial · stride \(previous.stride.rawValue) · Imp \(String(previous.start)) · \(previous.hits ? "Dwarf won" : "tie")")
                    .font(.callout.bold()).fixedSize(horizontal: false, vertical: true)
            }
            Picker("Stride", selection: Binding(get: { lesson.race.stride }, set: {
                lesson.configure(DwarfRace($0, start: lesson.race.start))
            })) {
                ForEach(DwarfRace.Stride.allCases, id: \.self) { Text(String($0.rawValue)) }
            }.pickerStyle(.segmented)
            Picker("Imp starts at", selection: Binding(get: { lesson.race.start }, set: {
                lesson.configure(DwarfRace(lesson.race.stride, start: $0))
            })) {
                ForEach(DwarfRace.starts, id: \.self) { Text(String($0)) }
            }
        }
    }

    @ViewBuilder private var ringPanel: some View {
        let path = lesson.ring.path(through: lesson.mark)
        let sequence = path.map(String.init).joined(separator: " → ")
        Text("20-cell model").font(.headline)
        if lesson.stage == .pattern {
            Stepper("Stride \(lesson.ring.stride)", value: Binding(
                get: { lesson.ring.stride }, set: { lesson.changeStride($0); showMark(lesson.ring.count) }), in: 1...10)
        }
        MarkingDiagram(path: path, stride: lesson.ring.stride)
            .frame(width: 260, height: 260)
        Text(sequence).monospacedDigit().multilineTextAlignment(.center)
            .accessibilityLabel("Marks in order. " + path.map(String.init).joined(separator: ", "))
        HStack {
            Button("Undo mark") { showMark(lesson.mark - 1) }.disabled(lesson.mark == 0)
            Button("Next mark") { showMark(lesson.mark + 1) }.disabled(lesson.mark == lesson.ring.count)
            Button("Complete loop") { showMark(lesson.ring.count) }.disabled(lesson.mark == lesson.ring.count)
        }
        if lesson.mark == lesson.ring.count {
            Text("Back at 0 · \(lesson.ring.count) distinct cells").font(.headline)
            if lesson.stage == .pattern {
                Text("GCD of 20 and \(lesson.ring.stride) = \(lesson.ring.divisor).   20 ÷ \(lesson.ring.divisor) = \(lesson.ring.count).")
            }
        }
    }

    @ViewBuilder private var racePanel: some View {
        let race = lesson.race
        let selected = lesson.selectedDrop
        let first = min(max(0, selected - 1), race.crossing - 2)
        let drop = race.drop(selected)
        Text("8,000 cells · Dwarf moves first").font(.headline)
        Text("ADD.AB  #\(race.stride.rawValue), $3").font(.title2.monospaced().bold())
        Text("Dwarf 3413   ·   Pointer 3416   ·   Imp \(String(race.start))")
        Divider()
        Text("Drop \(selected) · Cycle \(String(drop.cycle))").font(.headline)
        HStack {
            address("Dwarf writes", drop.target, "pencil")
            address("Imp will run", drop.imp, "arrow.right")
        }
        Text("Gap = \(String(drop.imp)) − \(String(drop.target)) = \(drop.gap)").monospacedDigit()
        Grid(horizontalSpacing: 18, verticalSpacing: 7) {
            GridRow {
                Text("Drop"); Text("Dwarf"); Text("Imp"); Text("Gap")
            }.font(.headline)
            ForEach(first...(first + 2), id: \.self) { i in
                let row = race.drop(i)
                GridRow {
                    Text((i == selected ? "▸ " : "") + String(i))
                    Text(String(row.target)); Text(String(row.imp)); Text(String(row.gap))
                }.fontWeight(i == selected ? .bold : .regular)
                 .accessibilityElement(children: .ignore)
                 .accessibilityLabel("Drop \(i). Dwarf \(row.target). Imp \(row.imp). Gap \(row.gap).")
            }
        }.monospacedDigit().padding(12)
         .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
        HStack {
            Button("First") { showDrop(0) }.disabled(selected == 0)
            Button("Previous") { showDrop(selected - 1) }.disabled(selected == 0)
            Button("Next") { showDrop(selected + 1) }.disabled(selected == race.crossing)
            Button("Closest pass") { showDrop(race.crossing) }.disabled(selected == race.crossing)
        }
        if lesson.stage == .lab {
            Text("A meeting requires the starting gap to be divisible by the GCD of 8,000 and (stride − 3). For these starts, any meeting comes before Imp reaches Dwarf.")
        } else {
            Text("Count drops from 0. Imp runs the cell Dwarf must hit on that turn. A negative gap means Dwarf has gone past it.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func address(_ name: String, _ value: Int, _ icon: String) -> some View {
        VStack(spacing: 8) {
            Label(name, systemImage: icon)
            Text(String(value)).font(.largeTitle.bold().monospacedDigit())
        }.padding(12).frame(maxWidth: .infinity)
         .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
         .accessibilityElement(children: .combine)
    }

    private func showMark(_ index: Int) {
        lesson.moveMark(to: index)
        let path = lesson.ring.path(through: lesson.mark)
        let message = lesson.mark == lesson.ring.count
            ? "Back at zero. \(lesson.ring.count) distinct cells."
            : "Marked \(path.last ?? 0). \(path.count) distinct cells."
        announceFeedback(message)
    }

    private func showDrop(_ index: Int) {
        lesson.moveDrop(to: index)
        let row = lesson.race.drop(lesson.selectedDrop)
        announceFeedback("Drop \(row.k). Dwarf \(row.target). Imp \(row.imp). Gap \(row.gap).")
    }

    private func close() { dismissWindow(id: Self.windowID) }
}

private struct MarkingDiagram: View {
    let path: [Int]
    let stride: Int

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let radius = side / 2 - 20
            let points = (0..<MarkingRing.size).map { i in
                let angle = Double(i) * 2 * .pi / Double(MarkingRing.size)
                return CGPoint(x: side / 2 + sin(angle) * radius, y: side / 2 - cos(angle) * radius)
            }
            ZStack {
                Circle().strokeBorder(.secondary.opacity(0.4), lineWidth: 1).padding(20)
                Path { line in line.addLines(path.map { points[$0] }) }
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                Text("Stride \(stride)").font(.headline).padding(8)
                    .background(.background, in: RoundedRectangle(cornerRadius: 6))
                ForEach(0..<MarkingRing.size, id: \.self) { index in
                    let marked = path.contains(index)
                    Text(String(index)).font(.body.monospacedDigit().weight(marked ? .bold : .regular))
                        .frame(width: 28, height: 28)
                        .background(marked ? Color.accentColor.opacity(0.24) : Color.clear, in: Circle())
                        .background(.background, in: Circle())
                        .overlay(Circle().strokeBorder(marked ? Color.primary : Color.secondary, lineWidth: marked ? 2 : 1))
                        .overlay(Circle().inset(by: -3).strokeBorder(Color.primary, lineWidth: path.last == index ? 2 : 0))
                        .position(points[index])
                }
            }.frame(width: side, height: side)
        }.accessibilityHidden(true)
    }
}
