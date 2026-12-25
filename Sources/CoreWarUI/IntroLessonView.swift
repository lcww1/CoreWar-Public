import SwiftUI
import CoreWarKit

private struct LessonKey: FocusedValueKey {
    typealias Value = IntroLesson
}

extension FocusedValues {
    var introLesson: IntroLesson? {
        get { self[LessonKey.self] }
        set { self[LessonKey.self] = newValue }
    }
}

public struct IntroLessonView: View {
    public static let windowID = "intro-lesson"
    @State private var lesson: IntroLesson
    @Environment(\.dismissWindow) private var dismissWindow
    @AccessibilityFocusState private var readingTitle: Bool
    @FocusState private var editing: Bool

    public init() { self.init(lesson: IntroLesson()) }

    init(lesson: IntroLesson) {
        _lesson = State(initialValue: lesson)
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "graduationcap.fill").font(.title).foregroundStyle(.tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dwarf vs Imp").font(.title2.bold())
                    Text("5 minutes  ·  Standard  ·  Random  ·  Seed 42").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Restart", systemImage: "arrow.counterclockwise") { lesson.restart() }
                Button("Close") { close() }
            }
            .padding(20)
            Divider()
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        progress
                        Text(lesson.page.title)
                            .font(.title.bold())
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityLabel("Step \(lesson.page.rawValue + 1) of \(IntroLesson.Page.allCases.count). \(lesson.page.title)")
                            .accessibilityFocused($readingTitle)
                            .task(id: lesson.isRunning) {
                                guard lesson.page != .edit, !lesson.isRunning else { return }
                                await Task.yield()
                                if !Task.isCancelled { readingTitle = true }
                            }
                        if let failure = lesson.failure {
                            Label(failure, systemImage: "exclamationmark.triangle")
                        } else if lesson.isRunning {
                            ProgressView("Recording the battle…", value: Double(lesson.session.viewedCycle),
                                         total: Double(lesson.session.config.maxCycles))
                        } else {
                            switch lesson.page {
                            case .copy: copyPage
                            case .pointer: pointerPage
                            case .loss: lossPage
                            case .edit: editPage
                            case .compare: comparePage
                            }
                        }
                    }
                    .font(.body)
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
                }
                .id(lesson.page)
                .frame(minWidth: 362, idealWidth: 390, maxWidth: 410)
                Divider()
                LessonBoard(session: lesson.session)
            }
        }
        .frame(minWidth: 800, minHeight: 540)
        .focusedSceneValue(\.introLesson, lesson)
        .onDisappear { lesson.restart() }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Step \(lesson.page.rawValue + 1) of \(IntroLesson.Page.allCases.count)")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            HStack(spacing: 5) {
                ForEach(IntroLesson.Page.allCases, id: \.rawValue) { page in
                    Capsule().fill(page.rawValue <= lesson.page.rawValue
                                   ? Color.accentColor : Color.secondary.opacity(0.25))
                        .frame(height: 4)
                }
            }
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var copyPage: some View {
        Text("Two programs share 8,000 cells arranged in a ring. Each cycle, Dwarf goes first and Imp goes second. Imp starts with one instruction at cell 4291.")
        snippet(Instruction(.mov, .i, .direct, 0, .direct, 1), meaning: "Copy this whole instruction one cell ahead.")
        Text("Where will Imp write on its first turn?").font(.headline)
        predictions
        if lesson.answered {
            Button("Follow Dwarf’s pointer") { lesson.followPointer() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        } else {
            Text("This practice battle keeps your own code and history separate.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var pointerPage: some View {
        Text("A DAT instruction kills any process that runs it. Dwarf uses its own DAT as both a bomb and a pointer.")
        snippet(Instruction(.mov, .i, .direct, 2, .bIndirect, 2), meaning: "Read the second number in cell 3416. Add it to 3416 to find the target.")
        Text("The first value was 4, so the bomb landed at 3420. Each loop adds 4 to the pointer.")
        Text("Where will the next bomb land?").font(.headline)
        predictions
        if lesson.answered {
            Button("Show me the deciding move") { Task { await lesson.runOriginal() } }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
    }

    private var predictions: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !lesson.answered {
                HStack {
                    ForEach(Array(lesson.answers.enumerated()), id: \.element) { index, address in
                        Button {
                            lesson.predict(address)
                            if let feedback = lesson.predictionFeedback {
                                announceFeedback(feedback + (lesson.answered ? " Press Return to continue." : ""))
                            }
                        } label: {
                            Text(String(address)).font(.body.monospacedDigit()).frame(maxWidth: .infinity)
                        }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
                        .accessibilityLabel("Predict cell \(address)")
                        .help("Press \(index + 1) to predict \(address)")
                    }
                }
                .controlSize(.large)
                Text("Press 1, 2 or 3 to choose.").font(.caption).foregroundStyle(.secondary)
            }
            if let feedback = lesson.predictionFeedback {
                Label(feedback,
                      systemImage: lesson.answered ? "checkmark.circle.fill" : "arrow.uturn.backward.circle")
                    .accessibilityRepresentation {
                        Text(feedback)
                            .accessibilityHint(lesson.answered ? "Press Return to continue." : "Try another prediction.")
                    }
            }
        }
    }

    @ViewBuilder private var lossPage: some View {
        Text("Dwarf wins at cycle 2617. Imp had already copied itself into cell 6908. Why was a bomb there when it arrived?")
        replay([.before, .plant, .kill])
        Text("The order of the turns matters. Imp writes first, then Dwarf replaces that copy just before Imp can run it.")
        Button("Change one digit") { lesson.edit() }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
    }

    @ViewBuilder private var editPage: some View {
        Text("Dwarf’s ADD sets the distance between bombs. Change the 4 to a 5. Keep the same starting cells and turn order.")
        HStack(spacing: 0) {
            Text("ADD.AB  #").accessibilityHidden(true)
            TextField("?", text: Bindable(lesson).digit)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .frame(width: 45)
                .focused($editing)
                .task {
                    // The page changes the identity of its scroll view. Wait for
                    // the new text field to join the window's key view loop.
                    await Task.yield()
                    if !Task.isCancelled { editing = true }
                }
                .onChange(of: lesson.digit) { old, new in
                    // A single keystroke should replace the initial digit even
                    // when the insertion point is beside it.
                    if old == "4" && (new == "45" || new == "54") { lesson.digit = "5" }
                }
                .onSubmit {
                    if lesson.digit == "5" {
                        Task { await lesson.runVariation() }
                    } else {
                        announceFeedback("Replace the digit with 5 to continue.")
                    }
                }
                .accessibilityLabel("Distance between bombs")
                .accessibilityHint("Replace 4 with 5 in Dwarf’s ADD instruction and press Return.")
            Text(", $3").accessibilityHidden(true)
        }
        .font(.title3.monospaced())
        .accessibilityElement(children: .contain)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
        if lesson.digit != "5" && lesson.digit != "4" {
            Label("Enter just the digit 5.", systemImage: "exclamationmark.triangle")
        }
        Text("Will Dwarf still catch Imp? Reload both programs and run to the end to test your prediction.")
        Button("Reload and run  ⌘R") { Task { await lesson.runVariation() } }
            .accessibilityLabel("Reload and run")
            .buttonStyle(.borderedProminent)
            .disabled(lesson.digit != "5")
            .keyboardShortcut("r")
        Text("The board still shows the original battle until you reload.")
            .font(.callout).foregroundStyle(.secondary)
    }

    @ViewBuilder private var comparePage: some View {
        Text("A tie at 80,000 cycles. Both warriors still have a live process. But whose code are they running?")
        replay([.takeover, .firstCopy, .bothCopy, .limit])
        Text("Imp replaced Dwarf’s first instruction. Dwarf survived by running Imp’s code. The score counts warriors with live processes.")
        DisclosureGroup("Why does one digit matter?") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Number the bombs from zero. Dwarf takes three turns per loop, so Imp’s next cell is 4292 + 3k when bomb k lands.")
                Text("With a stride of 4 the target is 3420 + 4k. The addresses meet at k = 872, on cycle 2617.")
                Text("With a stride of 5 the first target is 3421. A hit would need 2k ≡ 871 modulo 8000. An even number can’t equal an odd number, even after wrapping. Imp copies over older bombs as it goes.")
                Text("Try another seed in free play. Starting positions and turn order can change the result.")
            }
            .padding(.top, 6)
        }
        Button("Finish lesson") { close() }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
    }

    private func replay(_ moments: [IntroLesson.Moment]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Replay the evidence").font(.headline)
                Spacer()
                Text("Keys 1–\(moments.count)").font(.caption).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: moments.count == 3 ? 3 : 2)) {
                ForEach(Array(moments.enumerated()), id: \.element) { index, moment in
                    let selected = lesson.currentMoment == moment
                    Button {
                        lesson.show(moment)
                        announceFeedback(moment.explanation)
                    } label: {
                        HStack(spacing: 4) {
                            if selected { Image(systemName: "checkmark").font(.caption.bold()) }
                            Text(moment.rawValue)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
                    .accessibilityLabel("Jump to \(moment.rawValue)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .help("Press \(index + 1) to jump to \(moment.rawValue)")
                }
            }
            if let moment = lesson.currentMoment {
                Text(moment.explanation).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                if lesson.page == .loss {
                    Button("Step back one turn", systemImage: "backward.frame") {
                        lesson.stepBack()
                        if let turn = lesson.currentMoment {
                            announceFeedback(turn.explanation)
                        }
                    }
                    .keyboardShortcut(",", modifiers: .command)
                    .disabled(moment == .before)
                }
            }
        }
    }

    private func snippet(_ code: Instruction, meaning: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(code.description).font(.title3.monospaced().bold())
                .accessibilityLabel(code.spokenDescription)
            Text(meaning)
        }
        .accessibilityElement(children: .contain)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private func close() { dismissWindow(id: Self.windowID) }
}

private extension IntroLesson.Moment {
    var explanation: String {
        switch self {
        case .before: "Cycle 2616. Imp writes MOV to 6908. It will run that cell on its next turn."
        case .plant: "Cycle 2617. Dwarf goes first and writes DAT over the MOV at 6908."
        case .kill: "Cycle 2617. Imp executes DAT at 6908 and loses its only process."
        case .takeover: "Cycle 7121. Imp copies MOV onto Dwarf’s starting cell, 3413."
        case .firstCopy: "Cycle 7122. Dwarf executes MOV at 3413, copying it to 3414."
        case .bothCopy: "Cycle 7122. Imp executes the very same MOV at 3413. Both will move to 3414."
        case .limit: "After 80,000 cycles both processes are still alive. They are about to execute the same cell again."
        }
    }
}

private struct LessonBoard: View {
    let session: BattleSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ForEach(session.slots) { slot in
                    let pc = session.engine?.queues[slot.id].front
                    HStack(spacing: 6) {
                        Circle().fill(Palette.warrior(slot.id)).frame(width: 10, height: 10)
                        Text("W\(slot.id + 1) \(slot.displayName)").bold()
                        Text(verbatim: pc.map { "at \($0)" } ?? "out").monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                    if slot.id == 0 { Spacer() }
                }
            }
            .accessibilityElement(children: .contain)
            CoreGridView(session: session, interactive: false)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Group {
                if let result = session.engine?.outcome, result.reason == .cycleLimit {
                    Text("Time limit  ·  \(result.cycle) cycles completed  ·  Both warriors alive")
                } else if let record = session.lastRecord {
                    let name = session.slots[record.warrior].displayName
                    Text(verbatim: "Last move  ·  Cycle \(record.cycle)  ·  \(name) at \(record.pc)  ·  \(record.instruction.description)")
                        .accessibilityLabel("Last move. Cycle \(record.cycle). \(name) at \(record.pc). \(record.instruction.spokenDescription)")
                } else {
                    Text("Ready  ·  Dwarf moves first, then Imp.")
                }
            }
            .font(.callout.monospacedDigit().weight(.medium))
            Divider()
            Text("Nearby cells").font(.headline).accessibilityAddTraits(.isHeader)
            NearbyCells(session: session, isLesson: true)
        }
        .padding(20)
        .background(.background)
    }
}

/// Each lesson row is a separate keyboard and VoiceOver target. Looking up a
/// cell never changes the pinned evidence or moves the lesson playhead.
struct LessonCellButton<Row: View>: View {
    let session: BattleSession
    let address: Int
    let row: Row
    @State private var showingDetails = false

    var body: some View {
        Button { showingDetails = true } label: { row }
            .buttonStyle(.plain)
            .accessibilityLabel(session.cellSummary(address))
            .accessibilityAddTraits(session.inspectionAddress == address ? .isSelected : [])
            .help("Explain this instruction and who wrote it")
            .popover(isPresented: $showingDetails) {
                if let engine = session.engine, engine.core.indices.contains(address) {
                    let instruction = engine.core[address]
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Cell \(String(address))").font(.headline).accessibilityAddTraits(.isHeader)
                        Text(instruction.description).font(.body.monospaced())
                            .accessibilityLabel(instruction.spokenDescription)
                        Text(instruction.spokenDescription)
                            .foregroundStyle(.secondary).accessibilityHidden(true)
                        Text(session.lessonCellHistory(address))
                        Button("Done") { showingDetails = false }.keyboardShortcut(.cancelAction)
                    }
                    .frame(width: 280, alignment: .leading)
                    .padding(16)
                }
            }
    }
}
