import SwiftUI

/// Both sources are optional. Previewing or cancelling leaves all files and
/// the active session untouched. Applying a workspace requires confirmation.
public struct MigrationView: View {
    public static let windowID = "migration"
    private let session: BattleSession
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @State private var workspace: WorkspaceImport?
    @State private var warriors = RedcodeSelection()
    @State private var backups: [URL] = []
    @State private var reading = false
    @State private var confirming = false
    @State private var failure: String?
    @State private var completion: String?

    public init(session: BattleSession) { self.session = session }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let completion {
                Label("Import complete", systemImage: "checkmark.circle.fill")
                    .font(.title2.bold())
                    .foregroundStyle(.green)
                Text(completion).textSelection(.enabled)
                HStack {
                    Spacer()
                    Button("Done") {
                        if workspace == nil { openWindow(id: LibraryWindowID.id) }
                        close()
                    }.keyboardShortcut(.defaultAction)
                }
            } else {
                chooser
            }
        }
        .disabled(reading)
        .padding(22)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            if !session.workspaceRestoreAttempted { session.bootstrapWorkspace() }
            backups = session.workspace.backups
        }
        .onDisappear { clearSelection() }
        .confirmationDialog("Replace the current battle setup?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Back Up and Import") { commit() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can restore the previous setup from this window. The live timeline and match results will close.")
        }
    }

    @ViewBuilder private var chooser: some View {
        Text("Bring in earlier data").font(.title2.bold())
        Text("Choose either source or both. Core War copies your data into this app and leaves the originals in place.")
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Workspace", systemImage: "rectangle.split.3x1").font(.headline)
                    Spacer()
                    if workspace != nil { Button("Clear") { workspace = nil } }
                    Button("Choose JSON…") { chooseWorkspace() }
                }
                Text("In the file picker, press ⇧⌘G and paste this folder path. Choose workspace.json or workspace.recovery.json.")
                    .foregroundStyle(.secondary)
                Text("~/Library/Application Support/Core War").font(.body.monospaced()).textSelection(.enabled)
                if !backups.isEmpty {
                    Menu("Use a previous local setup") {
                        ForEach(backups, id: \.self) { url in
                            Button(backupTitle(url)) { selectBackup(url) }
                        }
                    }.fixedSize()
                }
                if let workspace {
                    Text("\(workspace.name) · \(workspace.warriorCount) \(workspace.warriorCount == 1 ? "slot" : "slots")").bold()
                    let missing = workspace.missingBindings(in: warriors)
                    if missing > 0 {
                        Text("Unlinked slots (\(missing)) keep their saved text. Select the matching warrior folder to reconnect them.")
                            .foregroundStyle(.secondary)
                    }
                }
            }.padding(8)
        }
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("My Warriors", systemImage: "folder").font(.headline)
                    Spacer()
                    if reading { ProgressView().controlSize(.small) }
                    if !warriors.files.isEmpty || !warriors.skipped.isEmpty {
                        Button("Clear") { warriors = RedcodeSelection() }
                    }
                    Button("Choose Folder…") { selectFolder() }
                }
                Text("Choose Documents/Core War. Only .red files directly inside the folder are copied. Different files with the same name get separate copies.")
                    .foregroundStyle(.secondary)
                if !warriors.files.isEmpty || !warriors.skipped.isEmpty {
                    Text("\(warriors.files.count) ready to copy" + warriors.skipReport)
                        .lineLimit(6).textSelection(.enabled)
                }
            }.padding(8)
        }
        if workspace != nil {
            Text("This replaces your current setup and clears battle history. A backup of the current setup and editor buffers will be available here.")
                .font(.callout)
        }
        if let failure { Text(failure).foregroundStyle(.primary).textSelection(.enabled) }
        HStack {
            Spacer()
            Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
            Button(workspace == nil ? "Copy Warriors" : "Import Setup…") {
                if workspace != nil { confirming = true } else { commit() }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(workspace == nil && warriors.files.isEmpty)
        }
    }

    private func chooseWorkspace() {
        do {
            guard let choice = try RedcodePanels.chooseWorkspace() else { return }
            workspace = choice
            failure = nil
        } catch {
            workspace = nil
            failure = error.localizedDescription
        }
    }

    private func selectFolder() {
        reading = true
        Task {
            defer { reading = false }
            do {
                guard let files = try await RedcodePanels.chooseWarriors(folder: true) else { return }
                warriors = files
                failure = files.files.isEmpty ? "No readable .red files in this folder." : nil
            } catch {
                warriors = RedcodeSelection()
                failure = error.localizedDescription
            }
        }
    }

    private func backupTitle(_ url: URL) -> String {
        let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let label = date?.formatted(date: .abbreviated, time: .standard) ?? url.lastPathComponent
        return url.lastPathComponent.hasSuffix("-conflict.json") ? "Conflicting copy · \(label)" : label
    }

    private func selectBackup(_ url: URL) {
        do {
            workspace = try WorkspaceImport(backup: url, from: session.workspace)
            failure = nil
        } catch {
            workspace = nil
            failure = error.localizedDescription
        }
    }

    private func commit() {
        do {
            let result = try session.migrate(workspace, warriors: warriors)
            let message = workspace == nil ? "" : "Workspace imported. Your previous setup is backed up.\n"
            completion = message + result.summary + warriors.skipReport
            backups = session.workspace.backups
            if workspace == nil { session.importedWarriorID = result.firstFile }
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    private func clearSelection() {
        workspace = nil
        warriors = RedcodeSelection()
        failure = nil
        completion = nil
    }

    private func close() {
        dismissWindow(id: Self.windowID)
    }
}
