import AppKit
import CoreWarKit
import SwiftUI
import UniformTypeIdentifiers

/// Grants from the system panels last only through the read or write. All
/// subsequent saves use the private library. No external bookmark is needed.
@MainActor
enum RedcodePanels {
    private static var redcode: UTType { UTType(filenameExtension: "red") ?? .plainText }

    static func chooseWorkspace() throws -> WorkspaceImport? {
        let panel = NSOpenPanel()
        panel.message = "Choose workspace.json or workspace.recovery.json. Press ⇧⌘G to go to ~/Library/Application Support/Core War."
        panel.prompt = "Preview"
        panel.allowedContentTypes = [.json]
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        defer { url.stopAccessingSecurityScopedResource() }
        return try WorkspaceImport(url: url)
    }

    static func chooseWarriors(folder: Bool) async throws -> RedcodeSelection? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = folder
        panel.canChooseFiles = !folder
        panel.allowsMultipleSelection = !folder
        panel.resolvesAliases = false
        if !folder { panel.allowedContentTypes = [redcode] }
        panel.message = folder
            ? "Choose the folder containing your earlier .red files, usually Documents/Core War."
            : "Copy .red files into My Warriors. Your current battle stays open."
        panel.prompt = folder ? "Preview" : "Import"
        guard panel.runModal() == .OK else { return nil }
        let urls = panel.urls
        defer { for url in urls { url.stopAccessingSecurityScopedResource() } }
        guard let first = urls.first else { return nil }
        return try await Task.detached(priority: .userInitiated) {
            try folder ? RedcodeSelection.folder(first) : RedcodeSelection.readFiles(urls)
        }.value
    }

    static func importFiles(into session: BattleSession, openWindow: OpenWindowAction) async {
        do {
            guard let selection = try await chooseWarriors(folder: false) else { return }
            let result = try session.userLibrary.importWarriors(selection)
            if let first = result.firstFile {
                session.importedWarriorID = first
                openWindow(id: LibraryWindowID.id)
            }
            if !selection.skipped.isEmpty || selection.files.count > 1 || result.reusedCount > 0 {
                let alert = NSAlert()
                alert.messageText = "Redcode import"
                alert.informativeText = result.summary + selection.skipReport
                alert.runModal()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    static func export(_ source: String, suggestedName: String?, library: UserLibrary) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [redcode]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = suggestedName
            ?? UserLibrary.slug(for: Assembler.scanMetadata(source).name) + ".red"
        panel.prompt = "Export"
        panel.message = "Export a copy of the source as UTF-8 Redcode."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        defer { url.stopAccessingSecurityScopedResource() }
        do {
            guard !library.contains(url) else {
                throw TransferError("Choose a destination outside My Warriors. Use Save Warrior to Library to update a library file.")
            }
            try RedcodeSelection.export(source, to: url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

extension UserLibrary.ImportResult {
    var summary: String {
        "\(created.count) copied · \(reusedCount) already in My Warriors"
    }
}

extension RedcodeSelection {
    var skipReport: String {
        guard !skipped.isEmpty else { return "" }
        let others = skipped.count > 4 ? "\n… and \(skipped.count - 4) more" : ""
        return "\n\n\(skipped.count) skipped\n" + skipped.prefix(4).joined(separator: "\n") + others
    }
}
