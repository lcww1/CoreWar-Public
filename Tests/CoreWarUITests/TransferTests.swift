import Foundation
import Testing
@testable import CoreWarUI
import CoreWarKit

@MainActor
@Suite struct TransferTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var oldFolder: URL { root.appendingPathComponent("Originals") }
    private var oldWorkspace: URL { root.appendingPathComponent("workspace.json") }
    private var container: URL { root.appendingPathComponent("Container") }
    private func legacy() -> BattleSession {
        let session = BattleSession(userLibrary: UserLibrary(folder: oldFolder),
                                    workspace: WorkspaceStore(fileURL: oldWorkspace))
        session.bootstrapWorkspace()
        return session
    }

    private func target() -> BattleSession {
        let session = BattleSession(containerDirectory: container)
        session.bootstrapWorkspace()
        return session
    }

    private func write(_ name: String, _ source: String) throws -> URL {
        try FileManager.default.createDirectory(at: oldFolder, withIntermediateDirectories: true)
        let url = oldFolder.appendingPathComponent(name)
        try Data(source.utf8).write(to: url)
        return url
    }

    private func clean() { try? FileManager.default.removeItem(at: root) }

    @Test func sourceRoundTripPreservesBytesAndDoesNotReplaceAnOpenWarrior() throws {
        defer { clean() }
        let session = target()
        let text = ";name 日本語 🐭\r\n;unfinished\r\nMOV\r\n"
        let original = try write("Draft.RED", text)
        let imported = try session.userLibrary.importWarriors(.readFiles([original]))
        let copy = try #require(imported.created.first)
        #expect(copy.deletingLastPathComponent().path == session.userLibrary.folder.path)
        #expect(session.userLibrary.entries.first?.source == text)
        #expect(session.slots[0].source == Scenarios.dwarfSource)
        session.loadSource(text, intoSlot: 0, from: copy)
        #expect(session.loadError != nil)
        session.slots[0].source += "; changed, still unfinished"
        let buffer = session.slots[0].source
        let exported = root.appendingPathComponent("export.red")
        try RedcodeSelection.export(buffer, to: exported)
        #expect(try Data(contentsOf: exported) == Data(buffer.utf8))
        #expect(session.slots[0].libraryFileURL == copy)
        #expect(session.slots[0].hasUnsavedChanges)
        #expect(try Data(contentsOf: copy) == Data(text.utf8))
        #expect(try Data(contentsOf: original) == Data(text.utf8))
        #expect(throws: TransferError.self) { try RedcodeSelection.export("MOV", to: self.oldWorkspace) }
    }

    @Test func folderFiltersAndReportsUnsafeFiles() throws {
        defer { clean() }
        let original = try write("OK.red", "JMP 0")
        _ = try write(".hidden.red", "DAT 0,0")
        _ = try write("extra.txt", "MOV 0,1")
        _ = try write("nul.red", "DAT\0")
        try Data([0xff, 0xfe]).write(to: oldFolder.appendingPathComponent("binary.red"))
        try Data(repeating: 1, count: 1_048_577).write(to: oldFolder.appendingPathComponent("big.red"))
        try FileManager.default.createSymbolicLink(
            at: oldFolder.appendingPathComponent("link.red"), withDestinationURL: original)
        let nested = oldFolder.appendingPathComponent("Nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
        try Data("NOP 0".utf8).write(to: nested.appendingPathComponent("nested.red"))
        let selection = try RedcodeSelection.folder(oldFolder)
        #expect(selection.files.map(\.name) == ["OK.red"])
        #expect(selection.skipped.count == 4)
        #expect(throws: TransferError.self) {
            try RedcodeSelection.export("MOV", to: self.oldFolder.appendingPathComponent("link.red"))
        }
        #expect(try Data(contentsOf: original) == Data("JMP 0".utf8))
    }

    @Test func cachedFileInformationCannotAuthoriseFollowingAReplacementLink() throws {
        defer { clean() }
        let original = try write("Selected.red", "JMP 0")
        let other = try write("Other.red", "JMP 1")
        let manager = FileManager.default
        let listed = try manager.contentsOfDirectory(
            at: oldFolder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        let cached = try #require(listed.first { $0.lastPathComponent == original.lastPathComponent })
        try manager.removeItem(at: original)
        try manager.createSymbolicLink(at: original, withDestinationURL: other)

        let selected = try RedcodeSelection.readFiles([cached])
        #expect(selected.files.isEmpty)
        #expect(selected.skipped.count == 1)
        #expect(throws: (any Error).self) { try RedcodeSelection.source(at: cached) }
        #expect(throws: TransferError.self) { try RedcodeSelection.export("JMP 2", to: cached) }
        #expect(try Data(contentsOf: other) == Data("JMP 1".utf8))
        #expect(try manager.destinationOfSymbolicLink(atPath: original.path) == other.path)
    }

    @Test func longestValidFilenameCanBeImportedBesideAConflictingCopy() throws {
        defer { clean() }
        let name = String(repeating: "a", count: 251) + ".red"
        let original = try write(name, "JMP 1")
        let library = target().userLibrary
        try FileManager.default.createDirectory(at: library.folder, withIntermediateDirectories: true)
        let existing = library.folder.appendingPathComponent(name)
        try Data("JMP 0".utf8).write(to: existing)
        let selection = try RedcodeSelection.readFiles([original])
        let first = try library.importWarriors(selection)
        let copy = try #require(first.created.first)
        #expect(copy.lastPathComponent.hasSuffix("-2.red"))
        #expect(copy.lastPathComponent.utf8.count <= 255)
        #expect(try Data(contentsOf: existing) == Data("JMP 0".utf8))
        #expect(try Data(contentsOf: copy) == Data("JMP 1".utf8))
        #expect(try library.importWarriors(selection).reusedCount == 1)
    }

    @Test func migrationCopiesAndRelinksWithoutOverwritingEitherLibrary() throws {
        defer { clean() }
        let old = legacy()
        old.slots[0].source = ";name Timer\nJMP 0"
        let file = try old.saveToLibrary(slot: 0)
        old.seed = 99
        old.toggleWatch(5)
        old.slots[0].source = ";name Timer\nMOV"
        old.loadBattle()
        let bytes = try Data(contentsOf: oldWorkspace)
        let session = target()
        session.slots[0].source = ";name Timer\nDAT 0,0"
        let local = try session.saveToLibrary(slot: 0)
        let draft = ";name Pending\nSPL 0"
        session.slots[0].source = draft  // pending debounce
        let preview = try WorkspaceImport(url: oldWorkspace)
        let selection = try RedcodeSelection.folder(oldFolder)
        #expect(preview.missingBindings(in: selection) == 0)
        #expect(session.workspace.backups.isEmpty)
        let result = try session.migrate(preview, warriors: selection)
        let copy = try #require(result.created.first)
        #expect(copy.lastPathComponent == "Timer-2.red")
        #expect(session.slots[0].source == old.slots[0].source)
        #expect(session.slots[0].hasUnsavedChanges)
        #expect(session.slots[0].libraryFileURL == copy)
        #expect(session.watchedCells == [5])
        #expect(session.phase == .setup)
        #expect(session.recoveredDrafts.contains(draft))
        #expect(session.workspace.backups.count == 1)
        let restored = target()
        #expect(restored.slots[0].source == old.slots[0].source)
        #expect(restored.slots[0].libraryFileURL?.path == copy.path)
        #expect(restored.seed == 99)
        #expect(restored.watchedCells == [5])
        #expect(restored.provenance(of: 5) == nil)
        let saved = try restored.saveToLibrary(slot: 0)
        #expect(saved.url.standardizedFileURL == copy.standardizedFileURL)
        #expect(try Data(contentsOf: copy) == Data(old.slots[0].source.utf8))
        #expect(try Data(contentsOf: file.url) == Data(file.source.utf8))
        #expect(try Data(contentsOf: oldWorkspace) == bytes)
        #expect(try Data(contentsOf: local.url) == Data(local.source.utf8))
        let backup = try #require(restored.workspace.backups.first)
        let back = try WorkspaceImport(backup: backup, from: restored.workspace)
        try restored.migrate(back, warriors: RedcodeSelection())
        #expect(restored.slots[0].source == draft)
        #expect(restored.slots[0].libraryFileURL?.path == local.url.path)
        #expect(restored.slots[0].hasUnsavedChanges)
        #expect(restored.workspace.backups.count == 2)
    }

    @Test func repeatedFolderImportsReuseIdenticalCopiesAndLeaveBattleRunning() throws {
        defer { clean() }
        _ = try write("imp.RED", "JMP 0")
        let session = target()
        session.slots[0].source = ";name Imp\nMOV 0, 1"
        let local = try session.saveToLibrary(slot: 0)
        session.stepOnce()
        let engine = session.engine
        let files = try RedcodeSelection.folder(oldFolder)
        let first = try session.migrate(nil, warriors: files)
        let second = try session.migrate(nil, warriors: files)
        #expect(first.created.count == 1)
        #expect(second.reusedCount == 1)
        #expect(second.created.isEmpty)
        #expect(first.firstFile == second.firstFile)
        #expect(session.userLibrary.entries.count == 2)
        #expect(session.workspace.backups.isEmpty)
        #expect(session.engine == engine)
        #expect(session.position == 1)
        #expect(try Data(contentsOf: local.url) == Data(local.source.utf8))
    }

    @Test func foreignPathsNeverRelinkByBasenameOrReadFromJSON() throws {
        defer { clean() }
        let old = legacy()
        let file = try old.saveToLibrary(slot: 0)
        let outside = root.appendingPathComponent(file.id)
        try Data("unrelated".utf8).write(to: outside)
        var snapshot = old.workspaceSnapshot()
        snapshot.slots[0].libraryFilePath = outside.path
        try JSONEncoder().encode(snapshot).write(to: oldWorkspace)
        let session = target()
        let preview = try WorkspaceImport(url: oldWorkspace)
        let selection = try RedcodeSelection.folder(oldFolder)
        #expect(preview.missingBindings(in: selection) == 1)
        try session.migrate(preview, warriors: selection)
        #expect(session.slots[0].source == file.source)
        #expect(session.slots[0].libraryFileURL == nil)
        let new = try session.saveToLibrary(slot: 0)
        #expect(new.url.path != outside.path)
        #expect(try Data(contentsOf: outside) == Data("unrelated".utf8))
    }

    @Test func changedLegacyFilePreservesEmbeddedCopyAsDraft() throws {
        defer { clean() }
        let old = legacy()
        let entry = try old.saveToLibrary(slot: 0)
        let new = ";name Changed\nJMP 0"
        try Data(new.utf8).write(to: entry.url)
        let session = target()
        try session.migrate(WorkspaceImport(url: oldWorkspace), warriors: .folder(oldFolder))
        #expect(session.slots[0].source == new)
        #expect(!session.slots[0].hasUnsavedChanges)
        #expect(session.recoveredDrafts.contains(entry.source))
        #expect(session.slots[0].libraryFileURL?.path != entry.url.path)
    }

    @Test func invalidWorkspacesAndFailedBackupsLeaveBothSidesIntact() throws {
        defer { clean() }
        let old = legacy()
        let legacyFile = try old.saveToLibrary(slot: 1)
        let preview = try WorkspaceImport(url: oldWorkspace)
        let session = target()
        let before = try Data(contentsOf: session.workspace.fileURL)
        for text in ["bad", #"{"version":999}"#] {
            try Data(text.utf8).write(to: oldWorkspace)
            #expect(throws: (any Error).self) { try WorkspaceImport(url: self.oldWorkspace) }
            #expect(try Data(contentsOf: oldWorkspace) == Data(text.utf8))
        }
        try Data("blocked".utf8).write(to: container.appendingPathComponent("Backups"))
        let selection = try RedcodeSelection.folder(oldFolder)
        #expect(throws: (any Error).self) { try session.migrate(preview, warriors: selection) }
        #expect(try Data(contentsOf: session.workspace.fileURL) == before)
        #expect(try FileManager.default.contentsOfDirectory(atPath: session.userLibrary.folder.path).isEmpty)
        #expect(try Data(contentsOf: legacyFile.url) == Data(legacyFile.source.utf8))
        #expect(session.slots[0].source == Scenarios.dwarfSource)
    }

    @Test func byteOrderMarkIsKeptOnDiskAndIgnoredDuringAssembly() throws {
        defer { clean() }
        let source = "\u{feff};redcode-84\r\n;name Book\r\nCMP 1, 2\r\n"
        let file = try write("Book.red", source)
        let session = target()
        try session.migrate(nil, warriors: .readFiles([file]))
        let entry = try #require(session.userLibrary.entries.first)
        let assembled = try Assembler.assembleOrThrow(entry.source, config: .standard)
        #expect(assembled.code[0].opcode == .sne)
        #expect(assembled.sourceLines == [3])
        session.loadSource(entry.source, intoSlot: 0, from: entry.url)
        let restored = target()
        #expect(restored.slots[0].source.utf8.elementsEqual(source.utf8))
        #expect(!restored.slots[0].hasUnsavedChanges)
        try restored.saveToLibrary(slot: 0)
        #expect(try Data(contentsOf: entry.url) == Data(source.utf8))
        let copy = root.appendingPathComponent("book-copy.red")
        try RedcodeSelection.export(entry.source, to: copy)
        #expect(try Data(contentsOf: copy) == Data(source.utf8))
    }

    @Test func workspaceAloneLeavesExternalFilesDetachedAndDraftsEditable() throws {
        defer { clean() }
        let old = legacy()
        old.slots[0].source = ";name Saved\nJMP 0"
        let file = try old.saveToLibrary(slot: 0)
        let session = target()
        let preview = try WorkspaceImport(url: oldWorkspace)
        try session.migrate(preview, warriors: RedcodeSelection())
        #expect(session.slots[0].libraryFileURL == nil)
        #expect(session.slots[0].source == file.source)
        #expect(session.slots[0].hasUnsavedChanges)
        session.slots[0].source = "JMP 2"
        let fresh = try session.saveToLibrary(slot: 0)
        #expect(fresh.url != file.url)
        #expect(try Data(contentsOf: file.url) == Data(file.source.utf8))
    }

    @Test func legacyWorkspaceWithoutSavedSourceRetainsConflictingEdit() throws {
        defer { clean() }
        let old = legacy()
        let entry = try old.saveToLibrary(slot: 0)
        var snapshot = old.workspaceSnapshot()
        snapshot.slots[0].savedSource = nil
        snapshot.slots[0].matchedFileOnSave = false
        snapshot.slots[0].source = ";name Changed\nMOV 0,1"
        try JSONEncoder().encode(snapshot).write(to: oldWorkspace)
        let session = target()
        try session.migrate(WorkspaceImport(url: oldWorkspace), warriors: .folder(oldFolder))
        #expect(session.slots[0].source == snapshot.slots[0].source)
        #expect(throws: UserLibrary.SaveError.self) { try session.saveToLibrary(slot: 0) }
        let copy = try session.saveToLibrary(slot: 0, asCopy: true)
        #expect(copy.source == snapshot.slots[0].source)
        #expect(session.userLibrary.entries.count == 2)
        #expect(try Data(contentsOf: entry.url) == Data(entry.source.utf8))
    }

    @Test func localWorkspaceChangedSinceLaunchAbortsAndRollsBackCopies() throws {
        defer { clean() }
        let old = legacy()
        try old.saveToLibrary(slot: 0)
        let session = target()
        let surprise = Data(#"{"version":999}"#.utf8)
        try surprise.write(to: session.workspace.fileURL)
        let selection = try RedcodeSelection.folder(oldFolder)
        let preview = try WorkspaceImport(url: oldWorkspace)
        #expect(throws: (any Error).self) { try session.migrate(preview, warriors: selection) }
        session.slots[0].source = "MOV"
        session.saveWorkspace()
        #expect(session.workspace.activeFileURL == nil)
        #expect(try Data(contentsOf: session.workspace.fileURL) == surprise)
        #expect(try FileManager.default.contentsOfDirectory(atPath: session.userLibrary.folder.path).isEmpty)
    }
}
