import Foundation

/// A validated import preview. Reading a file does not modify the active
/// session. External paths are identifiers only, never file access grants.
struct WorkspaceImport {
    let name: String
    private let snapshot: WorkspaceSnapshot
    private let isBackup: Bool
    var warriorCount: Int { snapshot.slots.count }

    @MainActor
    init(url: URL) throws {
        guard url.pathExtension.lowercased() == "json" else {
            throw TransferError("Select a Core War workspace JSON file.")
        }
        snapshot = try WorkspaceStore.decode(RedcodeSelection.read(url, limit: 32 * 1_048_576))
        name = url.lastPathComponent
        isBackup = false
    }

    @MainActor
    init(backup: URL, from store: WorkspaceStore) throws {
        let info = try backup.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard store.backups.contains(backup), info.isRegularFile == true, info.isSymbolicLink == false else {
            throw TransferError("This backup is no longer available.")
        }
        snapshot = try WorkspaceStore.decode(RedcodeSelection.read(backup))
        name = "Local backup"
        isBackup = true
    }

    func missingBindings(in selection: RedcodeSelection) -> Int {
        guard !isBackup else { return 0 }
        let paths = Set(selection.files.map { UserLibrary.importKey($0.path) })
        return snapshot.slots.compactMap(\.libraryFilePath).filter {
            !paths.contains(UserLibrary.importKey($0))
        }.count
    }

    @MainActor
    func prepare(_ copies: UserLibrary.ImportResult, library: UserLibrary) throws -> WorkspaceSnapshot {
        var incoming = snapshot
        for index in incoming.slots.indices {
            var slot = incoming.slots[index]
            defer { incoming.slots[index] = slot }
            guard let path = slot.libraryFilePath else {
                slot.savedSource = nil
                continue
            }
            if isBackup, library.contains(URL(fileURLWithPath: path)) {
                // A displaced workspace may predate edits to its library file.
                slot.matchedFileOnSave = false
                continue
            }
            guard let destination = copies.destinations[UserLibrary.importKey(path)] else {
                slot.libraryFilePath = nil
                slot.savedSource = nil
                slot.matchedFileOnSave = false
                continue
            }
            slot.libraryFilePath = destination.path
            let disk = try RedcodeSelection.source(at: destination)
            if slot.matchedFileOnSave {
                // Finder may have changed the old file since its last use.
                // Keep the embedded text as a recoverable draft in that case.
                if !slot.source.utf8.elementsEqual(disk.utf8) {
                    incoming.keepDraft(slot.source)
                }
                slot.source = disk
                slot.savedSource = disk
            } else if slot.source.utf8.elementsEqual(disk.utf8) {
                slot.savedSource = disk
                slot.matchedFileOnSave = true
            }
            // A dirty buffer retains its last known baseline. For older
            // workspaces without one, Save As Copy avoids a blind overwrite.
        }
        return incoming
    }
}

private extension WorkspaceSnapshot {
    mutating func keepDraft(_ source: String) {
        if recoveredDrafts?.contains(where: { $0.utf8.elementsEqual(source.utf8) }) != true {
            recoveredDrafts = (recoveredDrafts ?? []) + [source]
        }
    }
}

extension BattleSession {
    @discardableResult
    func migrate(_ preview: WorkspaceImport?, warriors: RedcodeSelection) throws -> UserLibrary.ImportResult {
        guard isContainerSession, workspaceRestoreAttempted else {
            throw TransferError("Open the sandboxed battle window before migrating.")
        }
        guard preview != nil || !warriors.files.isEmpty else {
            throw TransferError("Choose a workspace or a folder containing .red files.")
        }
        var next: WorkspaceSnapshot?
        let copies = try workspace.withMigration { install in
            try userLibrary.importWarriors(warriors) { copies in
                guard let preview else { return }
                var incoming = try preview.prepare(copies, library: userLibrary)
                let current = workspaceSnapshot()
                for draft in recoveredDrafts { incoming.keepDraft(draft) }
                for (slot, saved) in zip(slots, current.slots)
                    where !saved.matchedFileOnSave && (slot.hasUnsavedChanges || slot.libraryFileURL != nil) {
                    incoming.keepDraft(slot.source)
                }
                try install(incoming, current)
                next = incoming
            }
        }
        if let next { apply(next) }
        return copies
    }
}
