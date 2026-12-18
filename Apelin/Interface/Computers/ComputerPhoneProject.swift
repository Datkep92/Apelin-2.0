import ApelinCore
import CryptoKit
import Foundation

/// A project of this phone, worked on by a CLI on the computer: its files go
/// over as a copy, and the changed ones come back.
///
/// FORK-PERSONALISATION: computer CLIs on phone projects (owner, 2026-12-18)
struct ComputerPhoneProject: Equatable {
    let name: String

    private var root: URL { DataFolder.app.projects.appendingPathComponent(name, isDirectory: true) }

    /// The name of this project's copy on the computer: plain letters, and a
    /// digest so two names that reduce alike stay apart.
    var key: String {
        let plain = name.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(32)
        let digest = SHA256.hash(data: Data(name.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
        return "\(plain)-\(digest)"
    }

    static func all() -> [ComputerPhoneProject] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: DataFolder.app.projects.path)) ?? []
        return names
            .filter { !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map(ComputerPhoneProject.init(name:))
    }

    /// The project whose copy a job ran in, from the folder the computer names.
    static func matching(_ computerFolder: String) -> ComputerPhoneProject? {
        let parts = computerFolder.split(separator: "\\").map(String.init)
        guard parts.count > 2, parts[parts.count - 2] == "phone" else { return nil }
        return all().first { $0.key == parts.last }
    }

    // MARK: - Gửi sang máy tính

    /// What is rebuilt or private to this device stays here.
    private static let leftBehind: Set<String> = [
        ".git", ".build", ".theos", ".swiftpm", "Builds", "DerivedData", "node_modules", "obj", "build", "Dist", "Pods",
    ]
    /// Packages, libraries and archives are built or downloaded, never edited.
    private static let leftBehindKinds: Set<String> = [
        "deb", "dylib", "a", "o", "ipa", "zip", "tar", "gz", "zst", "xz", "dsym", "app", "framework", "xcarchive",
    ]
    private static let largestFile = 2 << 20
    private static let largestProject = 64 << 20

    /// One line per file: base64 of the path, a tab, base64 of the bytes — or
    /// `=` when the computer's copy already holds those bytes, by `known`.
    func bundle(known: [String: String]) throws -> String {
        let manager = FileManager.default
        guard let walk = manager.enumerator(atPath: root.path) else {
            throw ComputerError.refused(String(localized: "The project could not be read."))
        }
        var lines: [String] = []
        var total = 0
        // What each top-level folder adds, to say what makes a project too large.
        var sizes: [String: Int] = [:]
        while let path = walk.nextObject() as? String {
            let type = walk.fileAttributes?[.type] as? FileAttributeType
            let leaf = (path as NSString).lastPathComponent
            if Self.leftBehind.contains(leaf) || Self.leftBehindKinds.contains((leaf as NSString).pathExtension.lowercased()) {
                if type == .typeDirectory { walk.skipDescendants() }
                continue
            }
            let size = (walk.fileAttributes?[.size] as? NSNumber)?.intValue ?? 0
            // Links are never followed, and a huge file is an asset, not source.
            guard type == .typeRegular, size <= Self.largestFile else { continue }
            total += size
            sizes[String(path.split(separator: "/").first ?? "")] = (sizes[String(path.split(separator: "/").first ?? "")] ?? 0) + size
            guard total <= Self.largestProject else {
                let biggest = sizes.sorted { $0.value > $1.value }.prefix(3)
                    .map { "\($0.key) (\($0.value >> 20) MB)" }.joined(separator: ", ")
                throw ComputerError.refused(
                    String(localized: "The project is over \(Self.largestProject >> 20) MB, too large to send to the computer. Largest: \(biggest). Move what is not source out of the project.")
                )
            }
            let data = try Data(contentsOf: root.appendingPathComponent(path))
            let content = known[path] == Self.blob(data) ? "=" : data.base64EncodedString()
            lines.append(Data(path.utf8).base64EncodedString() + "\t" + content)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Nhận bản sửa

    private struct Change {
        let file: URL
        let path: String
        /// nil when the file is to be removed.
        let data: Data?
    }

    /// Writes the exported changes into the project — all of them, or none when
    /// one of those files has changed here since it was sent. Returns the count.
    func apply(_ export: String) throws -> Int {
        var changes: [Change] = []
        var conflicts: [String] = []
        for line in export.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 4,
                  let pathData = Data(base64Encoded: fields[2]),
                  let data = Data(base64Encoded: fields[3])
            else { throw ComputerError.malformed }
            let path = String(decoding: pathData, as: UTF8.self)
            let file = try destination(of: path)
            let new = fields[0] == "D" ? nil : data
            let present = FileManager.default.fileExists(atPath: file.path)
            let current = present ? try Data(contentsOf: file) : nil
            // Already as the computer has it: nothing to write.
            if current == new { continue }
            let replaced = current.map(Self.blob) ?? String(repeating: "0", count: 40)
            if replaced != fields[1] {
                conflicts.append(path)
            } else {
                changes.append(Change(file: file, path: path, data: new))
            }
        }
        guard conflicts.isEmpty else {
            let list = conflicts.prefix(8).joined(separator: "\n")
            throw ComputerError.refused(
                String(localized: "These files changed on this phone after they were sent, so nothing was written:") + "\n" + list,
            )
        }
        let manager = FileManager.default
        for change in changes {
            guard let data = change.data else {
                try manager.removeItem(at: change.file)
                continue
            }
            // An atomic write makes a new file: an executable keeps its bit.
            let permissions = (try? manager.attributesOfItem(atPath: change.file.path))?[.posixPermissions]
            try manager.createDirectory(at: change.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: change.file, options: .atomic)
            if let permissions {
                try manager.setAttributes([.posixPermissions: permissions], ofItemAtPath: change.file.path)
            }
        }
        return changes.count
    }

    /// The computer names a path inside the project, never outside it, never
    /// into Git's own folder and never through a link.
    private func destination(of path: String) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let refused = ComputerError.refused(String(localized: "The computer sent a path outside the project.") + "\n" + path)
        guard !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." || $0 == ".git" || $0.contains("\0") }) else {
            throw refused
        }
        var url = root
        for part in parts {
            url.appendPathComponent(part)
            let type = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
            if type == .typeSymbolicLink { throw refused }
        }
        return url
    }

    /// The id Git gives a file's bytes, which is how the computer names the
    /// version a change replaces.
    private static func blob(_ data: Data) -> String {
        var hash = Insecure.SHA1()
        hash.update(data: Data("blob \(data.count)\0".utf8))
        hash.update(data: data)
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
