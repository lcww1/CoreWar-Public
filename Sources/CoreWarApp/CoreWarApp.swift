import AppKit
import SwiftUI
import CoreWarUI

@main
struct CoreWarApp: App {
    #if COREWAR_SANDBOX
    @State private var session = BattleSession(
        containerDirectory: WorkspaceStore.defaultFileURL.deletingLastPathComponent())
    #else
    @State private var session = BattleSession()
    #endif

    init() {
        // SwiftPM executables aren't app bundles; make macOS treat this as a
        // regular windowed app with menu bar and dock presence.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("Core War", id: "main") {
            ContentView(session: session)
                .onAppear {
                    NSApp.activate(ignoringOtherApps: true)
                }
        }
        .defaultSize(width: 1340, height: 860)
        .commands {
            BattleCommands(session: session)
            #if COREWAR_SANDBOX
            PrivacyCommands()
            #endif
        }

        Window("Why does Dwarf miss?", id: DwarfLessonView.windowID) {
            DwarfLessonView()
        }
        .defaultSize(width: 960, height: 670)

        Window("Can an Imp be everywhere at once?", id: ImpLessonView.windowID) {
            ImpLessonView()
        }
        .defaultSize(width: 960, height: 670)

        Window("How does Seeker find Mice?", id: SeekerLessonView.windowID) {
            SeekerLessonView()
        }
        .defaultSize(width: 960, height: 670)

        Window("Why does Gemini drift?", id: GeminiLessonView.windowID) {
            GeminiLessonView()
        }
        .defaultSize(width: 960, height: 670)

        Window("How does Fang trap an Imp?", id: FangLessonView.windowID) {
            FangLessonView()
        }
        .defaultSize(width: 960, height: 670)

        Window("How do three Imps form a ring?", id: RingLessonView.windowID) {
            RingLessonView()
        }
        .defaultSize(width: 960, height: 670)

        Window("Can one hit stop all three Imps?", id: HitLessonView.windowID) {
            HitLessonView()
        }
        .defaultSize(width: 960, height: 670)

        Window("Can one bit win four rounds?", id: BitLessonView.windowID) {
            BitLessonView()
        }
        .defaultSize(width: 960, height: 670)

        Window("Dwarf vs Imp", id: IntroLessonView.windowID) {
            IntroLessonView()
        }
        .defaultSize(width: 960, height: 640)

        #if COREWAR_SANDBOX
        Window("Privacy Policy", id: "privacy") {
            PrivacyView()
        }
        .defaultSize(width: 590, height: 620)

        Window("Import Earlier Setup", id: MigrationView.windowID) {
            MigrationView(session: session)
        }
        .windowResizability(.contentSize)
        #endif

        // The reference shelf (ui-spec v0.3): scenarios, curriculum,
        // templates, field guide. Single-instance, summoned on demand.
        Window("Core War Library", id: LibraryWindowID.id) {
            LibraryWindowView(session: session)
        }
        .defaultSize(width: 780, height: 540)
        .defaultPosition(.trailing)
    }
}

#if COREWAR_SANDBOX
private struct PrivacyCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .help) {
            Divider()
            Button("Privacy Policy") { openWindow(id: "privacy") }
        }
    }
}

/// This edition ships its own local privacy notice. No web view, external
/// scripts or network access are needed to read it.
private struct PrivacyView: View {
    private static let paragraphs: [String] = {
        guard let url = Bundle.main.url(forResource: "Privacy", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return ["Could not open the privacy policy. See MacApp/Privacy.md in the source tree."]
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n\n")
    }()

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Self.paragraphs, id: \.self) { paragraph in
                        if paragraph.hasPrefix("# ") {
                            Text(paragraph.dropFirst(2)).font(.title.bold()).accessibilityAddTraits(.isHeader)
                        } else if paragraph.hasPrefix("## ") {
                            Text(paragraph.dropFirst(3)).font(.headline).accessibilityAddTraits(.isHeader)
                        } else {
                            Text(verbatim: paragraph).lineSpacing(3)
                        }
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            Divider()
            HStack {
                Button("Show Data Folder") {
                    NSWorkspace.shared.activateFileViewerSelecting(
                        [WorkspaceStore.defaultFileURL.deletingLastPathComponent()])
                }
                Spacer()
                Text("Source edition").foregroundStyle(.secondary)
            }
            .padding()
        }
        .frame(minWidth: 410, minHeight: 320)
    }
}
#endif
