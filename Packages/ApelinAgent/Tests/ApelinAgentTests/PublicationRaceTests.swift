@testable import ApelinAgent
import Foundation
import Testing

/// A publication replaces a file only while it still holds the bytes the write
/// was based on: a revision that arrived in between keeps its place and the
/// call is refused, instead of being quietly overwritten.
///
/// FORK-PERSONALISATION: publish only over the file that was read
/// (Datkep92, 2026-12-13).
@Suite("Publishing over the file that was read, not over whatever is there")
struct PublicationRaceTests {
    let home: TemporaryHome
    let root: ScopedRoot
    let tools: ProjectFileTools

    init() throws {
        home = try TemporaryHome()
        root = try ScopedRoot(home.projectURL)
        tools = ProjectFileTools(
            root: root,
            backups: FileBackups(directory: FileBackups.directory(for: home.project.name, dataRoot: home.dataRoot)),
        )
    }

    /// The temporary a publication stages beside its target, if one were left
    /// behind by a refusal.
    private func staged(_ name: String) throws -> [String] {
        let entries = try FileManager.default.contentsOfDirectory(atPath: home.projectURL.path)
        return entries.filter { $0.hasPrefix(".\(name).apelin-") }
    }

    @Test
    func `a writer that got there first keeps its revision and the call is refused`() throws {
        defer { home.remove() }
        try home.write("notes.txt", "theirs\n")
        let target = try root.resolveForWrite("notes.txt")
        #expect(throws: PathPolicyError.conflict("notes.txt")) {
            try target.commit(Data("mine\n".utf8), replacing: Data("what was read\n".utf8))
        }
        #expect(try home.read("notes.txt") == "theirs\n")
        let left = try staged("notes.txt")
        #expect(left.isEmpty, "a refused publication leaves no temporary")
    }

    @Test
    func `of two writers from one revision exactly one is published`() throws {
        defer { home.remove() }
        try home.write("notes.txt", "base\n")
        try root.resolveForWrite("notes.txt").commit(Data("first\n".utf8), replacing: Data("base\n".utf8))
        #expect(try home.read("notes.txt") == "first\n")
        let second = try root.resolveForWrite("notes.txt")
        #expect(throws: PathPolicyError.conflict("notes.txt")) {
            try second.commit(Data("second\n".utf8), replacing: Data("base\n".utf8))
        }
        #expect(try home.read("notes.txt") == "first\n")
        // What is there now is what the next write is based on, and it goes through.
        try second.commit(Data("third\n".utf8), replacing: Data("first\n".utf8))
        #expect(try home.read("notes.txt") == "third\n")
        let left = try staged("notes.txt")
        #expect(left.isEmpty)
    }

    @Test
    func `a file under a directory that was not there yet is created`() throws {
        defer { home.remove() }
        // The create path publishes with link(2), which must be read the right
        // way round: a report of ENOENT on a name that is there is a bug that
        // leaves the file behind and fails the call (CI run 49065186162).
        let written = try tools.writeFile(["path": "made/notes.txt", "content": "fresh\n"])
        #expect(try home.read("made/notes.txt") == "fresh\n")
        #expect(written.hasPrefix("Created made/notes.txt (6 bytes"))
        let created = try tools.createFile(["path": "made/one.txt", "content": "one\n"])
        #expect(created.hasPrefix("Created made/one.txt"))
        #expect(try home.read("made/one.txt") == "one\n")
        let left = try FileManager.default.contentsOfDirectory(
            atPath: home.projectURL.appendingPathComponent("made").path,
        )
        #expect(left.sorted() == ["notes.txt", "one.txt"], "a publication leaves no temporary")
    }

    @Test
    func `a file that appeared while it was being written is not replaced`() throws {
        defer { home.remove() }
        let missing = try root.resolveForWrite("new.txt")
        #expect(!missing.exists)
        try home.write("new.txt", "theirs\n")
        #expect(throws: PathPolicyError.alreadyExists("new.txt")) {
            try missing.commit(Data("mine\n".utf8), replacing: nil)
        }
        #expect(try home.read("new.txt") == "theirs\n")
        let left = try staged("new.txt")
        #expect(left.isEmpty)
    }
}
