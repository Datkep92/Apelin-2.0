import Foundation
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

/// One member of a .deb's control archive, read out of a temporary unpack that
/// is removed before this call returns.
public struct ControlMember {
    public var name = ""
    /// `-rw-r--r--`, the way `dpkg-deb -c` shows a mode.
    public var mode = ""
    public var owner = ""
    public var size = 0
    /// The whole file as text, when it is small enough and looks like text.
    public var text: String?

    public var firstLine: String? {
        guard let text else { return nil }
        return text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init)
    }
}

/// One entry of a .deb's data archive, as `dpkg-deb -c` prints it.
public struct DataEntry {
    public var mode = ""
    public var owner = ""
    public var size = 0
    public var path = ""
    /// Where a symlink points, when it is one.
    public var target: String?
    public var isDirectory = false
    public var isSymlink = false
}

/// Reading a .deb through the device's own `dpkg-deb`, which is the authority
/// on the format. Everything that needs unpacking happens in a temporary
/// directory that is removed afterwards: nothing is ever written into the
/// project or beside the package.
public enum DebArchive {
    /// The maintainer scripts dpkg runs, in the order it runs them.
    public static let maintainerScripts = ["preinst", "postinst", "prerm", "postrm"]

    static func tool() throws -> String {
        try Subprocess.require("dpkg-deb")
    }

    static func failure(_ deb: String, _ doing: String, _ result: SubprocessResult) -> ToolFailure {
        ToolFailure("dpkg-deb could not \(doing) \(deb): \(result.failureDescription)", code: .toolFailed)
    }

    /// The control fields asked for. A field the package does not carry is
    /// simply missing from the answer.
    public static func controlFields(of deb: String, fields: [String]) throws -> [String: String] {
        let result = try Subprocess.run(try tool(), ["-f", deb] + fields, timeout: 55)
        guard result.succeeded else { throw failure(deb, "read the control fields of", result) }
        return parseControlFields(result.standardOutput)
    }

    public static func parseControlFields(_ text: String) -> [String: String] {
        var fields: [String: String] = [:]
        var current: String?
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.hasPrefix(" ") || line.hasPrefix("\t") {
                // A folded continuation of the field above.
                if let key = current, let existing = fields[key] {
                    fields[key] = existing + " " + line.trimmingCharacters(in: .whitespaces)
                }
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[line.startIndex..<colon])
            guard !key.isEmpty, !key.contains(" "), !key.contains("\t") else { continue }
            current = key
            fields[key] = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        }
        return fields
    }

    /// Every entry of the data archive, directories and symlinks included.
    public static func dataEntries(of deb: String) throws -> [DataEntry] {
        let result = try Subprocess.run(try tool(), ["-c", deb], timeout: 55)
        guard result.succeeded else { throw failure(deb, "list the data archive of", result) }
        return parseListing(result.standardOutput)
    }

    public static func parseListing(_ text: String) -> [DataEntry] {
        text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { parseListingLine(String($0)) }
    }

    /// `-rw-r--r-- root/root 1234 2026-12-07 12:12 ./path -> target`
    static func parseListingLine(_ line: String) -> DataEntry? {
        var rest = Substring(line)
        var columns: [String] = []
        for _ in 0..<5 {
            rest = rest.drop(while: { $0 == " " || $0 == "\t" })
            guard let end = rest.firstIndex(where: { $0 == " " || $0 == "\t" }) else { return nil }
            columns.append(String(rest[rest.startIndex..<end]))
            rest = rest[end...]
        }
        guard columns.count == 5, columns[3].contains("-"), Int(columns[2]) != nil else { return nil }
        let named = String(rest.drop(while: { $0 == " " || $0 == "\t" }))
        guard !named.isEmpty else { return nil }

        var entry = DataEntry()
        entry.mode = columns[0]
        entry.owner = columns[1]
        entry.size = Int(columns[2]) ?? 0
        entry.isDirectory = columns[0].hasPrefix("d")
        entry.isSymlink = columns[0].hasPrefix("l")
        if entry.isSymlink, let arrow = named.range(of: " -> ") {
            entry.path = String(named[named.startIndex..<arrow.lowerBound])
            entry.target = String(named[arrow.upperBound...])
        } else {
            entry.path = named
        }
        return entry
    }

    /// The control archive's members, unpacked into a temporary directory that
    /// goes away again before this returns.
    public static func controlMembers(of deb: String) throws -> [ControlMember] {
        let directory = NSTemporaryDirectory() + "apelin-package-inspector-" + UUID().uuidString
        do {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        } catch {
            throw ToolFailure("cannot make a temporary directory under \(NSTemporaryDirectory()): \(error)", code: .toolFailed)
        }
        defer { try? FileManager.default.removeItem(atPath: directory) }

        let result = try Subprocess.run(try tool(), ["-e", deb, directory], timeout: 55)
        guard result.succeeded else { throw failure(deb, "unpack the control archive of", result) }

        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        var members: [ControlMember] = []
        for name in names.sorted() {
            let path = directory + "/" + name
            let info = Paths.info(path)
            var member = ControlMember()
            member.name = name
            member.mode = Self.describe(mode: info.mode, info: info)
            member.owner = info.owner == 0 ? "root/root" : "\(info.owner)"
            member.size = info.size
            if info.isRegularFile, info.size <= 262_144 {
                member.text = try? String(contentsOfFile: path, encoding: .utf8)
            }
            members.append(member)
        }
        return members
    }

    static func describe(mode: mode_t, info: FileInfo? = nil) -> String {
        var kind: String
        if let info {
            kind = info.isDirectory ? "d" : (info.isSymlink ? "l" : "-")
        } else {
            let type = mode & S_IFMT
            kind = type == S_IFDIR ? "d" : (type == S_IFLNK ? "l" : "-")
        }
        return kind + Paths.describe(mode: mode)
    }
}
