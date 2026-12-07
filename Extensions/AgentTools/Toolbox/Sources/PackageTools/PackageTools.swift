import Foundation
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

/// The three handlers. Every one is read-only: a package is unpacked only into
/// a temporary directory that is removed before the answer leaves.
public enum PackageTools {
    public static func handlers() -> [ToolHandler] {
        [inspect, contents, signature]
    }

    // MARK: - package_inspect

    static var inspect: ToolHandler {
        ToolHandler(PackageInspectorTools.inspect) { context in
            ToolOutput.text(try inspectPackage(Arguments(context.arguments)))
        }
    }

    static func inspectPackage(_ arguments: Arguments) throws -> String {
        let deb = try arguments.file("path")
        var checksums: String?
        if arguments.optionalString("checksums") != nil {
            checksums = try arguments.file("checksums")
        }

        let fields = ["Package", "Name", "Version", "Architecture", "Depends", "Section", "Installed-Size"]
        let control = try DebArchive.controlFields(of: deb, fields: fields)

        var lines: [String] = []
        lines.append("\(deb) — \((Formats.bytes((try? Paths.byteCount(deb)) ?? 0)))")
        for field in fields where field != "Installed-Size" {
            lines.append("\(field): \(control[field] ?? "(not set)")")
        }
        if let kilobytes = control["Installed-Size"].flatMap({ Int($0) }) {
            lines.append("Installed-Size: \(kilobytes) KB (\(Formats.bytes(kilobytes * 1024)))")
        } else {
            lines.append("Installed-Size: (not set)")
        }

        let members = try DebArchive.controlMembers(of: deb)
        lines.append("Control archive: \(members.map(\.name).joined(separator: ", "))")
        for name in DebArchive.maintainerScripts {
            guard let member = members.first(where: { $0.name == name }) else {
                lines.append("  \(name): absent")
                continue
            }
            let first = member.firstLine ?? ""
            lines.append("  \(name): \(first.isEmpty ? "(empty)" : first)")
        }

        let entries = try DebArchive.dataEntries(of: deb)
        let files = entries.filter { !$0.isDirectory }
        let total = files.reduce(0) { $0 + $1.size }
        lines.append("Data archive: \(entries.count) entries, \(files.count) files, \(Formats.bytes(total))")

        if let checksums {
            lines.append(checksumVerdict(deb: deb, checksums: checksums))
        }
        return Output.joined(lines)
    }

    /// Whether the package's own line in a SHA256SUMS says what the file is.
    static func checksumVerdict(deb: String, checksums: String) -> String {
        guard let text = try? String(contentsOfFile: checksums, encoding: .utf8) else {
            return "Checksum: cannot read \(checksums)"
        }
        let name = (deb as NSString).lastPathComponent
        var listed: String?
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard parts.count >= 2 else { continue }
            var candidate = parts[1]
            if candidate.hasPrefix("*") { candidate.removeFirst() }
            guard !candidate.isEmpty else { continue }
            if candidate == name || (candidate as NSString).lastPathComponent == name {
                listed = parts[0].lowercased()
                break
            }
        }
        guard let listed else { return "Checksum: not listed in \(checksums)" }
        guard let actual = try? Formats.sha256(ofFile: deb) else {
            return "Checksum: \(checksums) lists \(listed), which this process could not check"
        }
        guard actual.lowercased() == listed else {
            return "Checksum: MISMATCH — \(checksums) says \(listed), the file is \(actual)"
        }
        return "Checksum: match — \(actual)"
    }

    // MARK: - package_contents

    static var contents: ToolHandler {
        ToolHandler(PackageInspectorTools.contents) { context in
            ToolOutput.text(try listContents(Arguments(context.arguments)))
        }
    }

    static func listContents(_ arguments: Arguments) throws -> String {
        let deb = try arguments.file("path")
        let only = arguments.optionalString("only") ?? "all"
        guard ["all", "files", "scripts", "control"].contains(only) else {
            throw ToolFailure.invalidArguments("only must be one of all, files, scripts or control")
        }
        let filter = arguments.optionalString("filter")
        let limit = try arguments.count("limit", default: 200, maximum: 5000)

        var rows: [[String]] = []
        func add(_ mode: String, _ owner: String, _ size: Int, _ path: String) {
            if let filter, path.range(of: filter, options: .caseInsensitive) == nil { return }
            rows.append([mode, owner, "\(size)", path])
        }

        func addControlMembers(_ wanted: [String]?) throws {
            for member in try DebArchive.controlMembers(of: deb) {
                if let wanted, !wanted.contains(member.name) { continue }
                add(member.mode, member.owner, member.size, member.name)
            }
        }

        switch only {
        case "control":
            try addControlMembers(nil)
        case "scripts":
            try addControlMembers(DebArchive.maintainerScripts)
        case "files":
            try addDataEntries(of: deb, add)
        default:
            try addControlMembers(nil)
            try addDataEntries(of: deb, add)
        }

        var lines: [String] = []
        var headline = "\(deb) — \(rows.count) \(rows.count == 1 ? "entry" : "entries")"
        if let filter { headline += " matching \(filter)" }
        lines.append(headline)
        if rows.isEmpty {
            lines.append("nothing in this package matches")
            return Output.joined(lines)
        }
        let shown = Array(rows.prefix(limit))
        lines.append(Output.table(shown, headers: ["MODE", "OWNER", "SIZE", "PATH"]))
        if rows.count > shown.count {
            lines.append("… \(rows.count - shown.count) more entries not shown: raise limit (up to 5000) or narrow filter")
        }
        return Output.joined(lines)
    }

    static func addDataEntries(of deb: String, _ add: (String, String, Int, String) -> Void) throws {
        for entry in try DebArchive.dataEntries(of: deb) {
            let path = entry.target.map { "\(entry.path) -> \($0)" } ?? entry.path
            add(entry.mode, entry.owner, entry.size, path)
        }
    }

    // MARK: - code_signature

    static var signature: ToolHandler {
        ToolHandler(PackageInspectorTools.signature) { context in
            let arguments = Arguments(context.arguments)
            let path = try arguments.file("path")
            do {
                return ToolOutput.text(try CodeSignatureReader.describe(path: path))
            } catch let failure as SignatureError {
                throw ToolFailure(failure.description, code: .toolFailed)
            }
        }
    }
}
