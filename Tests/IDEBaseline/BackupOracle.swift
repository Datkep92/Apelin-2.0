// FORK-PERSONALISATION: IDE B0 isolated native backup oracle (owner, 2026-12-13).
// Compiled beside the real FileBackups.swift; only unrelated directory types are stubs.
import Foundation

struct ProjectName { let rawValue: String }
struct ApelinDataRoot {
    let url: URL
    static var current: ApelinDataRoot { fatalError("The fixture must supply its own directory") }
}

func rejects(_ body: () throws -> Void) -> Bool {
    do { try body(); return false } catch { return true }
}

@main struct BackupOracle {
    static func main() throws {
        let base = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        var rows: [[String: Any]] = []
        for iteration in 1...3 {
            let directory = base.appendingPathComponent("manifest-\(iteration)")
            let store = FileBackups(directory: directory)
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let manifest = directory.appendingPathComponent(FileBackups.manifestName)
            let damaged = Data("not-json".utf8)
            try damaged.write(to: manifest)
            let start = ProcessInfo.processInfo.systemUptime
            let refused = rejects { _ = try store.save(Data("first\n".utf8), path: "a.txt") }
            let preserved = try Data(contentsOf: manifest) == damaged
            rows.append(["task": "B04", "case": "corrupt-manifest", "iteration": iteration,
                         "pass": refused && preserved,
                         "milliseconds": (ProcessInfo.processInfo.systemUptime - start) * 1000])

            let good = FileBackups(directory: base.appendingPathComponent("tamper-\(iteration)"))
            let name = try good.save(Data("first\n".utf8), path: "a.txt")!
            try Data("tampered\n".utf8).write(to: good.directory.appendingPathComponent(name))
            let readStart = ProcessInfo.processInfo.systemUptime
            let rejected = rejects { _ = try good.find(named: name) }
            rows.append(["task": "B05", "case": "tampered-copy", "iteration": iteration,
                         "pass": rejected,
                         "milliseconds": (ProcessInfo.processInfo.systemUptime - readStart) * 1000])

            let normal = FileBackups(directory: base.appendingPathComponent("roundtrip-\(iteration)"))
            let bytes = Data("Sếp\r\nvalue = 1\r\n".utf8)
            let saved = try normal.save(bytes, path: "src/utf8.txt")!
            let loaded = try normal.find(named: saved)!.data
            rows.append(["task": "B02", "case": "backup-byte-roundtrip-only", "iteration": iteration,
                         "pass": bytes == loaded])
        }
        let data = try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: data, as: UTF8.self))
        if rows.contains(where: { ($0["pass"] as? Bool) != true }) { exit(1) }
    }
}
