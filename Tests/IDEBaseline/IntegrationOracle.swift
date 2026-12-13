import Dispatch
import Foundation

func rejected(_ body: () throws -> Void) -> Bool { do { try body(); return false } catch { return true } }
func arg(_ values: [String: String]) -> JSONValue { .object(values.mapValues { .string($0) }) }

/// A copy's name as the store writes it: epoch-ms, the path's hash, the
/// content's hash, then the file's own name. Built here so the probe can put
/// a link, or a file, exactly where a copy of `path` would be.
func copyName(_ path: String, _ bytes: Data, at milliseconds: Int = 1_797_000_000_000) -> String {
    "\(milliseconds)-\(FileBackups.hash(Data(path.utf8)))-\(FileBackups.hash(bytes))-\(path)"
}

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
        func row(_ task: String, _ name: String, _ n: Int, _ pass: Bool, detail: String = "") {
            rows.append(["task": task, "case": name, "trial": n, "pass": pass, "detail": detail])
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

            // B06: the store folder itself is a link into another project. The
            // copies inside belong to that project, so a rollback here must be
            // refused and change nothing — this project, or the linked one.
            let other = home.appendingPathComponent("other-project/backups")
            try fm.createDirectory(at: other, withIntermediateDirectories: true)
            let otherBytes = Data("another project's file\n".utf8)
            let otherName = copyName("utf8.txt", otherBytes)
            try otherBytes.write(to: other.appendingPathComponent(otherName))
            try Data("{\"\(otherName)\":\"utf8.txt\"}".utf8)
                .write(to: other.appendingPathComponent(FileBackups.manifestName))
            let linked = home.appendingPathComponent("linked-copies")
            try fm.createSymbolicLink(at: linked, withDestinationURL: other)
            let linkedStore = FileBackups(directory: linked)
            let linkedTools = ProjectFileTools(root: try ScopedRoot(project), backups: linkedStore)
            let crossRefused = rejected { _ = try linkedTools.revertFile(arg(["path": "utf8.txt"])) }
            let crossKept = try Data(contentsOf: file) == current
            let otherKept = ((try? fm.contentsOfDirectory(atPath: other.path)) ?? []).sorted() == [otherName, FileBackups.manifestName].sorted()
            let crossWrite = rejected { _ = try linkedTools.writeFile(arg(["path": "utf8.txt", "content": "lost"])) }
            let linkRefused = rejected { _ = try linkedStore.save(Data("new\n".utf8), path: "utf8.txt") }
            // The leak this row is here for: reading by path followed the link, so
            // another project's index and copy came back as this project's recovery
            // copies — and a revert would have applied them here.
            let indexRefused = rejected { _ = try linkedStore.readManifest() }
            let copyRefused = rejected { _ = try linkedStore.find(named: otherName, for: "utf8.txt") }
            let listedRefused = rejected { _ = try linkedStore.all() }
            row("B06", "linked-copy-folder-refused", n,
                linkRefused && indexRefused && copyRefused && listedRefused
                    && crossWrite && crossRefused && crossKept && otherKept)

            // B06: a link standing where a copy would be read is not a copy.
            let victim = home.appendingPathComponent("outside.txt")
            let victimBytes = Data("outside the store\n".utf8)
            try victimBytes.write(to: victim)
            let planted = store.directory.appendingPathComponent(copyName("utf8.txt", victimBytes))
            try fm.createSymbolicLink(at: planted, withDestinationURL: victim)
            let readRefused = rejected { _ = try store.find(named: planted.lastPathComponent, for: "utf8.txt") }
            let notACopy = try store.copies(of: "utf8.txt").allSatisfy { $0.name != planted.lastPathComponent }
            row("B06", "copy-that-is-a-link-is-not-a-copy", n, readRefused && notACopy)

            // B07: a link standing where an *ancestor* of the store must be,
            // the store's own folder a real directory inside the link's target.
            // Refusing a link at the leaf alone left this open: opening the leaf
            // walked through `ancestor` into the other project.
            let foreignRoot = home.appendingPathComponent("foreign/backups")
            try fm.createDirectory(at: foreignRoot, withIntermediateDirectories: true)
            let foreignBytes = Data("another project's file\n".utf8)
            let foreignName = copyName("utf8.txt", foreignBytes)
            try foreignBytes.write(to: foreignRoot.appendingPathComponent(foreignName))
            try Data("{\"\(foreignName)\":\"utf8.txt\"}".utf8)
                .write(to: foreignRoot.appendingPathComponent(FileBackups.manifestName))
            let anchored = home.appendingPathComponent("anchored")
            try fm.createDirectory(at: anchored, withIntermediateDirectories: true)
            let ancestor = anchored.appendingPathComponent("ancestor")
            try fm.createSymbolicLink(at: ancestor,
                                      withDestinationURL: home.appendingPathComponent("foreign"))
            let anchoredStore = FileBackups(directory: ancestor.appendingPathComponent("backups"))
            let anchoredTools = ProjectFileTools(root: try ScopedRoot(project), backups: anchoredStore)
            let anchoredBefore = try Data(contentsOf: file)
            let anchorIndex = rejected { _ = try anchoredStore.readManifest() }
            let anchorList = rejected { _ = try anchoredStore.all() }
            let anchorFind = rejected { _ = try anchoredStore.find(named: foreignName, for: "utf8.txt") }
            let anchorSave = rejected { _ = try anchoredStore.save(Data("lost\n".utf8), path: "utf8.txt") }
            let anchorPrune = rejected { try anchoredStore.prune() }
            let anchorRevert = rejected { _ = try anchoredTools.revertFile(arg(["path": "utf8.txt"])) }
            let anchorWrite = rejected {
                _ = try anchoredTools.writeFile(arg(["path": "utf8.txt", "content": "lost"]))
            }
            let anchoredKept = try Data(contentsOf: file) == anchoredBefore
            let foreignKept = ((try? fm.contentsOfDirectory(atPath: foreignRoot.path)) ?? []).sorted()
                == [foreignName, FileBackups.manifestName].sorted()
            // The control: an ordinary store beside the link, not reached
            // through it, still saves and reads back — the rule is about the
            // path, not about refusing everything under the caller's folder.
            let control = FileBackups(directory: anchored.appendingPathComponent("control/copies"))
            let controlName = try control.save(Data("kept\n".utf8), path: "utf8.txt")
            let controlBest = try control.newest(of: "utf8.txt")
            let controlOK = controlName != nil && controlBest?.data == Data("kept\n".utf8)
            let refusals = [anchorIndex, anchorList, anchorFind, anchorSave, anchorPrune,
                            anchorRevert, anchorWrite].filter { $0 }.count
            row("B07", "linked-ancestor-of-the-store-is-refused", n,
                refusals == 7 && anchoredKept && foreignKept && controlOK,
                detail: "refused \(refusals)/7 anchorKept \(anchoredKept) foreignKept \(foreignKept) control \(controlOK)")

            // B08: eight writers saving different files at once. Reading the
            // index, changing one entry and writing the whole thing back is not
            // one step, so two writers that overlap lose one entry — and a
            // rollback of a whole turn, which reads that index, then misses a
            // file that really changed.
            let concurrentStore = FileBackups(directory: home.appendingPathComponent("concurrent/copies"))
            let writers = 8
            let rounds = 4
            for round in 0 ..< rounds {
                let gate = DispatchGroup()
                let queue = DispatchQueue(label: "concurrent-saves", attributes: .concurrent)
                for writer in 0 ..< writers {
                    gate.enter()
                    queue.async {
                        defer { gate.leave() }
                        _ = try? concurrentStore.save(Data("r\(round)-w\(writer)\n".utf8),
                                                      path: "f\(round)-\(writer).txt")
                    }
                }
                guard gate.wait(timeout: .now() + 60) == .success else { break }
            }
            let concurrentIndex = try concurrentStore.readManifest()
            let concurrentListed = try concurrentStore.all()
            let expectedSaves = rounds * writers
            row("B08", "concurrent-saves-keep-every-entry", n,
                concurrentIndex.count == expectedSaves && concurrentListed.count == expectedSaves,
                detail: "index \(concurrentIndex.count) listed \(concurrentListed.count) of \(expectedSaves)")
        }
        print(String(decoding: try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
        if rows.contains(where: { ($0["pass"] as? Bool) != true }) { exit(1) }
    }
}
