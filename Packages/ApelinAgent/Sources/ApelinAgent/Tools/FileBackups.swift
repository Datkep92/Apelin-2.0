import CryptoKit
import Darwin
import Foundation

// FORK-PERSONALISATION: fail closed on damaged or foreign backup data, and never
// follow a link standing where the copies' folder (or a copy) should be — at any
// level below the anchor, not only the leaf — with the index's read–change–write
// under one lock, and with each listing of an open folder rewound to its start so
// the second one (the trim, after the copies of a path) reads the folder too
// (owner, 2026-12-13).
enum FileBackupError: Error, LocalizedError {
    case unavailable
    case corrupt
    case wrongPath
    /// The folder holding the recovery copies is not the folder this project
    /// asked for: a link or another file stands where it should be, and
    /// following it would reach another project's copies.
    case foreign

    var errorDescription: String? {
        switch self {
        case .unavailable: return "The recovery copy could not be kept; the project file was not changed."
        case .corrupt: return "The recovery copy or its index is damaged; it was left untouched."
        case .wrongPath: return "That recovery copy belongs to a different project file."
        case .foreign: return "The recovery copies' folder is not this project's; it was left untouched."
        }
    }
}

/// Copies of what a write replaces, kept outside the project so a rollback
/// never lands in the user's repository: `~/Documents/wiki.qaq.apelin/
/// backups/<project>/`, beside `Projects/`.
///
/// A copy's name carries what finds it again — `<epoch-ms>-<path hash>-
/// <content hash>-<name>` — so listing a file's copies is one folder read,
/// and a save of bytes already the newest copy is no save at all. The folder
/// keeps `limit` copies across every file of the project: a rollback reaches
/// the last few changes, not every change ever made, and a project with a
/// long session does not fill the device.
struct FileBackups: Sendable {
    /// Copies kept, newest first, across the project's files.
    static let limit = 60
    /// The largest file copied. A rollback of a bigger one is the user's,
    /// and copies of that size would fill the folder in a few writes.
    static let maxBytes = 8 * 1024 * 1024

    let directory: URL
    /// The trusted end of `directory`'s path. It is opened by path — what `~`,
    /// `Documents` and the preboot tree are made of is the system's business —
    /// and every level from here down to the store's own folder is opened
    /// without following a link.
    let anchor: URL

    init(directory: URL, anchor: URL) {
        self.directory = directory
        self.anchor = anchor
    }

    /// A store whose path the caller built: the anchor is worked out from the
    /// path itself, so a store under mobile's home — the app's own
    /// `~/Documents/wiki.qaq.apelin/backups/<project>` — is anchored at the
    /// home, and any other caller's (a test's, a probe's) at the folder its
    /// path was built under.
    init(directory: URL) {
        self.init(directory: directory, anchor: Self.anchor(for: directory))
    }

    /// The folder a project's copies go in.
    static func directory(for name: ProjectName, dataRoot: ApelinDataRoot = .current) -> URL {
        dataRoot.url
            .appendingPathComponent("backups", isDirectory: true)
            .appendingPathComponent(name.rawValue, isDirectory: true)
    }

    /// The levels from `anchor` down to `directory`, or nil when `directory` is
    /// not below `anchor` — a caller's mistake, never permission to read
    /// somewhere else. A level that is empty, `.` or `..` is refused too: it
    /// would leave the anchor the store was chosen for.
    private static func relative(_ directory: URL, to anchor: URL) -> [String]? {
        let head = anchor.pathComponents
        let full = directory.pathComponents
        guard full.count >= head.count, Array(full.prefix(head.count)) == head else { return nil }
        let levels = Array(full.dropFirst(head.count))
        guard !levels.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return nil }
        return levels
    }

    private static func anchor(for directory: URL) -> URL {
        // The app's own store, under mobile's home: the home is the trusted
        // end, so a link standing at `Documents`, `wiki.qaq.apelin`, `backups`
        // or the project's folder is refused.
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        for candidate in [home, home.resolvingSymlinksInPath()] where relative(directory, to: candidate) != nil {
            return candidate
        }
        // Anywhere else — a test's or a probe's own folder: the folder the
        // store's path was built under, two levels up from the store itself
        // (`<data root>/backups/<project>`), so a link standing where `backups`,
        // the project's folder or the store should be is refused while the
        // levels above belong to the caller. It is deliberately not `/`: the
        // path down from there may cross a system link — on this device `/var`
        // is `private/var` — and descending from `/` would refuse every store
        // the caller legitimately made.
        var anchor = directory
        for _ in 0 ..< 2 {
            let parent = anchor.deletingLastPathComponent()
            guard parent.pathComponents.count < anchor.pathComponents.count else { break }
            anchor = parent
        }
        return anchor
    }

    /// Opens the store's own folder, or nil when `missing` says a store that is
    /// not there yet is not an error. With `create`, the anchor is made by path
    /// first (it is the trusted end, above every level this refuses a link at)
    /// and the levels below it one at a time by `Folder`.
    private func openStore(_ missing: Bool = true, create: Bool = false) throws -> Folder? {
        if create { try FileManager.default.createDirectory(at: anchor, withIntermediateDirectories: true) }
        return try Folder(directory, anchor: anchor, missingAllowed: missing, create: create)
    }

    /// One saved copy, as the folder keeps it.
    struct Copy: Sendable, Hashable {
        var name: String
        /// When it was saved, read from its name rather than the file: the
        /// folder is copied around and a copy's own timestamps mean nothing.
        var savedAt: Date
        var bytes: Int
    }

    /// Saves `data` as the newest copy of `path`, a path shown relative to
    /// the project root. Answers the copy's name, or nil when the same bytes
    /// are already the newest verified copy of that path. An oversized or
    /// unreadable recovery copy is an error, never permission to overwrite.
    @discardableResult
    func save(_ data: Data, path: String, at date: Date = Date()) throws -> String? {
        guard data.count <= Self.maxBytes else { throw FileBackupError.unavailable }
        guard let folder = try openStore(false, create: true) else { throw FileBackupError.unavailable }
        defer { folder.close() }
        // Reading the index, writing a blob and writing the index back is one
        // thing: two saves that overlap would each write the whole index and
        // one of the two entries would be lost, and a rollback of a whole turn
        // would then miss a file that really changed. The prune that follows
        // belongs to the same lock.
        try folder.lock()
        // Validate the index before writing even a blob; corrupt evidence stays intact.
        let known = try manifest(in: folder)
        let digest = Self.hash(data)
        if let newest = try copies(of: path, in: folder).first, Self.parts(newest.name)?.contentHash == digest {
            _ = try load(newest, in: folder)
            return nil
        }
        var paths = known
        let name = "\(Self.milliseconds(date))-\(Self.hash(Data(path.utf8)))-\(digest)-\(Self.label(path))"
        try folder.write(data, to: name)
        paths[name] = path
        try writeManifest(paths, in: folder)
        try prune(in: folder)
        return name
    }

    /// The path each copy came from. A copy's own name carries only the
    /// path's hash, which cannot be read back, so a rollback of a whole turn
    /// needs this small index beside the copies.
    static let manifestName = "paths.json"

    func readManifest() throws -> [String: String] {
        guard let folder = try openStore() else { return [:] }
        defer { folder.close() }
        return try manifest(in: folder)
    }

    /// Every copy of `path`, newest first.
    func copies(of path: String) throws -> [Copy] {
        guard let folder = try openStore() else { return [] }
        defer { folder.close() }
        return try copies(of: path, in: folder)
    }

    /// Every copy in the folder, newest first.
    func all() throws -> [Copy] {
        guard let folder = try openStore() else { return [] }
        defer { folder.close() }
        return try all(in: folder)
    }

    /// The newest copy of `path` with its bytes.
    func newest(of path: String) throws -> (copy: Copy, data: Data)? {
        guard let folder = try openStore() else { return nil }
        defer { folder.close() }
        guard let copy = try copies(of: path, in: folder).first else { return nil }
        return (copy, try load(copy, in: folder))
    }

    /// One copy by its name, with its bytes; nil when the folder has none.
    func find(named name: String, for path: String? = nil) throws -> (copy: Copy, data: Data)? {
        // The argument is a leaf name, never a path, and must belong to the requested file.
        guard let parts = Self.parts(name) else { return nil }
        if let path, parts.pathHash != Self.hash(Data(path.utf8)) { throw FileBackupError.wrongPath }
        guard let folder = try openStore() else { return nil }
        defer { folder.close() }
        guard let data = try folder.read(name, limit: Self.maxBytes, missingAllowed: true) else { return nil }
        guard Self.hash(data) == parts.contentHash else { throw FileBackupError.corrupt }
        return (Copy(name: name, savedAt: Self.date(name), bytes: data.count), data)
    }

    func load(_ copy: Copy) throws -> Data {
        guard let folder = try openStore() else { throw FileBackupError.corrupt }
        defer { folder.close() }
        return try load(copy, in: folder)
    }

    /// Removes the copies past `limit`, oldest first.
    func prune() throws {
        guard let folder = try openStore() else { return }
        defer { folder.close() }
        try folder.lock()
        try prune(in: folder)
    }

    // MARK: - The folder, opened once

    /// One open folder, with every copy read and written through its
    /// descriptor rather than by path. Opening it is where a link is refused:
    /// `open(2)` follows a symbolic link in a *parent* component, so a path
    /// like `<store>/paths.json` answered with whatever a linked store pointed
    /// at — another project's copies — while `O_NOFOLLOW` on the leaf only ever
    /// refused a link standing for the leaf itself. So the folder is reached
    /// from the anchor one component at a time, each with `O_DIRECTORY` and
    /// `O_NOFOLLOW` and each opened against the last descriptor held, and
    /// `openat`/`renameat`/`unlinkat` under it make every read and write land
    /// in the folder this process opened, or nowhere at all.
    private struct Folder {
        let descriptor: Int32

        /// Opens `directory` from `anchor` down, refusing a link at any level.
        /// A caller allowed to find nothing gets nil only for a folder that is
        /// not there; a folder that is something else — a file, a link, or a
        /// level that is not below the anchor — is refused.
        init?(_ directory: URL, anchor: URL, missingAllowed: Bool = false, create: Bool = false) throws {
            guard let levels = FileBackups.relative(directory, to: anchor), !levels.isEmpty else {
                throw FileBackupError.foreign
            }
            var current = Darwin.open(anchor.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            guard current >= 0 else {
                throw errno == ENOENT && missingAllowed ? FileBackupError.unavailable : FileBackupError.foreign
            }
            for level in levels {
                var next = openat(current, level, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                if next < 0, errno == ENOENT, create {
                    // One level, made under the descriptor this process already
                    // holds: never a path the store may have moved under.
                    _ = mkdirat(current, level, 0o755)
                    next = openat(current, level, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                }
                if next < 0 {
                    let code = errno
                    _ = Darwin.close(current)
                    if code == ENOENT, missingAllowed { return nil }
                    throw code == ENOENT ? FileBackupError.unavailable : FileBackupError.foreign
                }
                _ = Darwin.close(current)
                current = next
            }
            self.descriptor = current
        }

        func close() {
            _ = Darwin.close(descriptor)
        }

        /// Holds the folder while the index is read, changed and written back,
        /// so two saves cannot lose each other's entry. Released when the
        /// folder closes, which every caller does in a `defer`.
        func lock() throws {
            guard flock(descriptor, LOCK_EX) == 0 else { throw FileBackupError.unavailable }
        }

        /// One leaf inside, read through the folder's own descriptor: never a
        /// symlink, FIFO, device or an unbounded blob.
        func read(_ name: String, limit: Int, missingAllowed: Bool = false) throws -> Data? {
            let file = openat(descriptor, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
            if file < 0 {
                if missingAllowed, errno == ENOENT { return nil }
                throw FileBackupError.corrupt
            }
            defer { _ = Darwin.close(file) }
            var info = stat()
            guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_nlink == 1, info.st_size >= 0, info.st_size <= limit
            else { throw FileBackupError.corrupt }
            let handle = FileHandle(fileDescriptor: file, closeOnDealloc: false)
            let data = try handle.read(upToCount: limit + 1) ?? Data()
            guard data.count <= limit else { throw FileBackupError.corrupt }
            return data
        }

        /// Every regular file inside, by name and size, newest name first.
        /// Nothing is followed: an entry that is a link or a special file is
        /// not a copy and is left out.
        ///
        /// A read of a folder shares its offset with the folder itself, and
        /// `save` lists this one twice — once for the copies of the path, once
        /// to trim — so the duplicate is rewound before it is read: without
        /// that, the trim reads an empty folder and the store grows without
        /// limit.
        func entries() throws -> [(name: String, bytes: Int)] {
            let duplicate = dup(descriptor)
            guard duplicate >= 0, lseek(duplicate, 0, SEEK_SET) >= 0,
                  let stream = fdopendir(duplicate)
            else {
                if duplicate >= 0 { _ = Darwin.close(duplicate) }
                throw FileBackupError.corrupt
            }
            defer { closedir(stream) }
            var found: [(name: String, bytes: Int)] = []
            while let entry = readdir(stream) {
                let name = withUnsafeBytes(of: &entry.pointee.d_name) { raw in
                    String(cString: raw.baseAddress!.assumingMemoryBound(to: CChar.self))
                }
                guard !name.hasPrefix("."), name != ".." else { continue }
                var info = stat()
                guard fstatat(descriptor, name, &info, Int32(AT_SYMLINK_NOFOLLOW)) == 0,
                      info.st_mode & S_IFMT == S_IFREG
                else { continue }
                found.append((name, Int(info.st_size)))
            }
            return found.sorted { $0.name > $1.name }
        }

        /// Writes one leaf into the folder: a temporary name inside it, then a
        /// rename inside it, so the bytes land in the folder this process
        /// opened even if the path was swapped for a link meanwhile.
        func write(_ data: Data, to name: String) throws {
            let temporary = ".\(name).\(getpid())-\(UInt32.random(in: UInt32.min ... UInt32.max))"
            let file = openat(descriptor, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
            guard file >= 0 else { throw FileBackupError.unavailable }
            do {
                var offset = 0
                var failed = false
                data.withUnsafeBytes { raw in
                    while offset < raw.count, !failed {
                        let written = Darwin.write(file, raw.baseAddress!.advanced(by: offset), raw.count - offset)
                        if written > 0 { offset += written } else { failed = true }
                    }
                }
                guard !failed, offset == data.count, fsync(file) == 0 else { throw FileBackupError.unavailable }
            } catch {
                _ = Darwin.close(file)
                _ = unlinkat(descriptor, temporary, 0)
                throw error
            }
            _ = Darwin.close(file)
            guard renameat(descriptor, temporary, descriptor, name) == 0 else {
                _ = unlinkat(descriptor, temporary, 0)
                throw FileBackupError.unavailable
            }
        }

        func remove(_ name: String) {
            _ = unlinkat(descriptor, name, 0)
        }
    }

    // MARK: - The folder's work, on one open folder

    private func manifest(in folder: Folder) throws -> [String: String] {
        guard let data = try folder.read(Self.manifestName, limit: Self.maxBytes, missingAllowed: true) else {
            guard try all(in: folder).isEmpty else { throw FileBackupError.corrupt }
            return [:]
        }
        let paths = try JSONDecoder().decode([String: String].self, from: data)
        guard paths.allSatisfy({ name, path in
            Self.parts(name)?.pathHash == Self.hash(Data(path.utf8))
        }) else { throw FileBackupError.corrupt }
        return paths
    }

    private func writeManifest(_ paths: [String: String], in folder: Folder) throws {
        try folder.write(try JSONEncoder().encode(paths), to: Self.manifestName)
    }

    private func all(in folder: Folder) throws -> [Copy] {
        try folder.entries().compactMap { entry in
            guard Self.parts(entry.name) != nil else { return nil }
            return Copy(name: entry.name, savedAt: Self.date(entry.name), bytes: entry.bytes)
        }
    }

    private func copies(of path: String, in folder: Folder) throws -> [Copy] {
        let hash = Self.hash(Data(path.utf8))
        return try all(in: folder).filter { Self.parts($0.name)?.pathHash == hash }
    }

    private func load(_ copy: Copy, in folder: Folder) throws -> Data {
        guard let parts = Self.parts(copy.name),
              let data = try folder.read(copy.name, limit: Self.maxBytes),
              Self.hash(data) == parts.contentHash
        else { throw FileBackupError.corrupt }
        return data
    }

    private func prune(in folder: Folder) throws {
        let kept = try all(in: folder)
        guard kept.count > Self.limit else { return }
        for copy in kept[Self.limit...] {
            folder.remove(copy.name)
        }
        var paths = try manifest(in: folder)
        let names = Set(kept[..<Self.limit].map(\.name))
        paths = paths.filter { names.contains($0.key) }
        try? writeManifest(paths, in: folder)
    }

    // MARK: - Names

    /// A copy's name, read from the left: the epoch, the path's hash, the
    /// content's hash, then the file's own name, which may hold hyphens too.
    static func parts(_ name: String) -> (epoch: Int, pathHash: String, contentHash: String, label: String)? {
        let fields = name.split(separator: "-", maxSplits: 3, omittingEmptySubsequences: false)
        guard fields.count == 4, let epoch = Int(fields[0]),
              fields[1].count == hashLength, fields[2].count == hashLength,
              // The label is the rest of the name and is the one field a
              // caller can fill: a slash in it would name a file outside the
              // folder, so a name carrying one is no copy of ours.
              !fields[3].contains("/")
        else { return nil }
        return (epoch, String(fields[1]), String(fields[2]), String(fields[3]))
    }

    static func date(_ name: String) -> Date {
        guard let parts = parts(name) else { return .distantPast }
        return Date(timeIntervalSince1970: Double(parts.epoch) / 1000)
    }

    private static func milliseconds(_ date: Date) -> Int {
        Int(date.timeIntervalSince1970 * 1000)
    }

    /// The file's own name, made safe for a file name: everything outside
    /// letters, digits, `.`, `_` and `-` becomes `_`.
    private static func label(_ path: String) -> String {
        let last = path.split(separator: "/").last.map(String.init) ?? "file"
        let safe = last.unicodeScalars.map { scalar -> Character in
            let ok = CharacterSet.alphanumerics.contains(scalar) || ".-_".unicodeScalars.contains(scalar)
            return ok ? Character(scalar) : "_"
        }
        return String(String(safe).prefix(60))
    }

    /// Half of a SHA-256, in hex: two revisions of one file do not collide,
    /// and a name stays short enough to read in a tool's result.
    static let hashLength = 16

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(hashLength / 2).map { String(format: "%02x", $0) }.joined()
    }
}
