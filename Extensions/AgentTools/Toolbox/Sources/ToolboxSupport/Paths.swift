import Darwin
import Foundation
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif

/// A file or directory, as `stat` sees it, without following a final symlink.
public struct FileInfo {
    public var exists = false
    public var isRegularFile = false
    public var isDirectory = false
    public var isSymlink = false
    public var isExecutable = false
    public var size = 0
    public var mode: mode_t = 0
    public var owner: uid_t = 0
}

public enum Paths {
    /// `realpath(3)`, so a decision about a path is made about the one path
    /// the system will open. Rejects an embedded NUL first: `realpath` would
    /// see a shorter name than the caller meant.
    public static func canonical(_ path: String) throws -> String {
        guard !path.contains("\0") else {
            throw PathsError.unresolvable(path, "the path holds a NUL byte")
        }
        guard let resolved = path.withCString({ realpath($0, nil) }) else {
            throw PathsError.unresolvable(path, String(cString: strerror(errno)))
        }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    public static func info(_ path: String) -> FileInfo {
        var status = stat()
        var result = FileInfo()
        guard lstat(path, &status) == 0 else { return result }
        result.exists = true
        let kind = status.st_mode & S_IFMT
        result.isRegularFile = kind == S_IFREG
        result.isDirectory = kind == S_IFDIR
        result.isSymlink = kind == S_IFLNK
        result.isExecutable = status.st_mode & S_IXUSR != 0
        result.size = Int(status.st_size)
        result.mode = status.st_mode
        result.owner = status.st_uid
        return result
    }

    public static func isDirectory(_ path: String) -> Bool {
        info(path).isDirectory
    }

    public static func isRegularFile(_ path: String) -> Bool {
        info(path).isRegularFile
    }

    public static func byteCount(_ path: String) throws -> Int {
        let file = info(path)
        guard file.exists, file.isRegularFile else {
            throw PathsError.unresolvable(path, "not a regular file")
        }
        return file.size
    }

    /// A short, readable reason for a failed path operation.
    public static func describe(_ error: Error) -> String {
        (error as? PathsError)?.reason ?? "\(error)"
    }

    /// `0755`, the way a package listing shows a mode.
    public static func describe(mode: mode_t) -> String {
        let bits: [(mode_t, Character)] = [
            (S_IRUSR, "r"), (S_IWUSR, "w"), (S_IXUSR, "x"),
            (S_IRGRP, "r"), (S_IWGRP, "w"), (S_IXGRP, "x"),
            (S_IROTH, "r"), (S_IWOTH, "w"), (S_IXOTH, "x")
        ]
        return String(bits.map { mode & $0.0 != 0 ? $0.1 : "-" })
    }
}

public enum PathsError: Error, CustomStringConvertible {
    case unresolvable(String, String)

    public var reason: String {
        switch self {
        case let .unresolvable(path, why): "\(path): \(why)"
        }
    }

    public var description: String {
        reason
    }
}
