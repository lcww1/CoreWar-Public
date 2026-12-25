/// Workspace and preferences live in a versioned Application Support file.
/// The sandboxed and standalone builds use separate Application Support
/// domains. Restore loads the saved buffers at cycle zero, without a timeline.

import Darwin
import Foundation
import Observation
import CoreWarKit

/// Versioned on-disk snapshot of the session's setup and preferences.
/// Deliberately its own Codable DTOs: CoreWarKit stays persistence-free,
/// and decode-time validation must run BEFORE constructing kit types
/// (BattleConfig.init preconditions coreSize > 0 — a corrupt file must
/// fall back, not crash).
public struct WorkspaceSnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public var version: Int = WorkspaceSnapshot.currentVersion

    public struct SlotSnapshot: Codable, Equatable, Sendable {
        public var source: String
        public var pinnedAddress: Int?
        /// Path of the user-library file this slot saves to (provenance).
        public var libraryFilePath: String?
        /// Buffer was byte-identical to that file when saved — on restore,
        /// such slots re-read the file so Finder-side edits win.
        public var matchedFileOnSave: Bool
        /// Last known library contents, independent of a successful assembly.
        public var savedSource: String?
    }

    public struct ConfigSnapshot: Codable, Equatable, Sendable {
        public var coreSize: Int
        public var maxCycles: Int
        public var maxProcesses: Int
        public var maxLength: Int
        public var minSeparation: Int
        public var pspaceEnabled: Bool
        public var pspaceSizeOverride: Int?
    }

    // Setup
    public var slots: [SlotSnapshot]
    public var config: ConfigSnapshot
    public var seed: UInt64
    public var placementMode: String

    // Preferences
    public var selectedWarrior: Int
    public var speedIndex: Int
    public var pauseOnElimination: Bool
    public var detectStasis: Bool
    public var matchRounds: Int
    public var watchedCells: [Int]
    public var mutedWatchCells: [Int]
    public var battleFocusMode: Bool
    public var showAssembledView: Bool
    /// Optional deliberately: absent in v1 files, and a non-optional field
    /// would .keyNotFound on every existing workspace — silently wiping it
    /// via the first-run fallback. Synthesized Codable decodes Optionals
    /// with decodeIfPresent. Do NOT "clean this up" to Bool.
    public var ringView: Bool?
    /// Newest first. Optional for workspaces saved before draft recovery.
    public var recoveredDrafts: [String]?

    /// Swift String equality folds canonically equivalent Unicode. An edit
    /// to the byte representation of a comment must still survive relaunch.
    fileprivate func matches(_ other: Self?) -> Bool {
        guard let other, self == other else { return false }
        for (left, right) in zip(slots, other.slots) {
            guard left.source.utf8.elementsEqual(right.source.utf8) else { return false }
            if let a = left.savedSource, let b = right.savedSource, !a.utf8.elementsEqual(b.utf8) {
                return false
            }
        }
        return zip(recoveredDrafts ?? [], other.recoveredDrafts ?? []).allSatisfy {
            $0.0.utf8.elementsEqual($0.1.utf8)
        }
    }
}

@MainActor
@Observable
public final class WorkspaceStore {

    public let fileURL: URL
    public private(set) var lastError: String?
    public private(set) var saveError: String?
    public private(set) var activeFileURL: URL?
    /// Equality-skip baseline: repeated saves of an unchanged workspace
    /// touch neither the disk nor the Observation graph.
    @ObservationIgnored private var lastSaved: WorkspaceSnapshot? = nil
    // Compare the exact bytes that were read, including future fields and
    // values normalised by decode. A post-write stat could see another writer.
    @ObservationIgnored private var baseline: Data?

    public static var defaultFileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Core War", isDirectory: true)
            .appendingPathComponent("workspace.json")
    }

    /// No I/O at init (house precedent — UserLibrary): the file is read
    /// only by an explicit load() and written only by save().
    public init(fileURL: URL = WorkspaceStore.defaultFileURL) {
        self.fileURL = fileURL
        activeFileURL = fileURL
    }

    // MARK: - Load

    /// Only a missing file is a first run. Never auto-save over a workspace
    /// we could not decode, including during the first successful battle load.
    public func load() -> WorkspaceSnapshot? {
        lastSaved = nil
        lastError = nil
        saveError = nil
        activeFileURL = fileURL
        baseline = nil
        let recovery = fileURL.deletingPathExtension().appendingPathExtension("recovery.json")
        do {
            if let primary = try read(fileURL) {
                lastSaved = primary
                return primary
            }
        } catch {
            activeFileURL = recovery
            lastError = "\(error.localizedDescription) Original preserved. Using \(recovery.lastPathComponent)."
        }
        // A user may have moved the damaged original aside since the last launch.
        // Start fresh only if both files are absent.
        do {
            if let recovered = try read(recovery) {
                lastSaved = recovered
                activeFileURL = recovery
                if lastError == nil {
                    lastError = "\(fileURL.lastPathComponent) is missing. Using \(recovery.lastPathComponent)."
                }
            }
        } catch {
            activeFileURL = nil
            lastError = "Workspace and recovery file could not be opened. Autosave is off. Save warriors to the Library."
        }
        return lastSaved
    }

    private enum ReadError: LocalizedError {
        case newerVersion, invalid
        var errorDescription: String? {
            switch self {
            case .newerVersion: "This workspace requires a newer version of Core War."
            case .invalid: "This workspace is invalid."
            }
        }
    }

    private func read(_ url: URL) throws -> WorkspaceSnapshot? {
        let bytes = try Self.readBytes(at: url)
        let snapshot = try bytes.map(Self.decode)
        baseline = bytes
        return snapshot
    }

    private static func readBytes(at url: URL) throws -> Data? {
        do {
            return try RedcodeSelection.read(url)
        } catch let error as POSIXError where error.code == .ENOENT {
            return nil
        }
    }

    /// A user-selected workspace must pass the same checks as a cold start.
    /// It never falls through to first-run defaults or a neighbouring file.
    static func decode(_ data: Data) throws -> WorkspaceSnapshot {
        struct VersionProbe: Codable { let version: Int }
        let decoder = JSONDecoder()
        let probe = try decoder.decode(VersionProbe.self, from: data)
        guard probe.version <= WorkspaceSnapshot.currentVersion else { throw ReadError.newerVersion }
        var snapshot = try decoder.decode(WorkspaceSnapshot.self, from: data)
        guard probe.version > 0, Self.validate(&snapshot) else { throw ReadError.invalid }
        return snapshot
    }

    /// Repair what can be safely clamped; reject (false) what cannot.
    /// The rejects guard real crashes: BattleConfig.init preconditions
    /// coreSize > 0, and an empty roster breaks every slot invariant.
    private static func validate(_ snapshot: inout WorkspaceSnapshot) -> Bool {
        guard !snapshot.slots.isEmpty, snapshot.slots.count <= 8 else { return false }
        // Reject unreasonable allocations before constructing queues, core
        // and P-space. Allow custom settings beyond the three UI presets.
        let config = snapshot.config
        guard (1...65_536).contains(config.coreSize),
              (1...65_536).contains(config.maxProcesses),
              (1...65_536).contains(config.maxLength),
              (0...65_536).contains(config.minSeparation),
              (1...Recorder.recordCap).contains(config.maxCycles),
              (config.pspaceSizeOverride ?? 0) <= 8_192 else { return false }
        if let override = snapshot.config.pspaceSizeOverride, override <= 0 {
            snapshot.config.pspaceSizeOverride = nil
        }
        snapshot.speedIndex = min(
            max(0, snapshot.speedIndex), BattleSession.speedDetents.count - 1)
        snapshot.matchRounds = min(1_000, max(1, snapshot.matchRounds))
        // Limit both sets to the core even if assembly fails. Scanning the
        // entire watch list for every mute made large imports quadratic.
        let watched = Set(snapshot.watchedCells.lazy.filter { (0..<config.coreSize).contains($0) })
        snapshot.watchedCells = watched.sorted()
        snapshot.mutedWatchCells = watched.intersection(snapshot.mutedWatchCells).sorted()
        if PlacementMode(rawValue: snapshot.placementMode) == nil {
            snapshot.placementMode = PlacementMode.random.rawValue
        }
        return true
    }

    // MARK: - Migration

    private var backupFolder: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true)
    }

    var backups: [URL] {
        func list(_ directory: URL) -> [URL] {
            (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        }
        let conflicts = list(fileURL.deletingLastPathComponent()).filter { $0.lastPathComponent.hasSuffix("-conflict.json") }
        return (list(backupFolder) + conflicts)
            .filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("Workspace-") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private func makeBackupURL(conflict: Bool = false) -> URL {
        let stamp = Int64(Date().timeIntervalSince1970 * 1_000)
        let suffix = conflict ? "-conflict" : ""
        let folder = conflict ? fileURL.deletingLastPathComponent() : backupFolder
        return folder.appendingPathComponent("Workspace-\(stamp)-\(UUID().uuidString)\(suffix).json")
    }

    /// The lock inode must survive every replacement of the JSON file. Never
    /// unlink it. A crash releases the descriptor and therefore the lock.
    /// Do not block the main thread waiting for a suspended second instance.
    func withWriteLock<T>(_ body: () throws -> T) throws -> T {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let lock = directory.appendingPathComponent(".workspace.lock")
        let fd = open(lock.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            throw TransferError("Another copy of Core War is saving. Try again or save your warrior as a copy.")
        }
        return try body()
    }

    /// Hold the lock across the library copy, commit and any rollback.
    func withMigration<T>(_ body: (_ install: (WorkspaceSnapshot, WorkspaceSnapshot) throws -> Void) throws -> T) throws -> T {
        try withWriteLock {
            try body { incoming, current in
                guard let target = activeFileURL else {
                    throw TransferError("Autosave is off. Check the local workspace before migrating.")
                }
                var backup = current
                for index in backup.slots.indices { backup.slots[index].matchedFileOnSave = false }
                try commit(incoming, at: target, backup: backup)
            }
        }
    }

    private static func encode(_ snapshot: WorkspaceSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(snapshot)
    }

    private func conflict() -> TransferError {
        activeFileURL = nil
        let message = "The local workspace changed on disk. Autosave is off. Save your drafts to My Warriors and reopen Core War."
        lastError = message
        saveError = nil
        return TransferError(message)
    }

    /// Swap an existing file so the displaced bytes are still available if
    /// an uncoordinated writer won the race after the baseline check. Never
    /// blindly swap back over a third edit. Fail closed on unsupported volumes.
    static func install(_ staged: URL, at target: URL, replacing expected: Data?) throws -> Bool {
        let flags = expected == nil ? RENAME_EXCL : RENAME_SWAP
        guard renamex_np(staged.path, target.path, UInt32(flags)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard let expected else { return false }
        guard (try? readBytes(at: staged)) == expected else { return true }
        // Never recursively remove a directory swapped in by a different process.
        return unlink(staged.path) != 0
    }

    /// Stage next to the target under a recoverable name. Normal autosave
    /// works even if the migration backup directory is unavailable.
    private func commit(_ snapshot: WorkspaceSnapshot, at target: URL, backup: WorkspaceSnapshot? = nil) throws {
        let data = try Self.encode(snapshot)
        let previous = try backup.map(Self.encode)
        let staged = makeBackupURL(conflict: true)
        try data.write(to: staged, options: .withoutOverwriting)
        var installed = false
        defer { if !installed { _ = unlink(staged.path) } }
        do {
            guard try Self.readBytes(at: target) == baseline else { throw ReadError.invalid }
        } catch { throw conflict() }
        if let previous {
            try FileManager.default.createDirectory(at: backupFolder, withIntermediateDirectories: true)
            try previous.write(to: makeBackupURL(), options: .withoutOverwriting)
        }
        do {
            let keptDisplacedFile = try Self.install(staged, at: target, replacing: baseline)
            installed = true
            if keptDisplacedFile {
                lastError = "Saved both versions. Open Import Earlier Setup and look for a conflicting copy in the backup list."
            }
        } catch let error as POSIXError where error.code == .EEXIST || error.code == .ENOENT {
            throw conflict()
        }
        lastSaved = snapshot
        baseline = data
        saveError = nil
    }

    @discardableResult
    public func save(_ snapshot: WorkspaceSnapshot) -> Bool {
        guard let target = activeFileURL, !snapshot.matches(lastSaved) else { return false }
        do {
            try withWriteLock { try commit(snapshot, at: target) }
            return true
        } catch {
            if activeFileURL != nil {
                saveError = "Workspace could not be saved. \(error.localizedDescription)"
            }
            return false
        }
    }
}
