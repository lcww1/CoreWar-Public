import Testing
import Foundation
@testable import CoreWarUI
@testable import CoreWarKit

/// The user library is the app's first persistence; these tests pin the
/// file-naming, collision, provenance, and safety rules from the plan.
@MainActor
@Suite struct UserLibraryTests {

    private func tempFolder(create: Bool = true) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("corewar-userlib-\(UUID().uuidString)", isDirectory: true)
        if create {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    private func quickConfig() -> BattleConfig {
        BattleConfig(coreSize: 800, maxCycles: 30, maxProcesses: 800,
                     maxLength: 100, minSeparation: 20)
    }

    private func freshSession(folder: URL) -> BattleSession {
        let session = BattleSession(userLibrary: UserLibrary(folder: folder))
        session.config = quickConfig()
        return session
    }

    @Test func saveConfirmationFollowsTheSavedBuffer() throws {
        let folder = try tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let session = freshSession(folder: folder)
        let entry = try session.saveToLibrary(slot: 0)
        #expect(session.savedFilename(for: 0) == entry.id)
        #expect(session.savedFilename(for: 1) == nil)
        session.slots[0].source += "; edited"
        #expect(session.savedFilename(for: 0) == nil)
        let copy = try session.saveToLibrary(slot: 0, asCopy: true)
        #expect(copy.id != entry.id)
        #expect(session.savedFilename(for: 0) == copy.id)
        session.loadSource("jmp 0", intoSlot: 0)
        #expect(session.savedFilename(for: 0) == nil)
    }

    // MARK: - Pure library

    @Test func saveCreatesFileNamedAfterWarrior() throws {
        let folder = try tempFolder()
        let library = UserLibrary(folder: folder)
        let entry = try library.save(source: ";name Little Bomber\nJMP $0\n")
        #expect(entry.id == "Little Bomber.red")
        #expect(entry.name == "Little Bomber")
        #expect(FileManager.default.fileExists(atPath: entry.url.path))
        #expect(library.entries.count == 1)
    }

    @Test func namelessSourcesBecomeUntitledWithSuffixes() throws {
        let folder = try tempFolder()
        let library = UserLibrary(folder: folder)
        let first = try library.save(source: "JMP $0\n")
        // Bare `;name ` scans as "" and must read as absent too.
        let second = try library.save(source: ";name \nJMP $0\n")
        #expect(first.id == "untitled.red")
        #expect(second.id == "untitled-2.red")
        // Display name falls back to the filename stem.
        #expect(first.name == "untitled")
        #expect(second.name == "untitled-2")
    }

    @Test func collisionSuffixesAreCaseInsensitive() throws {
        let folder = try tempFolder()
        try Data(";name other\nDAT #0\n".utf8)
            .write(to: folder.appendingPathComponent("imp.red"))
        let library = UserLibrary(folder: folder)
        let entry = try library.save(source: ";name Imp\nMOV.I $0, $1\n")
        #expect(entry.id == "Imp-2.red")
    }

    @Test func resaveToExistingURLUpdatesInPlace() throws {
        let folder = try tempFolder()
        let library = UserLibrary(folder: folder)
        let first = try library.save(source: ";name Mine\nJMP $0\n")
        let second = try library.save(source: ";name Mine\nJMP $1\n", to: first.url)
        #expect(second.url == first.url)
        #expect(library.entries.count == 1)
        #expect(try String(contentsOf: first.url, encoding: .utf8).contains("JMP $1"))
    }

    /// Filename identity, not name identity: a `;name` change on re-save
    /// must not fork a second file.
    @Test func renamingWarriorKeepsItsFile() throws {
        let folder = try tempFolder()
        let library = UserLibrary(folder: folder)
        let first = try library.save(source: ";name Alpha\nJMP $0\n")
        let renamed = try library.save(source: ";name Beta\nJMP $0\n", to: first.url)
        #expect(renamed.id == first.id)
        #expect(renamed.name == "Beta")
        #expect(library.entries.count == 1)
    }

    @Test func hostileNamesCannotEscapeTheFolder() throws {
        let folder = try tempFolder()
        let library = UserLibrary(folder: folder)
        for hostile in ["../../evil", "a/b:c", ".hidden", "...", ". .shadow", "a/\u{301}b",
                        String(repeating: "🐁", count: 64)] {
            let entry = try library.save(source: ";name \(hostile)\nJMP $0\n")
            library.refresh()
            #expect(library.entries.contains { $0.id == entry.id })
            #expect(!entry.id.contains("/"))
            #expect(!entry.id.hasPrefix("."))
            #expect(entry.url.deletingLastPathComponent().standardizedFileURL.path
                == folder.standardizedFileURL.path)
            #expect(FileManager.default.fileExists(atPath: entry.url.path))
        }
    }

    @Test func slugRules() {
        #expect(UserLibrary.slug(for: nil) == "untitled")
        #expect(UserLibrary.slug(for: "   ") == "untitled")
        #expect(UserLibrary.slug(for: "a  lot   of \t gaps") == "a lot of gaps")
        #expect(UserLibrary.slug(for: "a/b:c") == "a-b-c")
        #expect(UserLibrary.slug(for: String(repeating: "x", count: 100)).count == 64)
    }

    @Test func trashRemovesFromListing() throws {
        let folder = try tempFolder()
        let library = UserLibrary(folder: folder)
        let entry = try library.save(source: ";name Doomed\nJMP $0\n")
        library.trash(entry)
        #expect(library.entries.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: entry.url.path))
    }

    @Test func replacementDuringSaveKeepsBothWarriors() throws {
        let folder = try tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = UserLibrary(folder: folder)
        let original = try library.save(source: ";name Existing\nJMP 0")
        let expected = try Data(contentsOf: original.url)
        // Another writer saves after the baseline check but before replacement.
        try Data("JMP 1".utf8).write(to: original.url, options: .atomic)
        try library.replace(Data("JMP 2".utf8), at: original.url, expecting: expected)
        library.refresh()
        #expect(try Data(contentsOf: original.url) == Data("JMP 2".utf8))
        #expect(Set(library.entries.map(\.source)) == ["JMP 1", "JMP 2"])
        let conflict = try #require(library.entries.first { $0.source == "JMP 1" })
        #expect(library.lastError?.contains(conflict.id) == true)
        try library.save(source: "JMP 2", to: original.url)
        #expect(library.lastError == nil)
    }

    @Test func trashRefusesAReplacementSinceTheLastRefresh() throws {
        let folder = try tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = UserLibrary(folder: folder)
        let original = try library.save(source: ";name Existing\nJMP 0")
        try Data("JMP 1".utf8).write(to: original.url, options: .atomic)
        library.trash(original)
        #expect(library.lastError != nil)
        #expect(library.entries.first?.source == "JMP 1")
        #expect(try Data(contentsOf: original.url) == Data("JMP 1".utf8))
    }

    @Test func cannotSaveInvisibleBinaryTextOverAReadableWarrior() throws {
        let folder = try tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = UserLibrary(folder: folder)
        let original = try library.save(source: ";name Existing\nJMP 0")
        #expect(throws: (any Error).self) { try library.save(source: "JMP 0\0", to: original.url) }
        #expect(try Data(contentsOf: original.url) == Data(original.source.utf8))
        #expect(library.entries.map(\.id) == [original.id])
    }

    @Test func refreshListsExternalFilesAndSkipsJunk() throws {
        let folder = try tempFolder()
        try Data(";name External\nJMP $0\n".utf8)
            .write(to: folder.appendingPathComponent("外部.red"))
        try Data([0xFF, 0xFE, 0x00])  // not UTF-8
            .write(to: folder.appendingPathComponent("binary.red"))
        try Data("not redcode".utf8)
            .write(to: folder.appendingPathComponent("notes.txt"))
        try Data(";name Hidden\n".utf8)
            .write(to: folder.appendingPathComponent(".hidden.red"))
        try FileManager.default.createDirectory(
            at: folder.appendingPathComponent("sub", isDirectory: true),
            withIntermediateDirectories: true)
        try Data(";name Nested\nJMP $0\n".utf8)
            .write(to: folder.appendingPathComponent("sub/nested.red"))

        let library = UserLibrary(folder: folder)
        library.refresh()
        #expect(library.entries.map(\.name) == ["External"])
        // Case-insensitive extension matching.
        try Data(";name Upper\nJMP $0\n".utf8)
            .write(to: folder.appendingPathComponent("upper.RED"))
        library.refresh()
        #expect(library.entries.map(\.name) == ["External", "Upper"])
    }

    @Test func missingFolderIsEmptyAndNotCreated() throws {
        let folder = try tempFolder(create: false)
        let library = UserLibrary(folder: folder)
        library.refresh()
        #expect(library.entries.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func saveCreatesTheFolderOnFirstUse() throws {
        let folder = try tempFolder(create: false)
        let library = UserLibrary(folder: folder)
        _ = try library.save(source: ";name First\nJMP $0\n")
        #expect(FileManager.default.fileExists(atPath: folder.path))
        #expect(library.entries.count == 1)
    }

    // MARK: - Session round-trips

    @Test func saveToLibraryAnchorsTheSlot() throws {
        let folder = try tempFolder()
        let session = freshSession(folder: folder)
        let entry = try session.saveToLibrary(slot: 1)
        #expect(session.slots[1].libraryFileURL == entry.url)
        #expect(entry.name == "Imp")
        // Re-save goes to the same file, not a duplicate.
        session.slots[1].source += "; tweaked\n"
        let again = try session.saveToLibrary(slot: 1)
        #expect(again.url == entry.url)
        #expect(session.userLibrary.entries.count == 1)
    }

    @Test func vanishedFileSaveCreatesNewFileAndReanchors() throws {
        let folder = try tempFolder()
        let session = freshSession(folder: folder)
        let entry = try session.saveToLibrary(slot: 0)
        try FileManager.default.removeItem(at: entry.url)
        let replacement = try session.saveToLibrary(slot: 0)
        #expect(FileManager.default.fileExists(atPath: replacement.url.path))
        #expect(session.slots[0].libraryFileURL == replacement.url)
        #expect(session.userLibrary.entries.count == 1)
    }

    /// The `reindexed` trap: Slot fields are copied one-by-one on
    /// remove/reorder — provenance must survive both.
    @Test func provenanceSurvivesReorderAndRemoval() throws {
        let folder = try tempFolder()
        let session = freshSession(folder: folder)
        session.addWarrior(source: Scenarios.impSource)  // slot 2
        let entry = try session.saveToLibrary(slot: 1)
        session.moveWarriors(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(session.slots[0].libraryFileURL == entry.url)
        #expect(session.slots[1].libraryFileURL == nil)
        session.removeWarrior(at: 1)
        #expect(session.slots[0].libraryFileURL == entry.url)
    }

    @Test func loadingCuratedSourceClearsProvenance() throws {
        let folder = try tempFolder()
        let session = freshSession(folder: folder)
        _ = try session.saveToLibrary(slot: 0)
        #expect(session.slots[0].libraryFileURL != nil)
        session.loadSource(Scenarios.impSource, intoSlot: 0)
        #expect(session.slots[0].libraryFileURL == nil)
    }

    @Test func loadingWithFileURLSetsProvenance() throws {
        let folder = try tempFolder()
        let session = freshSession(folder: folder)
        let entry = try session.saveToLibrary(slot: 0)
        session.loadSource(entry.source, intoSlot: 1, from: entry.url)
        #expect(session.slots[1].libraryFileURL == entry.url)
        // Same file in two slots: both share the URL; last save wins.
        #expect(session.slots[0].libraryFileURL == entry.url)
    }

    // MARK: - Dialect ('88 badge plumbing)

    @Test func entryCapturesDeclaredDialect() throws {
        let folder = try tempFolder()
        let library = UserLibrary(folder: folder)
        let strict = try library.save(source: ";redcode-88\n;name Strict\nMOV 0, 1\n")
        #expect(strict.dialect == .icws88)
        let untagged = try library.save(source: ";name Loose\nMOV 0, 1\n")
        #expect(untagged.dialect == nil)
        let book = try library.save(source: ";redcode-84\n;name Book\nCMP 1, #10\nDAT #0\n")
        #expect(book.dialect == .dewdney84)
    }

    @Test func slotCarries84Dialect() throws {
        let folder = try tempFolder()
        let session = freshSession(folder: folder)
        session.slots[0].source = ";redcode-84\n;name Book\nJMP 0\n"
        #expect(session.slots[0].declaredDialect == .dewdney84)
        session.loadBattle()
        #expect(session.loadError == nil)
        #expect(session.phase == .loaded)
    }

    @Test func slotDialectBadgeAndLoadRejection() throws {
        let folder = try tempFolder()
        let session = freshSession(folder: folder)
        session.slots[0].source = ";redcode-88\n;name Strict\nMOV.I $0, $1\n"
        #expect(session.slots[0].declaredDialect == .icws88)
        session.loadBattle()
        #expect(session.phase == .setup)
        #expect(session.loadError?.contains("ICWS'88") == true)
        // Same body without the header is plain '94 and loads clean.
        session.slots[0].source = ";name Strict\nMOV.I $0, $1\n"
        #expect(session.slots[0].declaredDialect == nil)
        session.loadBattle()
        #expect(session.loadError == nil)
        #expect(session.phase == .loaded)
    }

    // MARK: - The ⌘N skeleton

    @Test func blankWarriorAssemblesEverywhereAndSelectsItself() throws {
        let folder = try tempFolder()
        let session = freshSession(folder: folder)
        session.addBlankWarrior()
        #expect(session.slots.count == 3)
        #expect(session.selectedWarrior == 2)
        #expect(session.slots[2].libraryFileURL == nil)
        #expect(session.phase == .loaded)  // one harmless JMP loads fine
        let source = session.slots[2].source
        for config in [BattleConfig.standard, .tiny, .nano] {
            #expect(Assembler.assemble(source, config: config).warrior != nil,
                    "skeleton failed under core \(config.coreSize)")
        }
        #expect(session.slots[2].loadedName == "Untitled")
    }
}
