/// My Warriors is a folder of plain .red files. The sandboxed app injects
/// a private directory. The development launcher keeps its Documents path.

import Darwin
import Foundation
import Observation
import CoreWarKit

@MainActor
@Observable
public final class UserLibrary {

    public struct Entry: Identifiable, Hashable, Sendable {
        /// Filename (e.g. "dwarf-2.red") — unique within the folder.
        public let id: String
        public let url: URL
        /// `;name` if present, else the filename stem.
        public let name: String
        public let author: String?
        public let strategy: String?
        /// `;redcode-88`/`-94` header, if declared — drives the '88 badge.
        public let dialect: Dialect?
        public let source: String
        public let modified: Date
    }

    public let folder: URL
    public private(set) var entries: [Entry] = []
    /// Last save/trash warning or failure, for UI paths with no alert of their own.
    public var lastError: String? = nil

    public static var defaultFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("Core War", isDirectory: true)
    }

    /// Never creates the folder — that happens on first save, so merely
    /// launching the app doesn't trigger the macOS Documents-access prompt.
    public init(folder: URL = UserLibrary.defaultFolder) {
        self.folder = folder
    }

    // MARK: - Listing

    /// Re-list the folder. Missing folder ⇒ empty list, not an error (the
    /// library simply doesn't exist until the first save). Skips dotfiles,
    /// non-`.red`, and anything unreadable or non-UTF-8.
    public func refresh() {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants])) ?? []
        entries = contents.compactMap { url -> Entry? in
            guard contains(url) else { return nil }
            guard let source = try? RedcodeSelection.source(at: url) else { return nil }
            let meta = Assembler.scanMetadata(source)
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            return Entry(
                id: url.lastPathComponent, url: url,
                name: Self.declaredName(meta) ?? url.deletingPathExtension().lastPathComponent,
                author: meta.author, strategy: meta.strategy, dialect: meta.declaredDialect,
                source: source, modified: modified)
        }
        .sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                || ($0.name.localizedCaseInsensitiveCompare($1.name) == .orderedSame
                    && $0.id < $1.id)
        }
    }

    /// A workspace may only re-anchor a plain .red file in this library.
    func contains(_ url: URL) -> Bool {
        var url = url
        url.removeAllCachedResourceValues()
        return url.isFileURL && url.pathExtension.lowercased() == "red"
            && url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path
            && (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true
    }

    enum SaveError: LocalizedError {
        case outsideLibrary, changed
        var errorDescription: String? {
            switch self {
            case .outsideLibrary: "Choose a file in your warrior library."
            case .changed: "This file has changed since it was opened. Use File → Save Warrior As Copy to keep both versions."
            }
        }
    }

    // MARK: - Saving

    /// Save source to the library. With an existing URL whose file is still
    /// present, updates it in place (filename identity survives `;name`
    /// changes — renaming is Finder's job). Otherwise creates a fresh file
    /// named after the warrior, suffixing on collision. Creates the folder on
    /// first save. Returns the saved entry so callers can (re-)anchor slots.
    @discardableResult
    public func save(
        source: String, to existingURL: URL? = nil, expectedSource: String? = nil
    ) throws -> Entry {
        lastError = nil
        let data = Data(source.utf8)
        guard !data.contains(0) else {
            throw TransferError("Remove the NUL character before saving to My Warriors.")
        }
        let url: URL
        if let existingURL, FileManager.default.fileExists(atPath: existingURL.path) {
            guard contains(existingURL) else { throw SaveError.outsideLibrary }
            let baseline = expectedSource ?? entries.first { $0.url == existingURL }?.source
            let disk = try RedcodeSelection.read(existingURL)
            guard disk == data || baseline.map({ Data($0.utf8) == disk }) == true else {
                throw SaveError.changed
            }
            url = existingURL
            try replace(data, at: url, expecting: disk)
        } else {
            // Vanished existingURL falls through here: create a new file.
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true)
            url = folder.appendingPathComponent(availableFilename(
                for: Self.slug(for: Assembler.scanMetadata(source).name)))
            // A file created between listing and writing must not be replaced.
            try data.write(to: url, options: .withoutOverwriting)
        }
        refresh()
        let filename = url.lastPathComponent
        if let entry = entries.first(where: { $0.id == filename }) {
            return entry
        }
        // Listed refresh should always find the file we just wrote; fall back
        // to a hand-built entry rather than crash if the folder races.
        let meta = Assembler.scanMetadata(source)
        return Entry(
            id: filename, url: url,
            name: Self.declaredName(meta) ?? url.deletingPathExtension().lastPathComponent,
            author: meta.author, strategy: meta.strategy, dialect: meta.declaredDialect,
            source: source, modified: Date())
    }

    /// Preserve a Finder or second-instance edit made between the baseline
    /// check and the swap. A displaced version is itself a visible warrior.
    func replace(_ data: Data, at url: URL, expecting previous: Data) throws {
        guard contains(url) else { throw SaveError.outsideLibrary }
        guard data != previous else { return }
        let staged = folder.appendingPathComponent("Conflict-\(UUID().uuidString).red")
        try data.write(to: staged, options: .withoutOverwriting)
        do {
            if try WorkspaceStore.install(staged, at: url, replacing: previous) {
                lastError = "Saved both versions. The other edit is in My Warriors as \(staged.lastPathComponent)."
            }
        } catch {
            _ = unlink(staged.path)
            throw error
        }
    }

    /// The `;name`, trimmed — a bare `;name ` line scans as "" and must read
    /// as absent, not as an empty display name.
    private static func declaredName(_ meta: WarriorMetadata) -> String? {
        guard let name = meta.name?.trimmingCharacters(in: .whitespaces),
              !name.isEmpty else { return nil }
        return name
    }

    /// First free filename for a slug, case-insensitively: APFS is
    /// case-insensitive by default, so "Imp.red" occupies "imp.red".
    private func availableFilename(for slug: String) -> String {
        let existing = Set(
            ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
                .map { $0.lowercased() })
        if !existing.contains("\(slug.lowercased()).red") { return "\(slug).red" }
        var suffix = 2
        while existing.contains("\(slug.lowercased())-\(suffix).red") { suffix += 1 }
        return "\(slug)-\(suffix).red"
    }

    /// Filesystem-safe filename stem from a warrior name. Hostile input
    /// (path separators, control characters, leading dots) is sanitised,
    /// never trusted.
    public static func slug(for name: String?) -> String {
        // Path separators remain separators even when followed by a
        // combining mark. Sanitize scalars before counting graphemes.
        var text = ""
        for scalar in (name ?? "").unicodeScalars {
            if CharacterSet.controlCharacters.contains(scalar) { continue }
            if text.isEmpty && (scalar == "." || scalar.properties.isWhitespace) { continue }
            text.unicodeScalars.append(scalar == "/" || scalar == ":" ? "-" : scalar)
        }
        text = text.split(separator: " ").joined(separator: " ")
        // Leave space for the collision suffix and extension on APFS.
        var stem = ""
        for character in text.prefix(64) {
            guard stem.utf8.count + character.utf8.count <= 220 else { break }
            stem.append(character)
        }
        text = stem.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "untitled" : text
    }

    // MARK: - Deleting

    /// Move a library file to the macOS Trash — never a hard delete; the
    /// Trash IS the undo. Failures land in `lastError`.
    public func trash(_ entry: Entry) {
        do {
            guard contains(entry.url), try RedcodeSelection.read(entry.url) == Data(entry.source.utf8) else {
                throw TransferError("This file changed since it was listed. Review it before moving it to the Trash.")
            }
            try FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }
}
