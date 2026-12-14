import CryptoKit
import Darwin
import Foundation

// FORK-PERSONALISATION: IDE C3b — a memory can carry the files it rests on,
// each pinned to the content it had when the record was saved (owner,
// 2026-12-14). Nothing here writes: a source is read to be fingerprinted and
// read again to be judged, and the memory stays the agent's own note.

/// One file a memory rests on: a path inside the project the record belongs
/// to, and, when it was pinned, the content fingerprint the record was
/// written against.
public struct MemorySource: Codable, Equatable, Sendable {
    /// The file's path relative to the project folder, `/`-separated.
    public let path: String
    /// `sha256:<hex>` of the whole file when the record was saved; nil when
    /// the record names a file without pinning its content.
    public let contentHash: String?
    /// The line the record points at, when it points at one.
    public let line: Int?
    /// The symbol the record is about, when it names one.
    public let symbol: String?

    public init(path: String, contentHash: String? = nil, line: Int? = nil, symbol: String? = nil) {
        self.path = path
        self.contentHash = contentHash
        self.line = line
        self.symbol = symbol
    }

    /// At most this many sources in one record.
    public static let maximumSources = 8
    /// At most this many bytes of paths in one record.
    public static let maximumPathBytes = 2048
    /// A file larger than this is not fingerprinted: "not known", never
    /// "unchanged".
    public static let maximumFileBytes = 4 << 20

    /// Whether `path` may be a source's: inside the project, spelled
    /// relatively, with no NUL and no `.` or `..` component.
    public static func isSafePath(_ path: String) -> Bool {
        guard !path.isEmpty, path.utf8.count <= 512, !path.utf8.contains(0),
              !path.hasPrefix("/"), !path.hasPrefix("~")
        else { return false }
        return !path.split(separator: "/", omittingEmptySubsequences: false).contains { $0 == "." || $0 == ".." }
    }

    /// Whether `hash` is one this store wrote: `sha256:` and 64 lowercase
    /// hex digits.
    public static func isValidHash(_ hash: String) -> Bool {
        guard hash.hasPrefix("sha256:"), hash.utf8.count == 7 + 64 else { return false }
        return hash.utf8.dropFirst(7).allSatisfy { byte in
            (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102)
        }
    }

    /// `sha256:<hex>` of the whole file at `path`; nil when it is not a
    /// regular file, cannot be read, or is larger than `maximumFileBytes`.
    public static func digest(ofFileAt path: String) -> String? {
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size >= 0,
              info.st_size <= maximumFileBytes
        else { return nil }
        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        var total = 0
        while true {
            let got = read(descriptor, &buffer, buffer.count)
            if got < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if got == 0 { break }
            total += got
            guard total <= maximumFileBytes else { return nil }
            hasher.update(data: Data(buffer[0 ..< got]))
        }
        return "sha256:" + hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Whether the file still holds what the record was written against.
    /// The decision is the fingerprint alone: a file whose content changed is
    /// `stale` even when the symbol or the line is still there, one that is
    /// not there is `gone`, and one that cannot be read — or whose path
    /// leaves `rootPath`, by a link or by its spelling — is `unknown`, which
    /// is never "still current".
    public func state(inRoot rootPath: String) -> MemorySourceState {
        guard let contentHash else { return .unpinned }
        guard Self.isSafePath(path) else { return .unknown }
        guard let realRoot = CanonicalPath.resolve(rootPath) else { return .unknown }
        let joined = realRoot.hasSuffix("/") ? realRoot + path : realRoot + "/" + path
        guard let real = CanonicalPath.resolve(joined) else {
            var info = stat()
            return lstat(joined, &info) == 0 ? .unknown : .gone
        }
        guard CanonicalPath.isCanonical(real, inside: realRoot) else { return .unknown }
        guard let digest = Self.digest(ofFileAt: real) else { return .unknown }
        return digest == contentHash ? .current : .stale
    }
}

/// What a source says now, four answers plus the one that says nothing was
/// pinned, so "not known" is never read as "still true".
public enum MemorySourceState: String, Codable, Equatable, Sendable {
    /// The file is there and holds the content that was pinned.
    case current
    /// The file is there and its content has changed since the pin.
    case stale
    /// The file is not there any more.
    case gone
    /// The record names the file without pinning content: nothing to compare.
    case unpinned
    /// The file cannot be read, or its path leaves the project.
    case unknown
}

public struct MemoryRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let body: String
    /// Nil for preferences shared by all chats; otherwise the stable project identity.
    public let projectID: String?
    /// "memory" (default, durable fact/preference) or "handoff" (work-in-progress state).
    public let kind: String?
    /// For handoff: "active" or "done".
    public let status: String?
    /// For handoff: files affected.
    public let affectedFiles: [String]?
    /// For handoff: commit hash.
    public let commit: String?
    /// For handoff: next steps.
    public let nextSteps: [String]?
    /// The files the record rests on, each pinned to the content it had when
    /// the record was saved. Optional, so a record an earlier build wrote
    /// still reads.
    public let sources: [MemorySource]?

    public init(
        id: String = UUID().uuidString.lowercased(),
        title: String,
        body: String,
        projectID: String? = nil,
        kind: String? = nil,
        status: String? = nil,
        affectedFiles: [String]? = nil,
        commit: String? = nil,
        nextSteps: [String]? = nil,
        sources: [MemorySource]? = nil,
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.projectID = projectID
        self.kind = kind
        self.status = status
        self.affectedFiles = affectedFiles
        self.commit = commit
        self.nextSteps = nextSteps
        self.sources = sources
    }
}

public struct MemorySnapshot: Codable, Equatable, Sendable {
    public let revision: String
    public let records: [MemoryRecord]

    public func forProject(_ projectID: String) -> MemorySnapshot {
        MemorySnapshot(revision: revision, records: records.filter { $0.projectID == nil || $0.projectID == projectID })
    }
}

public enum MemoryStoreError: Error, Equatable {
    case changed
    case invalidContent
    case full
    case unsafeFile
}

/// One disk authority shared by the app and every agent process. No cached
/// snapshot is ever written back: every mutation locks, rereads and compares
/// the supplied revision, including creations after a user deleted a record.
public struct MemoryStore: Sendable {
    public static let maximumRecords = 64
    public static let maximumContentBytes = 32768
    private static let maximumFileBytes = 262_144
    private let root: URL

    public init(root: URL) {
        self.root = root
    }

    public func read() throws -> MemorySnapshot {
        try locked { directory in try read(in: directory) }
    }

    @discardableResult
    public func save(
        _ record: MemoryRecord,
        replacing existingID: String? = nil,
        revision: String,
    ) throws -> MemorySnapshot {
        try locked { directory in
            var snapshot = try read(in: directory)
            guard snapshot.revision == revision else { throw MemoryStoreError.changed }
            var records = snapshot.records
            let normalized = MemoryRecord(
                id: record.id,
                title: record.title.trimmingCharacters(in: .whitespacesAndNewlines),
                body: record.body.trimmingCharacters(in: .whitespacesAndNewlines),
                projectID: record.projectID,
                kind: record.kind,
                status: record.status,
                affectedFiles: record.affectedFiles,
                commit: record.commit,
                nextSteps: record.nextSteps,
                sources: record.sources,
            )
            if let existingID {
                guard existingID == record.id, let index = records.firstIndex(where: { $0.id == existingID }),
                      records[index].projectID == record.projectID else { throw MemoryStoreError.changed }
                records[index] = normalized
            } else {
                guard !records.contains(where: { $0.id == record.id }) else { throw MemoryStoreError.changed }
                records.append(normalized)
            }
            try validate(records)
            snapshot = MemorySnapshot(revision: UUID().uuidString.lowercased(), records: records)
            try write(snapshot, in: directory)
            return snapshot
        }
    }

    @discardableResult
    public func delete(id: String, revision: String) throws -> MemorySnapshot {
        try locked { directory in
            let previous = try read(in: directory)
            guard previous.revision == revision, previous.records.contains(where: { $0.id == id }) else {
                throw MemoryStoreError.changed
            }
            let snapshot = MemorySnapshot(
                revision: UUID().uuidString.lowercased(),
                records: previous.records.filter { $0.id != id },
            )
            try write(snapshot, in: directory)
            return snapshot
        }
    }

    private func validate(_ records: [MemoryRecord]) throws {
        guard records.count <= Self.maximumRecords,
              records.reduce(0, { $0 + $1.title.utf8.count + $1.body.utf8.count }) <= Self.maximumContentBytes
        else {
            throw MemoryStoreError.full
        }
        guard Set(records.map(\.id)).count == records.count else { throw MemoryStoreError.invalidContent }
        for record in records {
            guard UUID(uuidString: record.id) != nil,
                  !record.title.isEmpty,
                  !record.body.isEmpty,
                  !record.title.contains(where: \.isNewline),
                  !record.title.utf8.contains(0), !record.body.utf8.contains(0),
                  record.projectID.map({ !$0.isEmpty && $0.utf8.count <= 255 && !$0.utf8.contains(0) }) ?? true
            else {
                throw MemoryStoreError.invalidContent
            }
            try Self.validate(record.sources)
        }
    }

    /// A record's sources: inside the project, at most
    /// `MemorySource.maximumSources` of them, each with a path, and a
    /// fingerprint when it has one, that this store could have written.
    private static func validate(_ sources: [MemorySource]?) throws {
        guard let sources else { return }
        guard sources.count <= MemorySource.maximumSources,
              sources.reduce(0, { $0 + $1.path.utf8.count }) <= MemorySource.maximumPathBytes,
              Set(sources.map(\.path)).count == sources.count
        else {
            throw MemoryStoreError.invalidContent
        }
        for source in sources {
            guard MemorySource.isSafePath(source.path),
                  source.contentHash.map(MemorySource.isValidHash) ?? true,
                  source.line.map({ $0 > 0 && $0 <= 10_000_000 }) ?? true,
                  source.symbol.map({ !$0.isEmpty && $0.utf8.count <= 200 && !$0.utf8.contains(0) && !$0.contains(where: \.isNewline) }) ?? true
            else {
                throw MemoryStoreError.invalidContent
            }
        }
    }

    private func locked<T>(_ operation: (Int32) throws -> T) throws -> T {
        guard let canonical = CanonicalPath.resolve(root.path) else { throw MemoryStoreError.unsafeFile }
        var info = stat()
        guard lstat(root.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { throw MemoryStoreError.unsafeFile }
        let directory = open(canonical, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw posixError() }
        defer { close(directory) }
        var opened = stat()
        guard fstat(directory, &opened) == 0, info.st_dev == opened.st_dev, info.st_ino == opened.st_ino else {
            throw MemoryStoreError.unsafeFile
        }
        let lock = openat(directory, "memories.lock", O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
        guard lock >= 0 else { throw posixError() }
        defer { close(lock) }
        try checkRegular(lock)
        guard flock(lock, LOCK_EX) == 0 else { throw posixError() }
        defer { flock(lock, LOCK_UN) }
        return try operation(directory)
    }

    private func read(in directory: Int32) throws -> MemorySnapshot {
        let descriptor = openat(directory, "memories.json", O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if descriptor < 0 {
            if errno == ENOENT {
                return MemorySnapshot(revision: "empty", records: [])
            }
            throw posixError()
        }
        defer { close(descriptor) }
        try checkRegular(descriptor)
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        let data = try handle.read(upToCount: Self.maximumFileBytes + 1) ?? Data()
        guard data.count <= Self.maximumFileBytes else { throw MemoryStoreError.full }
        let snapshot = try JSONDecoder().decode(MemorySnapshot.self, from: data)
        guard UUID(uuidString: snapshot.revision) != nil else { throw MemoryStoreError.invalidContent }
        try validate(snapshot.records)
        return snapshot
    }

    private func write(_ snapshot: MemorySnapshot, in directory: Int32) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(snapshot)
        guard data.count <= Self.maximumFileBytes else { throw MemoryStoreError.full }
        let temporary = ".memories-\(UUID().uuidString).tmp"
        let descriptor = openat(directory, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw posixError() }
        defer { close(descriptor); unlinkat(directory, temporary, 0) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        try handle.write(contentsOf: data)
        guard fsync(descriptor) == 0, renameat(directory, temporary, directory, "memories.json") == 0, fsync(directory) == 0 else { throw posixError() }
    }

    private func checkRegular(_ descriptor: Int32) throws {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw posixError() }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_uid == geteuid(), info.st_mode & 0o022 == 0 else { throw MemoryStoreError.unsafeFile }
    }

    private func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
