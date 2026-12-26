import SwiftUI

@MainActor protocol CourseLesson: AnyObject {
    func restart()
}

extension DwarfLesson: CourseLesson {}
extension ImpLesson: CourseLesson {}

private struct CourseKey: FocusedValueKey {
    typealias Value = any CourseLesson
}

extension FocusedValues {
    var courseLesson: (any CourseLesson)? {
        get { self[CourseKey.self] }
        set { self[CourseKey.self] = newValue }
    }
}

/// Common navigation, keyboard controls and VoiceOver focus for the course windows.
struct CourseWindow<Question: View, Diagram: View, Finish: View>: View {
    let title: String
    let number: Int
    let id: String
    let lesson: any CourseLesson
    let index: Int
    let steps: Int
    let heading: String
    let answered: Bool
    let back: () -> Void
    let advance: () -> Void
    @ViewBuilder let question: () -> Question
    @ViewBuilder let diagram: () -> Diagram
    @ViewBuilder let finish: () -> Finish
    @Environment(\.dismissWindow) private var dismissWindow
    @AccessibilityFocusState private var readingTitle: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "graduationcap.fill").font(.title).foregroundStyle(.tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(title).font(.title2.bold())
                    Text("Computing course  ·  10 minutes  ·  Experiment \(number)")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Restart", systemImage: "arrow.counterclockwise") { lesson.restart() }
                Button("Close") { dismissWindow(id: id) }
            }.padding(18)
            Divider()
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        let progress = "Step \(index + 1) of \(steps)"
                        Text(progress).font(.headline).foregroundStyle(.secondary)
                        ProgressView(value: Double(index + 1),
                                     total: Double(steps)).accessibilityHidden(true)
                        Text(heading).font(.title.bold())
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityLabel("\(progress). \(heading)")
                            .accessibilityFocused($readingTitle)
                            .task {
                                await Task.yield()
                                if !Task.isCancelled { readingTitle = true }
                            }
                        question()
                    }
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                }
                .id(index)
                .frame(minWidth: 380, idealWidth: 416, maxWidth: 470)
                Divider()
                ScrollView {
                    VStack(spacing: 9) {
                        diagram()
                    }.frame(maxWidth: .infinity).padding(14)
                }.id(index)
            }
            Divider()
            HStack {
                Button("Back") { back() }.disabled(index == 0)
                Spacer()
                if index == steps - 1 {
                    finish()
                } else {
                    Button("Continue") { advance() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!answered)
                }
            }.padding(16)
        }
        .frame(minWidth: 810, minHeight: 590)
        .focusedSceneValue(\.courseLesson, lesson)
        .onDisappear { lesson.restart() }
    }
}

struct CoursePredictions: View {
    let prompt: String
    let options: [String]
    let feedback: String?
    let answered: Bool
    var running = false
    let predict: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(prompt, systemImage: "cursorarrow.click").font(.headline)
            Text(options.count == 3 ? "Choose an answer or press 1, 2 or 3." : "Choose an answer or press 1 or 2.")
            HStack {
                ForEach(Array(options.enumerated()), id: \.offset) { index, value in
                    let key = String(index + 1)
                    Button {
                        predict(index)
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
                    .disabled(running)
                }
            }
            if running {
                ProgressView("Running the Standard battle…").controlSize(.small)
            } else if let message = feedback {
                Label(message, systemImage: answered ? "checkmark.circle" : "arrow.uturn.backward")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Keep number shortcuts available while changing a trial. A native popup can
/// still be tracking its menu when the next prediction key arrives.
struct CourseNumberControl: View {
    let title: String
    let range: ClosedRange<Int>
    @Binding var value: Int

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
            Button { value = max(range.lowerBound, value - 1) } label: {
                Image(systemName: "minus")
            }
            .keyboardShortcut("[", modifiers: [])
            .disabled(value <= range.lowerBound)
            .accessibilityLabel("Decrease \(title.lowercased())")
            .help("Decrease \(title.lowercased())  [")
            Text(String(value)).bold().monospacedDigit().frame(minWidth: 25)
                .accessibilityLabel("\(title) \(value)")
            Button { value = min(range.upperBound, value + 1) } label: {
                Image(systemName: "plus")
            }
            .keyboardShortcut("]", modifiers: [])
            .disabled(value >= range.upperBound)
            .accessibilityLabel("Increase \(title.lowercased())")
            .help("Increase \(title.lowercased())  ]")
            Text("Keys [ and ]").font(.callout).foregroundStyle(.secondary)
        }
    }
}
