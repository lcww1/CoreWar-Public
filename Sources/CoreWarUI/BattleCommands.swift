/// Menu commands per ui-spec §13. Menu items carry ⌘-based equivalents so
/// they never fight the text editor; the bare keys (Space, `.`, `>`) live on
/// the focused core view itself.

import SwiftUI
import CoreWarKit

public struct BattleCommands: Commands {
    private let session: BattleSession
    @FocusedValue(\.introLesson) private var lesson
    @FocusedValue(\.courseLesson) private var course
    private var practicing: Bool { lesson != nil || course != nil }
    @Environment(\.openWindow) private var openWindow

    public init(session: BattleSession) {
        self.session = session
    }

    public var body: some Commands {
        // ⌘N authors a warrior, not a window: with the shared-session model,
        // extra battle windows are near-useless while "new warrior from
        // scratch" had no affordance at all. Window creation keeps ⌥⌘N.
        CommandGroup(replacing: .newItem) {
            Button("New Warrior") { session.addBlankWarrior() }
                .keyboardShortcut("n")
                .disabled(practicing || !session.canAddWarrior)
            Button("New Battle Window") { openWindow(id: "main") }
                .keyboardShortcut("n", modifiers: [.command, .option])
        }
        CommandGroup(after: .newItem) {
            Group {
                Divider()
                Button("Save Warrior to Library") {
                    _ = try? session.saveToLibrary(slot: session.selectedWarrior)
                }
                .keyboardShortcut("s")
                Button("Save Warrior As Copy") {
                    _ = try? session.saveToLibrary(slot: session.selectedWarrior, asCopy: true)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                Divider()
                Button("Import Redcode…") {
                    Task { await RedcodePanels.importFiles(into: session, openWindow: openWindow) }
                }
                .keyboardShortcut("o")
                Button("Export Warrior…") {
                    guard session.slots.indices.contains(session.selectedWarrior) else { return }
                    let slot = session.slots[session.selectedWarrior]
                    RedcodePanels.export(slot.source, suggestedName: slot.libraryFileURL?.lastPathComponent,
                                         library: session.userLibrary)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                if session.isContainerSession {
                    Button("Import Earlier Setup…") { openWindow(id: MigrationView.windowID) }
                }
                Divider()
                Menu("Recover Draft") {
                    if !session.canAddWarrior {
                        Text("Remove a warrior to free a slot.")
                    }
                    ForEach(Array(session.recoveredDrafts.enumerated()), id: \.offset) { index, draft in
                        let name = Assembler.scanMetadata(draft).name ?? "Untitled"
                        Button("\(index + 1). \(name)") { session.recoverDraft(at: index) }
                            .disabled(!session.canAddWarrior)
                    }
                }
                .disabled(session.recoveredDrafts.isEmpty)
            }
            .disabled(practicing)
        }

        // The system Help menu otherwise points at a Help Book that doesn't
        // exist ("Help isn't available"); route it to the Field Guide.
        CommandGroup(replacing: .help) {
            Button("Dwarf vs Imp — Five-Minute Lesson") { openWindow(id: IntroLessonView.windowID) }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Why does Dwarf miss?") { openWindow(id: DwarfLessonView.windowID) }
            Button("Can an Imp be everywhere at once?") { openWindow(id: ImpLessonView.windowID) }
            Button("How does Seeker find Mice?") { openWindow(id: SeekerLessonView.windowID) }
            Button("Why does Gemini drift?") { openWindow(id: GeminiLessonView.windowID) }
            Button("How does Fang trap an Imp?") { openWindow(id: FangLessonView.windowID) }
            Button("How do three Imps form a ring?") { openWindow(id: RingLessonView.windowID) }
            Button("Can one hit stop all three Imps?") { openWindow(id: HitLessonView.windowID) }
            Button("Can one bit win four rounds?") { openWindow(id: BitLessonView.windowID) }
            Button("Core War Help") {
                session.guideRequested = true
                openWindow(id: LibraryWindowID.id)
            }
            .keyboardShortcut("?", modifiers: .command)
        }

        CommandMenu("Battle") {
            Button("Library & Scenarios…") { openWindow(id: LibraryWindowID.id) }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Divider()
            // Keep shortcut registrations stable as the key window changes.
            // Removing the menu items while in the lesson can leave macOS
            // without their key equivalents until the menu is next opened.
            Group {
                Button("Go to Cell…") { session.requestCellAddress() }
                    .keyboardShortcut("g")
                    .disabled(session.engine == nil)
                Button("Previous Cell") { session.moveAndAnnounceCell(by: -1) }
                    .keyboardShortcut("[")
                    .disabled(session.engine == nil)
                Button("Next Cell") { session.moveAndAnnounceCell(by: 1) }
                    .keyboardShortcut("]")
                    .disabled(session.engine == nil)
                Button("Focus Battle Core") { session.playbackFocusRequest = .core }
                    .keyboardShortcut("b", modifiers: [.command, .option])
                Button("Focus Timeline") {
                    session.pause()
                    session.playbackFocusRequest = .timeline
                }
                .keyboardShortcut("t", modifiers: [.command, .option])
                .disabled(session.position == 0 && session.tip == 0)
                Divider()
                Button(session.isRunning ? "Pause" : "Run") { session.toggleRun() }
                    .keyboardShortcut("p")
                    .disabled(session.engine == nil || session.phase == .ended)
                Button("Step") { session.stepOnce() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!session.canStep)
                Button("Step Cycle") { session.stepCycle() }
                    .keyboardShortcut(".", modifiers: [.command, .shift])
                    .disabled(!session.canStep)
                Button("Run to End") { session.runToEnd() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(session.engine == nil || session.phase == .ended)
            }
            .disabled(practicing)
            Button("Step Back") {
                if let lesson { lesson.stepBack() }
                else { session.stepBack() }
            }
            .keyboardShortcut(",", modifiers: .command)
            .disabled(course != nil || (lesson.map { $0.page != .loss || $0.currentMoment == .before || $0.isRunning } ?? !session.canStepBack))
            Divider()
            Button(lesson == nil ? "Reset" : "Reload and Run") {
                if let lesson { Task { await lesson.runVariation() } }
                else { session.reset() }
            }
            .keyboardShortcut("r")
            .disabled(course != nil || (lesson.map { $0.page != .edit || $0.digit != "5" } ?? false))
            Button("Restart Lesson") { lesson?.restart(); course?.restart() }
                .disabled(!practicing)
            Group {
                Button("New Seed") { session.rollNewSeed() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Divider()
                // Warrior selection follows the Safari-tabs convention: two
                // always-valid cycle commands in the menu; direct ⌘1–⌘8 exist as
                // invisible window-scoped shortcuts (ContentView), like browser
                // tab numbers — no per-warrior menu rows to go stale.
                Button("Next Warrior") { session.selectNextWarrior() }
                    .keyboardShortcut("]", modifiers: [.command, .shift])
                Button("Previous Warrior") { session.selectPreviousWarrior() }
                    .keyboardShortcut("[", modifiers: [.command, .shift])
                Divider()
                Button("Clear All Watchpoints") { session.clearWatchpoints() }
                    .disabled(session.watchedCells.isEmpty)
                Divider()
                Button("Assembled View") { session.showAssembledView.toggle() }
                    .keyboardShortcut("a", modifiers: [.command, .option])
                Button("Ring View") { session.ringViewPreferred.toggle() }
                    .keyboardShortcut("r", modifiers: [.command, .option])
                Button("Battle Focus") { session.battleFocusMode.toggle() }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
            }
            .disabled(practicing)
        }
    }
}
