import Foundation

func rejected(_ body: () throws -> Void) -> Bool { do { try body(); return false } catch { return true } }
func arg(_ values: [String: String]) -> JSONValue { .object(values.mapValues { .string($0) }) }

/// The frozen oracle of the file tools' integration probe: write, patch and
/// revert against the real `ScopedRoot`, `CanonicalPath`, `GitDirectoryGuard`
/// and `FileBackups`, with only the JSON transport stubbed. `Scripts/ide-integration.py`
/// compiles it together with the tool bodies and a fixture-only writer injected
/// before publication. Never edited to make a failing revision pass.
///
/// FORK-PERSONALISATION: IDE baseline native evidence (owner, 2026-12-13).
@main struct IntegrationOracle {
    static func main() throws {
        let base = URL(fileURLWithPath: CommandLine.arguments[1])
        let fm = FileManager.default
        var rows: [[String: Any]] = []
        func row(_ task: String, _ name: String, _ n: Int, _ pass: Bool) {
            rows.append(["task": task, "case": name, "trial": n, "pass": pass])
        }
        for n in 1 ... 3 {
            let home = base.appendingPathComponent("trial-\(n)")
            let project = home.appendingPathComponent("project")
            try fm.createDirectory(at: project, withIntermediateDirectories: true)
            let store = FileBackups(directory: home.appendingPathComponent("copies"))
            let tools = ProjectFileTools(root: try ScopedRoot(project), backups: store)
            let file = project.appendingPathComponent("utf8.txt")
            let before = Data("Sếp\r\nvalue = 1\r\n".utf8)
            let after = Data("Sếp\r\nvalue = 2\r\n".utf8)
            try before.write(to: file)
            try fm.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path)
            _ = try tools.patchFile(arg([
                "path": "utf8.txt", "old_text": "1", "new_text": "2",
                "expected_sha256": ProjectFileTools.digest(before),
            ]))
            let bytesOK = try Data(contentsOf: file) == after
            let backupOK = try store.newest(of: "utf8.txt")?.data == before
            let mode = (try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber)?.intValue
            row("B02", "token-bytes-CRLF-mode-backup", n, bytesOK && backupOK && mode == 0o640)

            let stale = rejected {
                _ = try tools.patchFile(arg([
                    "path": "utf8.txt", "old_text": "2", "new_text": "3",
                    "expected_sha256": ProjectFileTools.digest(before),
                ]))
            }
            let unchanged = try Data(contentsOf: file) == after
            row("B03", "stale-precall-hash", n, stale && unchanged)

            let b = project.appendingPathComponent("b.txt")
            try Data("keep".utf8).write(to: b)
            let copy = try store.copies(of: "utf8.txt").first!
            let foreign = rejected { _ = try tools.revertFile(arg(["path": "b.txt", "backup": copy.name])) }
            let bOK = try Data(contentsOf: b) == Data("keep".utf8)
            row("B05", "foreign-copy-refused", n, foreign && bOK)

            // A writer that gets in after the read and before the name is
            // published: injected exactly there in the fixture copy, which
            // stands in for another session, a shell command, git or an editor.
            let external = Data("external writer must survive".utf8)
            FixtureBarrier.replacement = external
            let raced = rejected {
                _ = try tools.patchFile(arg([
                    "path": "utf8.txt", "old_text": "2", "new_text": "3",
                    "expected_sha256": ProjectFileTools.digest(after),
                ]))
            }
            let survived = try Data(contentsOf: file) == external
            row("B03", "competing-writer-before-publication", n, raced && survived)

            // C1c: the create path too. `writeFile` and `createFile` publish
            // with link(2), whose result must be read the right way round: a
            // name that was written correctly must not be reported as an error,
            // and one that already exists must be refused.
            let fresh = rejected { _ = try tools.writeFile(arg(["path": "made/notes.txt", "content": "fresh\n"])) }
            let freshBytes = try? Data(contentsOf: project.appendingPathComponent("made/notes.txt"))
            row("B01", "create-under-a-new-directory", n, fresh == false && freshBytes == Data("fresh\n".utf8))
            let made = rejected { _ = try tools.createFile(arg(["path": "made/one.txt", "content": "one\n"])) }
            let madeBytes = try? Data(contentsOf: project.appendingPathComponent("made/one.txt"))
            row("B01", "createFile-makes-a-new-file", n, made == false && madeBytes == Data("one\n".utf8))
            let again = rejected { _ = try tools.createFile(arg(["path": "made/one.txt", "content": "two\n"])) }
            let oneKept = try? Data(contentsOf: project.appendingPathComponent("made/one.txt"))
            row("B01", "createFile-refuses-a-name-that-is-there", n, again && oneKept == Data("one\n".utf8))
            // The create path's own race: the name was absent when it was
            // resolved and holds another writer's revision by the time it is
            // published. It must be refused, not quietly replaced — the same
            // inverted link(2) answer that failed creation also swallowed this.
            let scoped = try ScopedRoot(project)
            let suspended = try scoped.resolveForWrite("appeared.txt")
            let appearedURL = project.appendingPathComponent("appeared.txt")
            let theirs = Data("theirs\n".utf8)
            try theirs.write(to: appearedURL)
            let appearedRefused = rejected { try suspended.commit(Data("mine\n".utf8), replacing: nil) }
            let theirsKept = try Data(contentsOf: appearedURL) == theirs
            row("B01", "create-refuses-a-name-that-appeared", n, appearedRefused && theirsKept)

            // expected_sha256 is ignored when it is absent: keep the newest
            // external revision if the revert is stale.
            try external.write(to: file)
            let restore = rejected {
                _ = try tools.revertFile(arg([
                    "path": "utf8.txt", "backup": copy.name,
                    "expected_sha256": ProjectFileTools.digest(after),
                ]))
            }
            let restoreSurvived = try Data(contentsOf: file) == external
            row("B05", "stale-revert-revision", n, restore && restoreSurvived)

            let current = try Data(contentsOf: file)
            let index = store.directory.appendingPathComponent(FileBackups.manifestName)
            let corrupt = Data("not-json".utf8)
            try corrupt.write(to: index)
            let writeRefused = rejected { _ = try tools.writeFile(arg(["path": "utf8.txt", "content": "lost"])) }
            let patchRefused = rejected { _ = try tools.patchFile(arg(["path": "utf8.txt", "old_text": "1", "new_text": "lost"])) }
            let revertRefused = rejected { _ = try tools.revertFile(arg(["path": "utf8.txt"])) }
            let preserved = try Data(contentsOf: file) == current
            let indexKept = try Data(contentsOf: index) == corrupt
            row(
                "B04",
                "corrupt-index-blocks-all-replacements",
                n,
                writeRefused && patchRefused && revertRefused && preserved && indexKept,
            )

            let blocked = home.appendingPathComponent("blocked")
            try Data("not directory".utf8).write(to: blocked)
            let bad = ProjectFileTools(root: try ScopedRoot(project), backups: FileBackups(directory: blocked))
            let noWrite = rejected { _ = try bad.writeFile(arg(["path": "utf8.txt", "content": "lost"])) }
            let kept = try Data(contentsOf: file) == current
            row("B04", "backup-directory-failure", n, noWrite && kept)
        }
        print(String(decoding: try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
        if rows.contains(where: { ($0["pass"] as? Bool) != true }) { exit(1) }
    }
}
