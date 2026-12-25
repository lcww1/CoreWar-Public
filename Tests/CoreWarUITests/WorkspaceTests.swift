import Testing
import Foundation
@testable import CoreWarUI
@testable import CoreWarKit

/// Workspace persistence: the session's setup + preferences round-trip
/// through the Application Support JSON and restore at cycle 0. The save
/// gate (no save before bootstrap) is what lets every other test in this
/// package construct default sessions without touching the real file.
@MainActor
@Suite struct WorkspaceTests {

    private func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("corewar-workspace-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func quickConfig() -> BattleConfig {
        BattleConfig(coreSize: 800, maxCycles: 8000, maxProcesses: 800,
                     maxLength: 100, minSeparation: 20)
    }

    /// A session wired to temp workspace + library locations. Bootstrap is
    /// the caller's move — some tests assert pre-bootstrap behavior.
    private func freshSession(in dir: URL) -> BattleSession {
        let session = BattleSession(
            userLibrary: UserLibrary(folder: dir.appendingPathComponent("library")),
            workspace: WorkspaceStore(fileURL: dir.appendingPathComponent("workspace.json")))
        session.config = quickConfig()
        return session
    }

    private func mutateJSON(at url: URL, _ mutate: (inout [String: Any]) -> Void) throws {
        var object = try JSONSerialization.jsonObject(
            with: Data(contentsOf: url)) as! [String: Any]
        mutate(&object)
        try JSONSerialization.data(withJSONObject: object).write(to: url)
    }

    // MARK: - Round trips

    @Test func roundTripRestoresSetupAndPrefs() throws {
        let dir = try tempDir()
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        writer.addWarrior(source: Scenarios.impSource)
        writer.slots[0].pinnedAddress = 40
        writer.seed = 777
        writer.placementMode = .canonical
        writer.selectedWarrior = 2
        writer.speedIndex = 5
        writer.pauseOnElimination = false
        writer.detectStasis = false
        writer.matchRounds = 33
        writer.toggleWatch(12)
        writer.toggleWatchPause(12)  // muted
        writer.toggleWatch(30)       // armed
        writer.battleFocusMode = true
        writer.showAssembledView = true
        writer.loadBattle()  // autosave funnel

        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.phase == .loaded)
        #expect(reader.position == 0)
        #expect(reader.slots.count == 3)
        #expect(reader.slots[0].pinnedAddress == 40)
        #expect(reader.config == writer.config)
        #expect(reader.seed == 777)
        #expect(reader.placementMode == .canonical)
        #expect(reader.selectedWarrior == 2)
        #expect(reader.speedIndex == 5)
        #expect(reader.pauseOnElimination == false)
        #expect(reader.detectStasis == false)
        #expect(reader.matchRounds == 33)
        #expect(reader.watchedCells == [12, 30])
        #expect(reader.mutedWatchCells == [12])
        #expect(reader.battleFocusMode == true)
        #expect(reader.showAssembledView == true)
        #expect(reader.workspace.lastError == nil)
    }

    /// The loadSource-bypass regression: restore must not route through
    /// loadSource, which nils pins and clears library provenance.
    @Test func pinsAndProvenanceSurviveRestore() throws {
        let dir = try tempDir()
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        writer.slots[0].pinnedAddress = 100
        let entry = try writer.saveToLibrary(slot: 1)
        writer.loadBattle()

        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.slots[0].pinnedAddress == 100)
        #expect(reader.slots[1].libraryFileURL?.path == entry.url.path)
    }

    @Test func ringViewPreferenceRoundTrips() throws {
        let dir = try tempDir()
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        writer.ringViewPreferred = true
        writer.loadBattle()
        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.ringViewPreferred == true)
    }

    /// The load-bearing upgrade test: a v1 workspace file WITHOUT the
    /// ringView key must decode cleanly — a non-optional field would
    /// .keyNotFound and silently wipe the whole workspace to first-run.
    /// The sentinel seed proves nothing was lost.
    @Test func legacyFileWithoutRingKeyDecodesIntact() throws {
        let dir = try tempDir()
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        writer.seed = 777  // sentinel
        writer.loadBattle()
        try mutateJSON(at: dir.appendingPathComponent("workspace.json")) { object in
            object.removeValue(forKey: "ringView")
        }
        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.workspace.lastError == nil)
        #expect(reader.phase == .loaded)
        #expect(reader.ringViewPreferred == false)
        #expect(reader.seed == 777)  // the workspace survived the upgrade
    }

    @Test func seedRoundTripsFullUInt64() throws {
        let dir = try tempDir()
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        writer.seed = UInt64.max
        writer.loadBattle()
        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.seed == UInt64.max)
    }

    // MARK: - First run and failure modes

    @Test func firstRunUnchanged() throws {
        let dir = try tempDir()
        let session = freshSession(in: dir)
        session.bootstrapWorkspace()
        #expect(session.phase == .loaded)
        #expect(session.warriorNames == ["Dwarf", "Imp"])
        #expect(session.seed == Scenarios.firstRunSeed)
        #expect(session.workspace.lastError == nil)
    }

    @Test func corruptFileFallsBackWithoutCrash() throws {
        let dir = try tempDir()
        try Data("not json {{{".utf8).write(to: dir.appendingPathComponent("workspace.json"))
        let session = freshSession(in: dir)
        session.bootstrapWorkspace()
        #expect(session.phase == .loaded)
        #expect(session.warriorNames == ["Dwarf", "Imp"])
        #expect(session.workspace.lastError != nil)
    }

    /// BattleConfig.init preconditions coreSize > 0 — a corrupt file must
    /// be rejected at validation, never handed to the initializer.
    @Test func coreSizeZeroRejectedWithoutCrash() throws {
        let dir = try tempDir()
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        let file = dir.appendingPathComponent("workspace.json")
        try mutateJSON(at: file) { object in
            var config = object["config"] as! [String: Any]
            config["coreSize"] = 0
            object["config"] = config
        }
        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.phase == .loaded)
        #expect(reader.config.coreSize == 800)  // helper default, not the file
        #expect(reader.workspace.lastError != nil)
    }

    @Test func futureVersionRejected() throws {
        let dir = try tempDir()
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        try mutateJSON(at: dir.appendingPathComponent("workspace.json")) { object in
            object["version"] = WorkspaceSnapshot.currentVersion + 1
        }
        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.warriorNames == ["Dwarf", "Imp"])
        #expect(reader.workspace.lastError != nil)
    }

    @Test func decodeClampsHostileValues() throws {
        let dir = try tempDir()
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        try mutateJSON(at: dir.appendingPathComponent("workspace.json")) { object in
            object["speedIndex"] = 999
            object["selectedWarrior"] = 99
            object["matchRounds"] = 0
            object["placementMode"] = "banana"
            object["watchedCells"] = [-5, 10]
            object["mutedWatchCells"] = [10, 99]
            var config = object["config"] as! [String: Any]
            config["pspaceSizeOverride"] = -3
            object["config"] = config
        }
        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.speedIndex == BattleSession.speedDetents.count - 1)
        #expect(reader.selectedWarrior == 1)  // clamped by the didSet
        #expect(reader.matchRounds == 1)
        #expect(reader.placementMode == .random)
        #expect(reader.watchedCells == [10])       // negative dropped
        #expect(reader.mutedWatchCells == [10])    // 99 not watched → dropped
        #expect(reader.config.pspaceSizeOverride == nil)
    }

    @Test func watchesCulledAcrossCoreShrink() throws {
        let dir = try tempDir()
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        try mutateJSON(at: dir.appendingPathComponent("workspace.json")) { object in
            object["watchedCells"] = [10, 5000]  // 5000 exceeds the 800-core
        }
        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.watchedCells == [10])  // installBattle's existing cull
    }

    @Test func decodingBoundsAndDeduplicatesLargeWatchListsBeforeAssembly() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var snapshot = freshSession(in: dir).workspaceSnapshot()
        snapshot.config.coreSize = 65_536
        snapshot.slots[0].source = "INVALID"
        let valid = Array(1..<snapshot.config.coreSize)
        snapshot.watchedCells = valid + [1, 1, -1, snapshot.config.coreSize, Int.max]
        snapshot.mutedWatchCells = Array(valid.reversed()) + [0, 1, -1, Int.max]
        let restored = try WorkspaceStore.decode(JSONEncoder().encode(snapshot))
        #expect(restored.watchedCells == valid)
        #expect(restored.mutedWatchCells == valid)
    }

    /// Restored buffers that no longer assemble fail soft — same as ⌘R
    /// with broken code — and bootstrap never loops back into a re-restore.
    @Test func brokenBufferRestoreFailsSoft() throws {
        let dir = try tempDir()
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        writer.slots[0].source = "THIS IS NOT REDCODE"
        writer.saveWorkspace()  // loadBattle would fail before the autosave

        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.phase == .setup)
        #expect(reader.loadError != nil)
        // Fix the buffer; a second bootstrap must load it as-is, not
        // re-apply the snapshot over the fix.
        reader.slots[0].source = Scenarios.impSource
        reader.bootstrapWorkspace()
        #expect(reader.phase == .loaded)
        #expect(reader.slots[0].source == Scenarios.impSource)
    }

    @Test func bootstrapIsIdempotentOnceLoaded() throws {
        let dir = try tempDir()
        let session = freshSession(in: dir)
        session.bootstrapWorkspace()
        session.stepOnce()
        let position = session.position
        session.bootstrapWorkspace()
        #expect(session.position == position)  // no reload happened
    }

    // MARK: - External-edit policy

    @Test func cleanBufferRereadsFinderEditedFile() throws {
        let dir = try tempDir()
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        let entry = try writer.saveToLibrary(slot: 1)  // buffer == file: clean
        writer.loadBattle()
        let edited = ";name Imp\nMOV.I $0, $1\n; edited in Finder\n"
        try Data(edited.utf8).write(to: entry.url)

        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.slots[1].source == edited)  // the file is canonical
    }

    @Test func dirtyBufferBeatsFile() throws {
        let dir = try tempDir()
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        let entry = try writer.saveToLibrary(slot: 1)
        writer.slots[1].source += "; unsaved tweak\n"  // dirty vs file
        writer.saveWorkspace()
        try Data(";name Imp\nJMP $0\n".utf8).write(to: entry.url)

        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.slots[1].source.hasSuffix("; unsaved tweak\n"))
    }

    @Test func missingLibraryFileRestoresBufferAndKeepsURL() throws {
        let dir = try tempDir()
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        let entry = try writer.saveToLibrary(slot: 1)
        let saved = writer.slots[1].source
        writer.loadBattle()
        try FileManager.default.removeItem(at: entry.url)

        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.slots[1].source == saved)
        // Provenance survives: the next ⌘S recreates via the existing
        // vanished-URL fallback.
        #expect(reader.slots[1].libraryFileURL?.path == entry.url.path)
    }

    // MARK: - Save triggers and gating

    /// The load-bearing gate: sessions that never bootstrap (every other
    /// test in this package) can never write a workspace file.
    @Test func noSaveBeforeBootstrap() throws {
        let dir = try tempDir()
        let session = freshSession(in: dir)
        session.loadBattle()
        session.saveWorkspace()
        #expect(!FileManager.default.fileExists(
            atPath: dir.appendingPathComponent("workspace.json").path))
    }

    @Test func equalitySkipAvoidsRewrite() throws {
        let dir = try tempDir()
        let session = freshSession(in: dir)
        session.bootstrapWorkspace()
        let snapshot = session.workspaceSnapshot()
        _ = session.workspace.save(snapshot)  // bootstrap already saved once
        #expect(session.workspace.save(snapshot) == false)
        var changed = snapshot
        changed.seed = 999
        #expect(session.workspace.save(changed) == true)
    }

    @Test func anotherProcessHoldingLockPreventsBothSaveAndMigrationUntilReleased() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let session = freshSession(in: dir)
        session.bootstrapWorkspace()
        let store = session.workspace
        let before = try Data(contentsOf: store.fileURL)
        var next = session.workspaceSnapshot()
        next.seed = 871
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        child.arguments = ["-I", "-c", """
            import fcntl, sys
            with open(sys.argv[1], 'a') as lock:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                print('locked', flush=True)
                sys.stdin.read(1)
            """, dir.appendingPathComponent(".workspace.lock").path]
        let release = Pipe(), ready = Pipe()
        child.standardInput = release
        child.standardOutput = ready
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        try #require(ready.fileHandleForReading.availableData == Data("locked\n".utf8))
        #expect(!store.save(next))
        #expect(store.saveError != nil)
        #expect(throws: TransferError.self) {
            try store.withMigration { install in try install(next, session.workspaceSnapshot()) }
        }
        #expect(try Data(contentsOf: store.fileURL) == before)
        #expect(store.backups.isEmpty)
        try release.fileHandleForWriting.close()
        child.waitUntilExit()
        #expect(child.terminationStatus == 0)
        #expect(store.save(next))
        #expect(store.saveError == nil)
        #expect(store.backups.isEmpty)
        #expect(try WorkspaceStore.decode(Data(contentsOf: store.fileURL)).seed == 871)
    }

    @Test func concurrentCreationCannotReplaceAFirstSave() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let target = dir.appendingPathComponent("workspace.json")
        let staged = dir.appendingPathComponent("candidate")
        let first = Data("other writer".utf8)
        try Data("new workspace".utf8).write(to: staged)
        try first.write(to: target)
        #expect(throws: POSIXError.self) { try WorkspaceStore.install(staged, at: target, replacing: nil) }
        #expect(try Data(contentsOf: target) == first)
    }

    @Test func concurrentReplacementBetweenCheckAndSwapRemainsRecoverable() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let session = freshSession(in: dir)
        session.bootstrapWorkspace()
        let store = session.workspace
        let expected = try Data(contentsOf: store.fileURL)
        let staged = dir.appendingPathComponent("Workspace-123-conflict.json")
        var incoming = session.workspaceSnapshot()
        incoming.seed = 1024
        let candidate = try JSONEncoder().encode(incoming)
        try candidate.write(to: staged)
        incoming.seed = 2048
        let external = try JSONEncoder().encode(incoming)
        try external.write(to: store.fileURL, options: .atomic)
        #expect(try WorkspaceStore.install(staged, at: store.fileURL, replacing: expected))
        #expect(try Data(contentsOf: store.fileURL) == candidate)
        let backup = try #require(store.backups.first)
        #expect(try Data(contentsOf: backup) == external)
        let preview = try WorkspaceImport(backup: backup, from: store)
        let restored = try preview.prepare(UserLibrary.ImportResult(), library: session.userLibrary)
        #expect(restored.seed == 2048)
    }

    @Test func editsToUnknownJSONKeysAreAlsoConflicts() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let session = freshSession(in: dir)
        session.bootstrapWorkspace()
        let store = session.workspace
        try mutateJSON(at: store.fileURL) { $0["futureSetting"] = true }
        let external = try Data(contentsOf: store.fileURL)
        session.seed = 5321
        session.saveWorkspace()
        #expect(store.activeFileURL == nil)
        #expect(try Data(contentsOf: store.fileURL) == external)
        #expect(store.backups.isEmpty)
    }

    @Test func autosaveDoesNotOverwriteAnotherSessionsEdits() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = freshSession(in: dir)
        let second = freshSession(in: dir)
        first.bootstrapWorkspace()
        second.bootstrapWorkspace()
        first.slots[0].source += "\n; first window"
        first.saveWorkspace()
        let file = first.workspace.fileURL
        let original = try Data(contentsOf: file)
        second.slots[0].source += "\n; other process"
        second.saveWorkspace()
        #expect(second.workspace.activeFileURL == nil)
        #expect(second.workspace.lastError != nil)
        second.loadBattle()
        #expect(try Data(contentsOf: file) == original)
    }

    @Test func autosaveProtectsAReplacedRecoveryFile() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let session = freshSession(in: dir)
        let original = Data(#"{"version":999}"#.utf8)
        try original.write(to: session.workspace.fileURL)
        session.bootstrapWorkspace()
        let recovery = try #require(session.workspace.activeFileURL)
        try #require(recovery != session.workspace.fileURL)
        let external = Data("unexpected replacement".utf8)
        try external.write(to: recovery)
        session.seed = 387
        session.saveWorkspace()
        #expect(session.workspace.activeFileURL == nil)
        #expect(try Data(contentsOf: recovery) == external)
        #expect(try Data(contentsOf: session.workspace.fileURL) == original)
    }

    @Test func autosaveRecognisesByteOnlyChangesToUnicodeSource() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let session = freshSession(in: dir)
        session.bootstrapWorkspace()
        let composed = ";name Caf\u{e9}\nJMP 0"
        let decomposed = ";name Cafe\u{301}\nJMP 0"
        session.slots[0].source = composed
        session.saveWorkspace()
        session.slots[0].source = decomposed
        session.saveWorkspace()
        let file = session.workspace.fileURL
        var saved = try WorkspaceStore.decode(Data(contentsOf: file))
        #expect(saved.slots[0].source.utf8.elementsEqual(decomposed.utf8))
        saved.slots[0].source = composed
        let external = try JSONEncoder().encode(saved)
        try external.write(to: file, options: .atomic)
        session.seed = 913
        session.saveWorkspace()
        #expect(session.workspace.activeFileURL == nil)
        #expect(try Data(contentsOf: file) == external)
    }

    @Test func loadResetAutosaves() throws {
        let dir = try tempDir()
        let session = freshSession(in: dir)
        session.bootstrapWorkspace()
        session.slots[0].source = Scenarios.impSource
        session.loadBattle()
        let data = try Data(contentsOf: dir.appendingPathComponent("workspace.json"))
        let decoded = try JSONDecoder().decode(WorkspaceSnapshot.self, from: data)
        #expect(decoded.slots[0].source == Scenarios.impSource)
    }

    @Test func editorIdleDebounceAutosaves() async throws {
        let dir = try tempDir()
        let session = freshSession(in: dir)
        session.bootstrapWorkspace()
        session.slots[0].source = Scenarios.impSource
        session.scheduleValidate()
        // Poll rather than a single fixed sleep: under full-suite
        // parallelism the 300 ms debounce task can be scheduled late.
        let file = dir.appendingPathComponent("workspace.json")
        var saved = false
        for _ in 0..<40 where !saved {
            try await Task.sleep(for: .milliseconds(100))
            if let data = try? Data(contentsOf: file),
               let decoded = try? JSONDecoder().decode(WorkspaceSnapshot.self, from: data) {
                saved = decoded.slots[0].source == Scenarios.impSource
            }
        }
        #expect(saved)
    }

    @Test func watchedCellSurvivesFailedRestoreAndReloadWithoutStaleHistory() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        writer.toggleWatch(5)
        writer.slots[0].source = "MOV"
        writer.saveWorkspace()

        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.phase == .setup)
        #expect(reader.slots[0].source == "MOV")
        #expect(reader.watchedCells == [5])
        #expect(reader.provenance(of: 5) == nil)
        #expect(reader.recorder.lastWrite(at: 5, before: 1) == nil)
        reader.slots[0].source = "MOV 0, 5"
        reader.slots[0].pinnedAddress = 0
        reader.loadBattle()
        reader.stepOnce()
        #expect(reader.provenance(of: 5) != nil)
        reader.slots[0].source = "MOV"
        reader.applyPreset(.nano)
        #expect(reader.phase == .setup)
        #expect(reader.engine == nil)
        #expect(reader.tip == 0)
        #expect(reader.position == 0)
        #expect(reader.lastRecord == nil)
        #expect(reader.slots[0].assembled == nil)
        #expect(reader.provenance(of: 5) == nil)
        #expect(reader.recorder.lastWrite(at: 5, before: 1) == nil)
    }

    @Test func invalidWorkspaceUsesPersistentRecoveryAndProtectsBothFiles() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let writer = freshSession(in: dir)
        let original = writer.workspace.fileURL
        let data = Data(#"{"version":999,"draft":"private"}"#.utf8)
        try data.write(to: original)
        writer.bootstrapWorkspace()
        let recovery = try #require(writer.workspace.activeFileURL)
        try #require(recovery != original)
        writer.slots[0].source = ";name Rescue\nMOV"
        writer.loadBattle()
        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.slots[0].source == writer.slots[0].source)
        #expect(reader.workspace.lastError != nil)
        let broken = Data("broken".utf8)
        try broken.write(to: recovery)
        let third = freshSession(in: dir)
        third.bootstrapWorkspace()
        #expect(third.workspace.activeFileURL == nil)
        #expect(third.workspace.lastError != nil)
        #expect(try Data(contentsOf: original) == data)
        #expect(try Data(contentsOf: recovery) == broken)
    }

    @Test func recoveryRemainsActiveAfterMovingAsideABrokenPrimary() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = freshSession(in: dir)
        let primary = first.workspace.fileURL
        try Data("broken".utf8).write(to: primary)
        first.bootstrapWorkspace()
        let recovery = try #require(first.workspace.activeFileURL)
        try #require(recovery != primary)
        first.slots[0].source = ";name Rescue\nJMP 0"
        first.saveWorkspace()
        try FileManager.default.moveItem(at: primary, to: dir.appendingPathComponent("broken.json"))

        let second = freshSession(in: dir)
        second.bootstrapWorkspace()
        #expect(second.slots[0].source == first.slots[0].source)
        #expect(second.workspace.activeFileURL == recovery)
        second.slots[0].source += "\n; another edit"
        second.saveWorkspace()
        #expect(!FileManager.default.fileExists(atPath: primary.path))
        #expect(try WorkspaceStore.decode(Data(contentsOf: recovery)).slots[0].source == second.slots[0].source)
    }

    @Test func oversizedConfigurationIsRejectedBeforeAllocation() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let writer = freshSession(in: dir)
        writer.bootstrapWorkspace()
        let file = writer.workspace.fileURL
        try mutateJSON(at: file) { object in
            var config = object["config"] as! [String: Any]
            config["maxProcesses"] = Int.max
            object["config"] = config
        }
        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.workspace.lastError != nil)
        #expect(reader.config == quickConfig())
        #expect(reader.workspace.activeFileURL != file)
    }

    @Test func displacedDraftsSurviveResetReplacementRemovalScenarioAndRelaunch() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = freshSession(in: dir)
        s.bootstrapWorkspace()
        let first = ";name First\nJMP 0"
        let second = ";name Second\nDAT 0,0"
        let third = ";name Third\nMOV"
        s.slots[0].source = first
        s.reset()
        #expect(!s.slots[0].isEdited)
        #expect(s.slots[0].hasUnsavedChanges)
        s.loadSource(second, intoSlot: 0)
        s.removeWarrior(at: 0)
        s.slots[0].source = third
        s.loadBattle()
        s.applyScenario(try #require(Library.scenarios.first))
        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.recoveredDrafts == [third, second, first])
        reader.recoverDraft(at: 2)
        #expect(reader.slots.last?.source == first)
        #expect(reader.slots.last?.libraryFileURL == nil)
        #expect(reader.recoveredDrafts == [third, second])
        #expect(reader.slots.last?.hasUnsavedChanges == true)
    }

    @Test func concurrentAndExternalEditsRequireSavingACopy() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = freshSession(in: dir)
        s.bootstrapWorkspace()
        let entry = try s.saveToLibrary(slot: 0)
        s.loadSource(entry.source, intoSlot: 1, from: entry.url)
        let first = ";name First\nJMP 0"
        s.slots[0].source = first
        try s.saveToLibrary(slot: 0)
        let second = ";name Second\nDAT 0,0"
        s.slots[1].source = second
        s.reset()
        let reader = freshSession(in: dir)
        reader.bootstrapWorkspace()
        #expect(reader.slots[1].hasUnsavedChanges)
        #expect(throws: UserLibrary.SaveError.self) { try reader.saveToLibrary(slot: 1) }
        #expect(try String(contentsOf: entry.url, encoding: .utf8) == first)
        let copy = try reader.saveToLibrary(slot: 1, asCopy: true)
        #expect(copy.url != entry.url)
        #expect(copy.source == second)
        #expect(!reader.slots[1].hasUnsavedChanges)
        let external = Data("DAT 0,42".utf8)
        try external.write(to: copy.url)
        reader.slots[1].source = "MOV 0,1"
        #expect(throws: UserLibrary.SaveError.self) { try reader.saveToLibrary(slot: 1) }
        #expect(try Data(contentsOf: copy.url) == external)
    }
}
