@testable import ApelinAgent
import Dispatch
import Foundation
import Testing

// FORK-PERSONALISATION: IDE C1a recovery gates (owner, 2026-12-13).
@Suite("Recovery failures never permit project replacement")
struct BackupSafetyTests {
    let home: TemporaryHome
    let backups: FileBackups
    let tools: ProjectFileTools

    init() throws {
        home = try TemporaryHome()
        backups = FileBackups(directory: FileBackups.directory(for: home.project.name, dataRoot: home.dataRoot))
        tools = try ProjectFileTools(root: ScopedRoot(home.projectURL), backups: backups)
    }

    @Test
    func foreignCopyCannotReplaceAnotherFile() throws {
        defer { home.remove() }
        try home.write("a.txt", "first\n")
        try home.write("b.txt", "keep\n")
        _ = try tools.writeFile(["path": "a.txt", "content": "second\n"])
        let copy = try #require(try backups.copies(of: "a.txt").first)
        #expect(throws: (any Error).self) {
            _ = try tools.revertFile(["path": "b.txt", "backup": .string(copy.name)])
        }
        #expect(try home.read("b.txt") == "keep\n")
        #expect(try backups.copies(of: "b.txt").isEmpty)
    }

    @Test
    func damagedCopyCannotBeLoadedOrReused() throws {
        defer { home.remove() }
        let name = try #require(try backups.save(Data("first\n".utf8), path: "a.txt"))
        try Data("tampered\n".utf8).write(to: backups.directory.appendingPathComponent(name))
        #expect(throws: (any Error).self) { _ = try backups.find(named: name) }
        #expect(throws: (any Error).self) { _ = try backups.newest(of: "a.txt") }
        #expect(throws: (any Error).self) { _ = try backups.save(Data("first\n".utf8), path: "a.txt") }
    }

    @Test
    func corruptIndexBlocksWritePatchAndRevertWithoutChangingSource() throws {
        defer { home.remove() }
        try home.write("a.txt", "first\n")
        _ = try tools.writeFile(["path": "a.txt", "content": "second\n"])
        let index = backups.directory.appendingPathComponent(FileBackups.manifestName)
        let damaged = Data("not-json".utf8)
        try damaged.write(to: index)
        #expect(throws: (any Error).self) { _ = try tools.writeFile(["path": "a.txt", "content": "lost\n"]) }
        #expect(throws: (any Error).self) { _ = try tools.patchFile(["path": "a.txt", "old_text": "second", "new_text": "lost"]) }
        #expect(throws: (any Error).self) { _ = try tools.revertFile(["path": "a.txt"]) }
        #expect(try home.read("a.txt") == "second\n")
        #expect(try Data(contentsOf: index) == damaged)
    }

    @Test
    func failedOrMissingRecoveryStoreNeverAllowsReplacement() throws {
        defer { home.remove() }
        try home.write("a.txt", "keep\n")
        let blocked = home.home.appendingPathComponent("blocked")
        try Data("not a directory".utf8).write(to: blocked)
        let bad = ProjectFileTools(root: try ScopedRoot(home.projectURL), backups: FileBackups(directory: blocked))
        let none = ProjectFileTools(root: try ScopedRoot(home.projectURL))
        for writer in [bad, none] {
            #expect(throws: (any Error).self) { _ = try writer.writeFile(["path": "a.txt", "content": "lost\n"]) }
            #expect(throws: (any Error).self) { _ = try writer.patchFile(["path": "a.txt", "old_text": "keep", "new_text": "lost"]) }
            #expect(try home.read("a.txt") == "keep\n")
        }
        _ = try none.createFile(["path": "new.txt", "content": "new\n"])
        #expect(try home.read("new.txt") == "new\n")
    }

    @Test
    func aStoreFolderThatIsALinkIntoAnotherProjectIsRefused() throws {
        defer { home.remove() }
        try home.write("a.txt", "keep\n")
        // Another project's store, holding a real copy and a real index: read by
        // path through a linked folder, these answered as this project's own.
        let other = home.home.appendingPathComponent("other-project/backups", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let foreign = Data("another project's file\n".utf8)
        let foreignName = try #require(try FileBackups(directory: other).save(foreign, path: "a.txt"))
        let linked = home.home.appendingPathComponent("linked-copies", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: other)
        let store = FileBackups(directory: linked)
        #expect(throws: (any Error).self) { _ = try store.readManifest() }
        #expect(throws: (any Error).self) { _ = try store.all() }
        #expect(throws: (any Error).self) { _ = try store.find(named: foreignName, for: "a.txt") }
        #expect(throws: (any Error).self) { _ = try store.save(Data("lost\n".utf8), path: "a.txt") }
        let linkedTools = ProjectFileTools(root: try ScopedRoot(home.projectURL), backups: store)
        #expect(throws: (any Error).self) { _ = try linkedTools.writeFile(["path": "a.txt", "content": "lost\n"]) }
        #expect(throws: (any Error).self) { _ = try linkedTools.revertFile(["path": "a.txt"]) }
        // Nothing here changed, and nothing was written into the other project.
        #expect(try home.read("a.txt") == "keep\n")
        #expect(try FileManager.default.contentsOfDirectory(atPath: other.path).sorted() == ["paths.json", foreignName].sorted())
    }

    @Test
    func binaryAndInvalidUTF8EditsAreRefusedBeforeBackup() throws {
        defer { home.remove() }
        for bytes in [Data([97, 0, 98]), Data([97, 255, 98])] {
            try bytes.write(to: home.projectURL.appendingPathComponent("binary.txt"))
            #expect(throws: (any Error).self) { _ = try tools.patchFile(["path": "binary.txt", "old_text": "a", "new_text": "z"]) }
            #expect(try Data(contentsOf: home.projectURL.appendingPathComponent("binary.txt")) == bytes)
            #expect(try backups.copies(of: "binary.txt").isEmpty)
        }
    }

    @Test
    func pathHashMustNotBeMistakenForContentDeduplication() throws {
        defer { home.remove() }
        _ = try backups.save(Data("old".utf8), path: "a.txt")
        let name = try #require(try backups.save(Data("a.txt".utf8), path: "a.txt"))
        #expect(try backups.find(named: name)?.data == Data("a.txt".utf8))
        #expect(try backups.copies(of: "a.txt").count == 2)
    }

    @Test
    func missingIndexInExistingStoreIsNotAReset() throws {
        defer { home.remove() }
        _ = try backups.save(Data("first".utf8), path: "a.txt")
        try FileManager.default.removeItem(at: backups.directory.appendingPathComponent(FileBackups.manifestName))
        #expect(throws: (any Error).self) { _ = try backups.save(Data("second".utf8), path: "a.txt") }
        #expect(try backups.copies(of: "a.txt").count == 1)
    }

    @Test
    func editKeepsExactUTF8CRLFModeAndTheExpectedSnapshot() throws {
        defer { home.remove() }
        let before = Data("Sếp\r\nvalue = 1\r\n".utf8)
        let file = home.projectURL.appendingPathComponent("utf8.txt")
        try before.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path)
        _ = try tools.patchFile(["path": "utf8.txt", "old_text": "1", "new_text": "2", "expected_sha256": .string(ProjectFileTools.digest(before))])
        #expect(try Data(contentsOf: file) == Data("Sếp\r\nvalue = 2\r\n".utf8))
        #expect(try backups.newest(of: "utf8.txt")?.data == before)
        let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o640)
        #expect(throws: (any Error).self) {
            _ = try tools.patchFile(["path": "utf8.txt", "old_text": "2", "new_text": "3", "expected_sha256": .string(ProjectFileTools.digest(before))])
        }
        #expect(try Data(contentsOf: file) == Data("Sếp\r\nvalue = 2\r\n".utf8))
    }

    @Test
    func aLinkAboveTheStoreFolderIsRefused() throws {
        defer { home.remove() }
        try home.write("a.txt", "keep\n")
        // Another project's store, with a real copy and a real index, and a
        // link standing where *one of the store's parents* should be. Refusing
        // a link at the store's own folder alone left this open: opening that
        // folder by path walked through the linked parent into the other
        // project, so its copies read as this project's own.
        let other = home.home.appendingPathComponent("other-project/backups", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let foreign = Data("another project's file\n".utf8)
        let foreignName = try #require(try FileBackups(directory: other).save(foreign, path: "a.txt"))
        let anchored = home.home.appendingPathComponent("anchored", isDirectory: true)
        try FileManager.default.createDirectory(at: anchored, withIntermediateDirectories: true)
        let link = anchored.appendingPathComponent("ancestor")
        try FileManager.default.createSymbolicLink(at: link,
                                                  withDestinationURL: home.home.appendingPathComponent("other-project"))
        let store = FileBackups(directory: link.appendingPathComponent("backups"))
        #expect(throws: (any Error).self) { _ = try store.readManifest() }
        #expect(throws: (any Error).self) { _ = try store.all() }
        #expect(throws: (any Error).self) { _ = try store.find(named: foreignName, for: "a.txt") }
        #expect(throws: (any Error).self) { _ = try store.save(Data("lost\n".utf8), path: "a.txt") }
        #expect(throws: (any Error).self) { try store.prune() }
        let writer = ProjectFileTools(root: try ScopedRoot(home.projectURL), backups: store)
        #expect(throws: (any Error).self) { _ = try writer.writeFile(["path": "a.txt", "content": "lost\n"]) }
        #expect(throws: (any Error).self) { _ = try writer.revertFile(["path": "a.txt"]) }
        // Nothing here changed, and nothing was written into the other project.
        #expect(try home.read("a.txt") == "keep\n")
        #expect(try FileManager.default.contentsOfDirectory(atPath: other.path).sorted() == ["paths.json", foreignName].sorted())
        // The rule is about that path, not about refusing every store beside
        // it: an ordinary one under the same folder still saves and reads back.
        let control = FileBackups(directory: anchored.appendingPathComponent("control/copies", isDirectory: true))
        let name = try #require(try control.save(Data("kept\n".utf8), path: "a.txt"))
        #expect(try control.find(named: name)?.data == Data("kept\n".utf8))
    }

    @Test
    func concurrentSavesKeepEveryEntry() throws {
        defer { home.remove() }
        // Reading the index, changing one entry and writing the whole thing
        // back must be one thing: two saves that overlap otherwise each write
        // the whole index and one of the two entries is lost, and a rollback of
        // a whole turn, which reads that index, then misses a file that really
        // changed.
        let store = FileBackups(directory: home.home.appendingPathComponent("concurrent/copies", isDirectory: true))
        let writers = 8
        let rounds = 4
        for round in 0 ..< rounds {
            let gate = DispatchGroup()
            let queue = DispatchQueue(label: "concurrent-saves", attributes: .concurrent)
            for writer in 0 ..< writers {
                gate.enter()
                queue.async {
                    defer { gate.leave() }
                    _ = try? store.save(Data("r\(round)-w\(writer)\n".utf8), path: "f\(round)-\(writer).txt")
                }
            }
            #expect(gate.wait(timeout: .now() + 60) == .success)
        }
        let expected = rounds * writers
        #expect(try store.readManifest().count == expected)
        #expect(try store.all().count == expected)
    }
}
