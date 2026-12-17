import CryptoKit
import Foundation

// FORK-PERSONALISATION: cache object cho bản debug (owner, 2026-12-18)

/// Objects of earlier debug builds, keyed by the command that made them and
/// checked against every file that command read (`-MMD`). Anything that
/// cannot be checked is not kept: a miss costs a compile, a wrong hit ships
/// wrong code.
struct ObjectCache {
    let directory: URL
    /// What relative dependency paths are read against.
    let root: String

    /// An entry unused this long is removed.
    static let maximumAge: TimeInterval = 14 * 24 * 60 * 60
    /// Sources that name these differ from build to build, or read a file
    /// the dependency list does not show.
    static let volatileWords = ["APELIN_BUILD_ID", "__DATE__", "__TIME__", "__TIMESTAMP__", ".incbin", "#embed"]

    private struct Manifest: Codable {
        /// Dependency path → SHA-256.
        var files: [String: String]
        var output: String
    }

    static func key(_ parts: [String]) -> String {
        hex(Data(parts.joined(separator: "\u{0}").utf8))
    }

    private static func hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func absolute(_ path: String) -> String {
        path.hasPrefix("/") ? path : root + "/" + path
    }

    /// Copies the cached object to `object` when every file it was made from
    /// is unchanged, and answers what the compiler said then.
    func restore(_ key: String, to object: String) -> String? {
        let entry = directory.appendingPathComponent(key)
        guard let data = try? Data(contentsOf: entry.appendingPathComponent("manifest.json")),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data)
        else { return nil }
        for (path, digest) in manifest.files {
            guard let contents = FileManager.default.contents(atPath: absolute(path)),
                  Self.hex(contents) == digest
            else { return nil }
        }
        try? FileManager.default.removeItem(atPath: object)
        do {
            try FileManager.default.copyItem(atPath: entry.appendingPathComponent("object.o").path, toPath: object)
        } catch {
            return nil
        }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: entry.path)
        return manifest.output
    }

    /// Keeps `object` under `key`, unless what it was made from cannot be
    /// read back. Never fails the build.
    func store(_ key: String, object: String, dependencyFile: String, output: String) {
        guard let listing = try? String(contentsOfFile: dependencyFile, encoding: .utf8) else { return }
        let paths = Self.dependencies(listing)
        guard !paths.isEmpty else { return }
        var files: [String: String] = [:]
        for path in paths {
            guard let contents = FileManager.default.contents(atPath: absolute(path)) else { return }
            let text = String(decoding: contents, as: UTF8.self)
            guard !Self.volatileWords.contains(where: text.contains) else { return }
            files[path] = Self.hex(contents)
        }
        let staging = directory.appendingPathComponent("tmp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: staging) }
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            try FileManager.default.copyItem(atPath: object, toPath: staging.appendingPathComponent("object.o").path)
            try JSONEncoder().encode(Manifest(files: files, output: output))
                .write(to: staging.appendingPathComponent("manifest.json"))
            let entry = directory.appendingPathComponent(key)
            try? FileManager.default.removeItem(at: entry)
            try FileManager.default.moveItem(at: staging, to: entry)
        } catch {
            return
        }
    }

    func prune(now: Date = Date()) {
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in entries {
            let path = directory.appendingPathComponent(name).path
            guard let changed = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date,
                  now.timeIntervalSince(changed) > Self.maximumAge
            else { continue }
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    /// The prerequisites of a make rule as `-MF` writes it: lines continued
    /// with a backslash, spaces in a path escaped with one.
    static func dependencies(_ listing: String) -> [String] {
        let joined = listing.replacingOccurrences(of: "\\\n", with: " ")
        guard let colon = joined.range(of: ": ") else { return [] }
        var paths: [String] = []
        var word = ""
        var escaped = false
        for character in joined[colon.upperBound...] {
            if escaped {
                if character != " ", character != "#" {
                    word.append("\\")
                }
                word.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character.isWhitespace {
                if !word.isEmpty {
                    paths.append(word)
                }
                word = ""
            } else {
                word.append(character)
            }
        }
        if !word.isEmpty {
            paths.append(word)
        }
        return paths.map { $0.replacingOccurrences(of: "$$", with: "$") }
    }
}
