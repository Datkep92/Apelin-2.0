import enum ApelinCore.CanonicalPath
import Foundation

public enum PathPolicyError: Error, Equatable, LocalizedError {
    case invalidProjectName(String)
    case embeddedNUL
    case emptyPath
    case rootUnavailable(String)
    case outsideRoot(String)
    case symlinkRefused(String)
    case notFound(String)
    case notAFile(String)
    case notADirectory(String)
    case alreadyExists(String)
    case conflict(String)
    case gitDirectory(String)
    case io(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidProjectName(name): "'\(name)' is not a valid project name"
        case .embeddedNUL: "path contains a NUL byte"
        case .emptyPath: "path is empty"
        case let .rootUnavailable(path): "root \(path) is not available"
        case let .outsideRoot(path): "\(path) is outside the project"
        case let .symlinkRefused(path): "\(path) is a symbolic link; it is not written through"
        case let .notFound(path): "\(path) does not exist"
        case let .notAFile(path): "\(path) is not a regular file"
        case let .notADirectory(path): "\(path) is not a directory"
        case let .alreadyExists(path): "\(path) already exists"
        case let .conflict(path):
            "\(path) changed while it was being written; the revision already there is kept, so read it again and retry"
        case let .gitDirectory(path):
            "\(path) is in a git directory; the file tools do not write there, the git operations do"
        case let .io(message): message
        }
    }
}

/// A directory that file operations may not leave.
///
/// Every decision is made on canonical paths: `realpath(3)` first, then a
/// component-wise prefix comparison against the root's own realpath. A NUL
/// is rejected before anything else. Writes never follow a symbolic link in
/// the final component, and the parent is re-checked immediately before the
/// file is created. Nothing is written in a repository's git directory.
public struct ScopedRoot: Sendable, Hashable {
    /// The root's realpath.
    public let path: String
    let components: [String]
    /// Called once for each walk of the project for `.git` files
    /// (`GitDirectoryGuard.swift`), so a test can hold a write to one; nil
    /// in the worker. Not part of the root's identity.
    var onGitWalk: (@Sendable () -> Void)?

    public init(_ url: URL) throws {
        let raw = url.path
        guard !CanonicalPath.containsNUL(raw) else { throw PathPolicyError.embeddedNUL }
        guard let real = CanonicalPath.resolve(raw) else { throw PathPolicyError.rootUnavailable(raw) }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: real, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw PathPolicyError.notADirectory(raw)
        }
        path = real
        components = Self.split(real)
    }

    // MARK: - Resolution

    /// The canonical path of an existing item inside the root. `relative` may
    /// also be an absolute path, which must then resolve inside the root.
    public func resolveExisting(_ relative: String) throws -> String {
        let joined = try join(relative)
        guard let real = CanonicalPath.resolve(joined) else { throw PathPolicyError.notFound(relative) }
        guard contains(real) else { throw PathPolicyError.outsideRoot(relative) }
        return real
    }

    /// The path a new or replaced file will have, with every existing
    /// ancestor canonicalised and checked, and the missing remainder made of
    /// plain components only. Refuses a final component that is a symbolic
    /// link or a directory, and a path in a git directory.
    public func resolveForWrite(_ relative: String) throws -> WriteTarget {
        try resolveForWrite(relative, findingGitPointers: true)
    }

    /// As `resolveForWrite(_:)`; without `findingGitPointers` the project
    /// is not walked for `.git` files elsewhere (`GitDirectoryGuard.swift`),
    /// and `commit` walks it instead.
    func resolveForWrite(_ relative: String, findingGitPointers: Bool) throws -> WriteTarget {
        let joined = try join(relative)
        let parts = Self.split(joined)
        guard !parts.isEmpty else { throw PathPolicyError.emptyPath }

        // Longest existing prefix (lstat, so a dangling link still counts as
        // existing and is then canonicalised — or refused — below).
        var existingCount = 0
        for count in stride(from: parts.count, through: 0, by: -1) {
            let candidate = "/" + parts.prefix(count).joined(separator: "/")
            var info = stat()
            if lstat(candidate, &info) == 0 {
                existingCount = count; break
            }
        }
        let existingPrefix = "/" + parts.prefix(existingCount).joined(separator: "/")
        let remainder = Array(parts.dropFirst(existingCount))
        for component in remainder where component == "." || component == ".." {
            throw PathPolicyError.outsideRoot(relative)
        }

        if remainder.isEmpty {
            // The target itself exists.
            var info = stat()
            guard lstat(existingPrefix, &info) == 0 else { throw PathPolicyError.notFound(relative) }
            if (info.st_mode & S_IFMT) == S_IFLNK {
                throw PathPolicyError.symlinkRefused(relative)
            }
            guard (info.st_mode & S_IFMT) == S_IFREG else { throw PathPolicyError.notAFile(relative) }
            let parent = (existingPrefix as NSString).deletingLastPathComponent
            guard let realParent = CanonicalPath.resolve(parent), contains(realParent) else {
                throw PathPolicyError.outsideRoot(relative)
            }
            let final = (realParent as NSString).appendingPathComponent((existingPrefix as NSString).lastPathComponent)
            guard contains(final) else { throw PathPolicyError.outsideRoot(relative) }
            try refuseGitPath(final, requested: relative)
            return try WriteTarget(
                root: self,
                parent: realParent,
                missingDirectories: [],
                fileName: (final as NSString).lastPathComponent,
                exists: true,
                gitPointers: findingGitPointers ? gitPointers(refusing: final, requested: relative) : nil,
            )
        }

        guard let realExisting = CanonicalPath.resolve(existingPrefix), contains(realExisting) else {
            throw PathPolicyError.outsideRoot(relative)
        }
        var info = stat()
        guard stat(realExisting, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR else {
            throw PathPolicyError.notADirectory(existingPrefix)
        }
        let final = ([realExisting] + remainder).joined(separator: "/")
        try refuseGitPath(final, requested: relative)
        return try WriteTarget(
            root: self,
            parent: realExisting,
            missingDirectories: Array(remainder.dropLast()),
            fileName: remainder.last!,
            exists: false,
            gitPointers: findingGitPointers ? gitPointers(refusing: final, requested: relative) : nil,
        )
    }

    public static func == (lhs: ScopedRoot, rhs: ScopedRoot) -> Bool {
        lhs.path == rhs.path
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(path)
    }

    /// `true` when `canonical` (already a realpath) is the root or below it.
    public func contains(_ canonical: String) -> Bool {
        CanonicalPath.isCanonical(canonical, inside: path)
    }

    /// `canonical` relative to the root, `"."` for the root itself.
    public func relative(_ canonical: String) -> String {
        let parts = Self.split(canonical)
        guard contains(canonical) else { return canonical }
        let rest = parts.dropFirst(components.count)
        return rest.isEmpty ? "." : rest.joined(separator: "/")
    }

    // MARK: - Helpers

    private func join(_ relative: String) throws -> String {
        guard !CanonicalPath.containsNUL(relative) else { throw PathPolicyError.embeddedNUL }
        let trimmed = relative.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return path }
        if trimmed.hasPrefix("/") {
            return trimmed
        }
        if trimmed.hasPrefix("~") {
            throw PathPolicyError.outsideRoot(relative)
        }
        return (path as NSString).appendingPathComponent(trimmed)
    }

    static func split(_ path: String) -> [String] {
        path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    }
}

/// A checked destination for a file write. `commit` re-checks the parent,
/// makes the missing directories one level at a time without following a
/// link, writes a temporary file beside the target and renames it into place.
public struct WriteTarget: Sendable {
    public let root: ScopedRoot
    public let parent: String
    public let missingDirectories: [String]
    public let fileName: String
    public let exists: Bool
    /// The project walk `resolveForWrite` made, so `commit` does not walk
    /// again; nil when it was resolved without one.
    let gitPointers: GitPointers?

    public var finalPath: String {
        var path = parent
        for directory in missingDirectories {
            path = (path as NSString).appendingPathComponent(directory)
        }
        return (path as NSString).appendingPathComponent(fileName)
    }

    /// Writes `data`. With `exclusive`, fails if the file appeared meanwhile.
    public func commit(_ data: Data, exclusive: Bool) throws {
        let staged = try stage(data, refusingExisting: exclusive)
        if exclusive {
            try create(staged)
        } else {
            try replace(staged)
        }
    }

    /// FORK-PERSONALISATION: publish only over the file that was read
    /// (Datkep92, 2026-12-13).
    ///
    /// `replaced` is the whole of the bytes the caller based this write on.
    /// With it, the name takes the new bytes only if the file still holds
    /// exactly those, so a writer that got there between the read and the
    /// write keeps its revision and the call is refused with `conflict`.
    /// Without it the file is created, and one that appeared meanwhile is
    /// refused rather than replaced.
    ///
    /// Check and publication are one step. `renameatx_np`'s `RENAME_SWAP`
    /// exchanges the two names in a single syscall, the displaced file is read
    /// back from the temporary and compared, and when it is not what the
    /// caller based on, a second swap puts it back exactly. No lock and no
    /// second hash: the bytes that were in the way decide, and they are never
    /// destroyed.
    public func commit(_ data: Data, replacing replaced: Data?) throws {
        let staged = try stage(data, refusingExisting: false)
        guard let replaced else {
            try create(staged)
            return
        }
        guard exchange(staged) == 0 else {
            let failure = errno
            unlink(staged.temporary)
            if failure == ENOENT || failure == ENOTDIR {
                throw PathPolicyError.conflict(root.relative(staged.target))
            }
            throw PathPolicyError.io(
                "could not replace \(root.relative(staged.target)): \(String(cString: strerror(failure)))",
            )
        }
        // The name holds what was written; the temporary holds what was there.
        if Self.holds(replaced, at: staged.temporary) {
            unlink(staged.temporary)
            return
        }
        guard exchange(staged) == 0 else {
            throw PathPolicyError.io(
                "could not put back \(root.relative(staged.target)): the bytes already there are kept in \(staged.temporary)",
            )
        }
        unlink(staged.temporary)
        throw PathPolicyError.conflict(root.relative(staged.target))
    }

    /// A file written beside its target and not yet under the name.
    private struct Staged {
        let target: String
        let temporary: String
    }

    /// Writes `data` to a temporary file beside the target, with every check a
    /// publication makes: the parent canonical and inside the root, no git
    /// path, each missing directory made, the target regular if it exists, and
    /// the target's own mode. The caller publishes it.
    private func stage(_ data: Data, refusingExisting: Bool) throws -> Staged {
        guard let realParent = CanonicalPath.resolve(parent), realParent == parent, root.contains(realParent) else {
            throw PathPolicyError.outsideRoot(parent)
        }
        // The path again here: a .git file may have appeared on it since the
        // target was resolved. The walk's answer is the one resolution made.
        let requested = root.relative(finalPath)
        try root.refuseGitPath(finalPath, requested: requested)
        if let gitPointers {
            try gitPointers.refuse(finalPath, requested: requested)
        } else {
            _ = try root.gitPointers(refusing: finalPath, requested: requested)
        }
        var directory = parent
        for component in missingDirectories {
            directory = (directory as NSString).appendingPathComponent(component)
            if mkdir(directory, 0o755) != 0, errno != EEXIST {
                throw PathPolicyError.io(
                    "could not create \(root.relative(directory)): \(String(cString: strerror(errno)))",
                )
            }
            var info = stat()
            guard lstat(directory, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR else {
                throw PathPolicyError.symlinkRefused(root.relative(directory))
            }
        }
        let target = (directory as NSString).appendingPathComponent(fileName)

        var mode: mode_t = 0o644
        var existing = stat()
        if lstat(target, &existing) == 0 {
            if refusingExisting {
                throw PathPolicyError.alreadyExists(root.relative(target))
            }
            if (existing.st_mode & S_IFMT) == S_IFLNK {
                throw PathPolicyError.symlinkRefused(root.relative(target))
            }
            guard (existing.st_mode & S_IFMT) == S_IFREG else { throw PathPolicyError.notAFile(root.relative(target)) }
            mode = existing.st_mode & 0o7777
        }

        let temporary = (directory as NSString).appendingPathComponent(".\(fileName).apelin-\(UUID().uuidString)")
        let fd = open(temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode)
        guard fd >= 0 else {
            throw PathPolicyError.io("could not write \(root.relative(target)): \(String(cString: strerror(errno)))")
        }
        var ok = true
        data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let written = write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if written <= 0 {
                    ok = false; return
                }
                offset += written
            }
        }
        if ok {
            fchmod(fd, mode)
        }
        close(fd)
        guard ok else {
            unlink(temporary)
            throw PathPolicyError.io("could not write \(root.relative(target))")
        }
        return Staged(target: target, temporary: temporary)
    }

    /// Publishes a file that was not there. `link(2)` fails when the name
    /// exists, so creation stays exclusive.
    private func create(_ staged: Staged) throws {
        let linked = link(staged.temporary, staged.target)
        let linkErrno = errno
        unlink(staged.temporary)
        guard linked != 0 else {
            if linkErrno == EEXIST {
                throw PathPolicyError.alreadyExists(root.relative(staged.target))
            }
            throw PathPolicyError.io(
                "could not create \(root.relative(staged.target)): \(String(cString: strerror(linkErrno)))",
            )
        }
    }

    private func replace(_ staged: Staged) throws {
        guard rename(staged.temporary, staged.target) != 0 else { return }
        let reason = String(cString: strerror(errno))
        unlink(staged.temporary)
        throw PathPolicyError.io("could not replace \(root.relative(staged.target)): \(reason)")
    }

    /// Whether the file at `path` holds exactly `expected`, opened without
    /// following a link; false as soon as a size or a byte differs, so a file
    /// that is not the one is never read in full.
    private static func holds(_ expected: Data, at path: String) -> Bool {
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size == expected.count
        else { return false }
        var offset = 0
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while offset < expected.count {
            let got = read(descriptor, &buffer, min(buffer.count, expected.count - offset))
            if got < 0 {
                if errno == EINTR { continue }
                return false
            }
            if got == 0 { return false }
            for index in 0 ..< got where buffer[index] != expected[offset + index] {
                return false
            }
            offset += got
        }
        return true
    }

    /// `RENAME_SWAP` (`sys/stdio.h`): the two names exchange their files.
    private static let exchangeFlag: UInt32 = 0x0000_0002
    /// `AT_FDCWD`: every name here is spelled out in full.
    private static let currentDirectory: Int32 = -2

    /// Exchanges the staged file and the target in one syscall, so the name
    /// holds the new bytes and the temporary holds what was there.
    private func exchange(_ staged: Staged) -> Int32 {
        staged.temporary.withCString { from in
            staged.target.withCString { to in
                renameatxNP(Self.currentDirectory, from, Self.currentDirectory, to, Self.exchangeFlag)
            }
        }
    }
}

/// `renameatx_np(fromDirectory, from, toDirectory, to, RENAME_SWAP)`, the one
/// call that makes a conditional publication atomic. In libSystem since iOS 10.
@_silgen_name("renameatx_np")
private func renameatxNP(
    _ fromDirectory: Int32,
    _ from: UnsafePointer<CChar>,
    _ toDirectory: Int32,
    _ to: UnsafePointer<CChar>,
    _ flags: UInt32,
) -> Int32
