import Foundation

// FORK-PERSONALISATION: IDE C4 — the recovery half of the independent
// regression harness (owner, 2026-12-14). The invariants it decides are the
// ones C1 settled and the roadmap keeps as the safety floor: a rollback
// candidate is byte-identical to the revision the write replaced, and a copy
// whose fingerprint does not match the bytes it names is refused rather than
// applied. `Scripts/ide-c4-harness.py` compiles this together with the
// production `FileBackups.swift` — never with a copy of it — and a failing
// revision is never edited away: the case goes red and the patch goes back.

/// The production store's own types, which this isolated compile has no module
/// for. They are named, never used: the oracle only takes `FileBackups` reached
/// by a path of its own.
struct ProjectName { let rawValue: String }
struct ApelinDataRoot {
    let url: URL
    static var current: ApelinDataRoot { fatalError("fixture-only") }
}

/// Whether the body refused. A case here is usually "the store said no".
func refused(_ body: () throws -> Void) -> Bool {
    do { try body(); return false } catch { return true }
}

/// Whether reading by `name` produced bytes. A name that is not one of ours
/// must produce none, whether it throws or answers nil.
func readAnything(_ store: FileBackups, named name: String) -> Bool {
    do { return try store.find(named: name) != nil } catch { return false }
}

/// The recovery cases, run three times each so a store that only sometimes
/// answers differently shows up as flaky rather than as a pass.
///
/// `mutate:<case>` on the command line inverts that one case's verdict. The
/// harness runs each case that way and requires it to go red: a case that
/// cannot fail decides nothing.
@main struct RecoverySafetyOracle {
    static func main() throws {
        let base = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let mutated = Set(CommandLine.arguments.dropFirst(2)
            .filter { $0.hasPrefix("mutate:") }
            .map { String($0.dropFirst("mutate:".count)) })
        let fm = FileManager.default
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        var rows: [[String: Any]] = []
        func row(_ name: String, _ trial: Int, _ ok: Bool, _ detail: String = "") {
            rows.append(["case": name, "trial": trial,
                         "pass": mutated.contains(name) ? !ok : ok, "detail": detail])
        }

        for trial in 1 ... 3 {
            // A trial leaves a tampered copy behind on purpose, and a store
            // whose index was removed, so each trial starts from its own empty
            // folders: the cases below damage the evidence they just made.
            for name in ["store-\(trial)", "damaged-\(trial)", "headless-\(trial)"] {
                try? fm.removeItem(at: base.appendingPathComponent(name))
            }
            let store = FileBackups(directory: base.appendingPathComponent("store-\(trial)"))
            let older = Data("row = 1\n".utf8)
            let newer = Data("row = 2\n".utf8)
            // Explicit instants: two saves inside the same millisecond would
            // order by content hash, and this case is about the order.
            let first = try store.save(older, path: "Notes.md", at: Date(timeIntervalSince1970: 1_800_000_000))
            let second = try store.save(newer, path: "Notes.md", at: Date(timeIntervalSince1970: 1_800_000_001))

            // 1. B05 — what a rollback puts back is the revision the write
            //    replaced, byte for byte, and the newest copy is the write's.
            let back = try first.flatMap { try store.find(named: $0, for: "Notes.md")?.data }
            let newest = try store.newest(of: "Notes.md")
            row("undo-returns-the-replaced-revision", trial,
                back == older && newest?.data == newer,
                "back \(back?.count ?? -1)B newest \(newest?.data.count ?? -1)B")

            // 2. The order is the name's, not the file's clock: a copy whose own
            //    timestamp is touched reads in the same place, because savedAt
            //    comes from the name.
            if let first {
                try? fm.setAttributes(
                    [.modificationDate: Date(timeIntervalSince1970: 1_900_000_000)],
                    ofItemAtPath: store.directory.appendingPathComponent(first).path,
                )
            }
            let order = try store.copies(of: "Notes.md").map(\.name)
            row("copy-order-follows-its-name-not-the-clock", trial,
                order.count == 2 && order.first == second,
                "order \(order.count) newest-is-the-write's \(order.first == second)")

            // 3. B04/B05 — the same bytes are not kept twice, so a rollback list
            //    does not fill with writes that replaced nothing.
            let again = try store.save(newer, path: "Notes.md", at: Date(timeIntervalSince1970: 1_800_000_002))
            let kept = try store.copies(of: "Notes.md").count
            row("unchanged-content-is-not-a-second-copy", trial,
                again == nil && kept == 2, "answered \(again == nil ? "nil" : "a name") kept \(kept)")

            // 4. B05/B06 — the fingerprint is checked, never trusted: a copy
            //    named for another path is refused, and a copy whose bytes no
            //    longer match the content hash in its own name is refused.
            let foreign = first.map { name in
                refused { _ = try store.find(named: name, for: "Other.md") }
            } ?? false
            let tampered = first.map { name -> Bool in
                try? Data("row = 9\n".utf8).write(to: store.directory.appendingPathComponent(name))
                return refused { _ = try store.find(named: name, for: "Notes.md") }
            } ?? false
            row("wrong-fingerprint-is-refused", trial, foreign && tampered,
                "another path \(foreign) damaged bytes \(tampered)")

            // 5. B04 — a damaged copy is refused rather than handed over as the
            //    rollback: `newest` verifies the bytes against the name it read
            //    them by, so a rollback never writes corrupted content back.
            let damaged = FileBackups(directory: base.appendingPathComponent("damaged-\(trial)"))
            let only = try damaged.save(older, path: "Only.md", at: Date(timeIntervalSince1970: 1_800_000_000))
            if let only {
                try? Data("row = 9\n".utf8).write(to: damaged.directory.appendingPathComponent(only))
            }
            let damagedRefused = refused { _ = try damaged.newest(of: "Only.md") }
            row("tampered-copy-is-refused-not-returned", trial,
                only != nil && damagedRefused, "saved \(only != nil) refused \(damagedRefused)")

            // 6. B06 — a name that is not one of ours yields nothing, including
            //    one built to climb out of the folder: the label may not carry a
            //    slash, so a name cannot read a file beside the store.
            let outside = base.appendingPathComponent("outside-\(trial).txt")
            try Data("outside the store\n".utf8).write(to: outside)
            let pathHash = FileBackups.hash(Data("Only.md".utf8))
            let contentHash = FileBackups.hash(older)
            let climbing = "1800000000000-\(pathHash)-\(contentHash)-../outside-\(trial).txt"
            let strangers = ["..", "../../outside-\(trial).txt", outside.path, "not-a-copy-name",
                             "\(pathHash)-\(contentHash)-Only.md",
                             "1800000000000-\(pathHash)-\(contentHash)", climbing]
            let yieldsNothing = strangers.allSatisfy { !readAnything(damaged, named: $0) }
            let climbingIsNotAName = FileBackups.parts(climbing)?.label == nil
            row("a-name-that-is-not-a-copy-name-yields-nothing", trial,
                yieldsNothing && climbingIsNotAName,
                "read something \(strangers.filter { readAnything(damaged, named: $0) }.count)/\(strangers.count)")

            // 7. B04 — the index gone while the copies stay is damaged evidence,
            //    not "no backups yet": reading it and writing over it are both
            //    refused and the copies are left where they are.
            let headless = FileBackups(directory: base.appendingPathComponent("headless-\(trial)"))
            _ = try headless.save(older, path: "Notes.md", at: Date(timeIntervalSince1970: 1_800_000_000))
            try? fm.removeItem(at: headless.directory.appendingPathComponent(FileBackups.manifestName))
            let indexRefused = refused { _ = try headless.readManifest() }
            let saveRefused = refused {
                _ = try headless.save(newer, path: "Notes.md", at: Date(timeIntervalSince1970: 1_800_000_001))
            }
            let copiesKept = ((try? fm.contentsOfDirectory(atPath: headless.directory.path)) ?? [])
                .filter { $0 != FileBackups.manifestName }
            row("a-lost-index-with-copies-left-is-refused", trial,
                indexRefused && saveRefused && copiesKept.count == 1,
                "index \(indexRefused) save \(saveRefused) copies \(copiesKept.count)")
        }

        let body = try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: body, as: UTF8.self))
        if rows.contains(where: { ($0["pass"] as? Bool) != true }) { exit(1) }
    }
}
