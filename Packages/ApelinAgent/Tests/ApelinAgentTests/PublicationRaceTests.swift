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

    init() throws {
        home = try TemporaryHome()
        root = try ScopedRoot(home.projectURL)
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
