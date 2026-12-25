import Darwin
import Foundation

struct TransferError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Read the selected files while the system panel's grant is live. The
/// resulting value contains bytes and names only, never a persistent grant.
struct RedcodeSelection: Sendable {
    struct File: Sendable {
        let path: String
        let name: String
        let data: Data
    }

    private(set) var files: [File] = []
    private(set) var skipped: [String] = []
    fileprivate static let fileLimit = 1_048_576
    private static let batchLimit = 32 * fileLimit
    private static let countLimit = 1_000

    /// A URL from a directory listing can carry stale metadata. Inspect the
    /// opened file itself and never follow a replacement link or wait on a FIFO.
    /// Only external imports have a size limit. Local saves must round-trip.
    static func read(_ url: URL, limit: Int? = nil) throws -> Data {
        guard url.isFileURL else { throw TransferError("Choose a local file.") }
        let invalid = TransferError("Choose a regular file. Links and folders are skipped.")
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else {
            if errno == ELOOP { throw invalid }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              let size = Int(exactly: info.st_size), size >= 0, size < Int.max else { throw invalid }
        if let limit, size > limit {
            throw TransferError("File exceeds the \(limit / 1_048_576) MiB limit.")
        }
        var bytes = Data()
        while bytes.count <= size {
            let count = min(128 * 1024, size + 1 - bytes.count)
            guard let chunk = try handle.read(upToCount: count), !chunk.isEmpty else { break }
            bytes.append(chunk)
        }
        guard bytes.count == size else { throw TransferError("File changed while reading. Try again.") }
        return bytes
    }

    // Foundation's String(contentsOf:encoding:) strips a leading UTF-8
    // byte-order mark. Keep it for byte-exact exports and save comparisons.
    static func source(at url: URL) throws -> String {
        try decode(read(url))
    }

    private static func decode(_ data: Data) throws -> String {
        let text = String(decoding: data, as: UTF8.self)
        guard !data.contains(0), text.utf8.elementsEqual(data) else {
            throw TransferError("Expected UTF-8 text.")
        }
        return text
    }

    static func folder(_ url: URL) throws -> Self {
        var url = url
        url.removeAllCachedResourceValues()
        let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink == false else {
            throw TransferError("Choose the folder containing the .red files.")
        }
        let children = try FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        return try readFiles(children.filter { $0.pathExtension.lowercased() == "red" })
    }

    static func readFiles(_ urls: [URL]) throws -> Self {
        guard urls.count <= countLimit else {
            throw TransferError("Select up to \(countLimit) warriors at a time.")
        }
        var result = Self()
        var total = 0
        for url in urls.sorted(by: { $0.path < $1.path }) {
            try Task.checkCancellation()
            let name = url.lastPathComponent
            do {
                guard url.isFileURL, url.pathExtension.lowercased() == "red", !name.hasPrefix(".") else {
                    throw TransferError("Choose a visible .red file.")
                }
                let data = try read(url, limit: fileLimit)
                _ = try decode(data)
                total += data.count
                result.files.append(File(path: url.path, name: name, data: data))
            } catch {
                result.skipped.append("\(name) — \(error.localizedDescription)")
            }
            guard total <= batchLimit else {
                throw TransferError("Select at most 32 MiB of Redcode at a time.")
            }
        }
        return result
    }

    /// Export exactly the current buffer, including comments, newlines and
    /// unfinished code. The Save panel handles replacement confirmation.
    static func export(_ source: String, to url: URL) throws {
        guard url.isFileURL, url.pathExtension.lowercased() == "red" else {
            throw TransferError("Save with the .red extension.")
        }
        var info = stat()
        if lstat(url.path, &info) == 0 {
            guard (info.st_mode & S_IFMT) == S_IFREG else {
                throw TransferError("Choose a regular file instead of a link or folder.")
            }
        } else if errno != ENOENT {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        try Data(source.utf8).write(to: url, options: .atomic)
    }
}

extension UserLibrary {
    struct ImportResult {
        fileprivate(set) var destinations: [String: URL] = [:]
        fileprivate(set) var created: [URL] = []
        var reusedCount: Int { destinations.count - created.count }
        var firstFile: String? {
            destinations.keys.sorted().first.flatMap { destinations[$0]?.lastPathComponent }
        }
    }

    /// Keys are literal paths from the user's selection. A path in imported
    /// JSON is never opened. /var and /private/var can name the same temp file.
    nonisolated static func importKey(_ path: String) -> String {
        path.hasPrefix("/private/var/") ? String(path.dropFirst(8)) : path
    }

    /// Idempotent for unchanged files. Even on case-sensitive disks never
    /// allow two imported names that differ only by case. Commit any linked
    /// workspace last. On failure remove only the unchanged files we created.
    func importWarriors(
        _ selection: RedcodeSelection,
        commit: (ImportResult) throws -> Void = { _ in }
    ) throws -> ImportResult {
        var result = ImportResult()
        guard !selection.files.isEmpty else {
            try commit(result)
            return result
        }
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let contents = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        var byName = Dictionary(grouping: contents) { $0.lastPathComponent.lowercased() }
        var created: [(URL, Data)] = []
        var claimed = Set<String>()
        do {
            for file in selection.files {
                let key = Self.importKey(file.path)
                guard result.destinations[key] == nil else { continue }
                var stem = (file.name as NSString).deletingPathExtension
                var suffix = 1
                while true {
                    // Leave room for the suffix even at the filename limit.
                    let tail = "-\(suffix).red"
                    if suffix > 1 {
                        while !stem.isEmpty && stem.utf8.count + tail.utf8.count > 255 { stem.removeLast() }
                        if stem.isEmpty { stem = "untitled" }
                    }
                    let name = suffix == 1 ? file.name : stem + tail
                    let folded = name.lowercased()
                    suffix += 1
                    if claimed.contains(folded) { continue }
                    let target: URL
                    if let existing = byName[folded] {
                        guard existing.count == 1, let url = existing.first, contains(url),
                              (try? RedcodeSelection.read(url, limit: RedcodeSelection.fileLimit)) == file.data
                        else { continue }
                        target = url
                    } else {
                        target = folder.appendingPathComponent(name, isDirectory: false)
                        guard contains(target) else { throw SaveError.outsideLibrary }
                        try file.data.write(to: target, options: .withoutOverwriting)
                        created.append((target, file.data))
                        result.created.append(target)
                        byName[folded] = [target]
                    }
                    claimed.insert(folded)
                    result.destinations[key] = target
                    break
                }
            }
            try commit(result)
        } catch {
            for (url, bytes) in created where contains(url) &&
                    (try? RedcodeSelection.read(url, limit: RedcodeSelection.fileLimit)) == bytes {
                _ = unlink(url.path)
            }
            throw error
        }
        refresh()
        return result
    }
}
