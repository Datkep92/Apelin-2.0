// FORK-PERSONALISATION: extra native recovery safety cases (owner, 2026-12-13).
import Foundation

struct ProjectName { let rawValue: String }
struct ApelinDataRoot {
    let url: URL
    static var current: ApelinDataRoot { fatalError("fixture-only") }
}
func rejects(_ body: () throws -> Void) -> Bool {
    do { try body(); return false } catch { return true }
}
@main struct SafetyOracle {
    static func main() throws {
        let base = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        var rows: [[String: Any]] = []
        for trial in 1...3 {
            let store = FileBackups(directory: base.appendingPathComponent("copies-\(trial)"))
            let old = try store.save(Data("old".utf8), path: "a.txt", at: Date(timeIntervalSince1970: 1800000000))!
            let foreign = rejects { _ = try store.find(named: old, for: "b.txt") }
            rows.append(["case": "foreign-path", "trial": trial, "pass": foreign])
            let saved = try store.save(Data("a.txt".utf8), path: "a.txt", at: Date(timeIntervalSince1970: 1800000001))
            let bytes = try saved.flatMap { try store.find(named: $0)?.data }
            rows.append(["case": "path-hash-is-not-content", "trial": trial, "pass": bytes == Data("a.txt".utf8)])
            let index = store.directory.appendingPathComponent(FileBackups.manifestName)
            try fm.removeItem(at: index)
            rows.append(["case": "missing-index", "trial": trial,
                         "pass": rejects { _ = try store.save(Data("third".utf8), path: "a.txt") }])

            let unsafe = FileBackups(directory: base.appendingPathComponent("unsafe-\(trial)"))
            let name = try unsafe.save(Data("kept".utf8), path: "target.txt")!
            let copy = unsafe.directory.appendingPathComponent(name)
            let outside = base.appendingPathComponent("outside-\(trial)")
            try Data("kept".utf8).write(to: outside)
            try fm.removeItem(at: copy)
            try fm.createSymbolicLink(at: copy, withDestinationURL: outside)
            rows.append(["case": "symlink-copy", "trial": trial,
                         "pass": rejects { _ = try unsafe.find(named: name) }])
            try fm.removeItem(at: copy)
            try fm.linkItem(at: outside, to: copy)
            rows.append(["case": "hardlink-copy", "trial": trial,
                         "pass": rejects { _ = try unsafe.find(named: name) }])
            rows.append(["case": "oversized-copy", "trial": trial,
                         "pass": rejects { _ = try unsafe.save(Data(count: FileBackups.maxBytes + 1), path: "large.txt") }])
            let preserved = try Data(contentsOf: outside) == Data("kept".utf8)
            rows.append(["case": "outside-bytes-preserved", "trial": trial, "pass": preserved])
        }
        print(String(decoding: try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
        if rows.contains(where: { ($0["pass"] as? Bool) != true }) { exit(1) }
    }
}
