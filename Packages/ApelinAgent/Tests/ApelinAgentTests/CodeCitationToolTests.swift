@testable import ApelinAgent
import ApelinCore
import enum ApelinProtocol.AgentToolName
import Foundation
import KWWKAI
import Testing

// FORK-PERSONALISATION: IDE C3c — ca kiểm cho phần trích dẫn vừa nối vào câu
// trả lời của agent (owner, 2026-12-14).
//
// What it holds: a citation is pinned to the file as it was read, and a file
// whose content changed is stale rather than "still true"; a citation whose
// fingerprint does not match is never lifted to current; a path that leaves
// the project is unknown, and the search never reads another project; and the
// tool is a reading — no card, the read preset, and the file it read is left
// byte for byte as it was.

/// A symbol's citations, and what they are now, as `code_citations` answers.
@Suite("Code citations")
struct CodeCitationToolTests {
    private struct Answer: Decodable {
        struct File: Decodable {
            var path: String
            var contentHash: String
            var citations: Int
            var generated: Bool
        }

        struct Citation: Decodable {
            var path: String
            var line: Int
            var text: String
            var relation: String
            var evidence: String
            var confidence: String
            var matches: Int
            var contentHash: String
            var state: String
        }

        var schemaVersion: Int
        var symbol: String
        var root: String?
        var files: [File]
        var citations: [Citation]
        var scannedFiles: Int
        var truncated: Bool
        var note: String
        var notes: [String]
    }

    private struct Check: Decodable {
        struct Result: Decodable {
            var path: String
            var line: Int?
            var symbol: String?
            var contentHash: String
            var state: String
        }

        var checked: Int
        var allCurrent: Bool
        var summary: String
        var citations: [Result]
        var note: String
    }

    /// What a tool answered, read as the model reads it.
    private static func decoded<T: Decodable>(_ type: T.Type, _ answer: some Encodable) throws -> T {
        try JSONDecoder().decode(T.self, from: try JSONEncoder().encode(answer))
    }

    /// The citations a `resolve` answered, as a `check` takes them back.
    ///
    /// The type is spelled `KWWKAI.JSONValue`: `ApelinCore` declares a
    /// `JSONValue` of its own, and a bare name here is ambiguous.
    private static func pinned(_ answer: Answer) -> KWWKAI.JSONValue {
        .object([
            "citations": .array(answer.citations.map { citation in
                .object(["path": .string(citation.path), "content_hash": .string(citation.contentHash)])
            }),
        ])
    }

    /// The tools against one project's root.
    private static func tools(_ home: TemporaryHome) throws -> CodeCitationTools {
        CodeCitationTools(root: try ScopedRoot(home.projectURL))
    }

    @Test
    func `a citation is pinned to the file it read, and says when that file changes`() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.write("Sources/Greeter.swift", "struct Greeter {\n    let name: String\n}\n")
        try home.write("Sources/Use.swift", "// greets with Greeter twice: Greeter\nlet g = Greeter()\n")
        try home.write("Sources/Factory.swift", "func makeGreeterFactory() -> GreeterFactory { GreeterFactory() }\n")
        let tools = try Self.tools(home)

        let answer = try Self.decoded(Answer.self, try tools.resolve(["symbol": .string("Greeter")]))
        #expect(answer.schemaVersion == 1)
        #expect(answer.symbol == "Greeter")
        #expect(answer.truncated == false)
        #expect(answer.root == ".")

        // The declaration, and a use, both found.
        let declaration = try #require(answer.citations.first { $0.relation == "declaration" })
        #expect(declaration.path == "Sources/Greeter.swift")
        #expect(declaration.line == 1)
        #expect(declaration.evidence == "keyword")
        #expect(declaration.state == "current")
        #expect(answer.citations.contains { $0.path == "Sources/Use.swift" && $0.relation == "reference" && $0.evidence == "word" })
        // Two hits on one line are one citation, and said to be two; the
        // whole file's hits add up across its citations.
        #expect(answer.citations.first { $0.path == "Sources/Use.swift" }?.matches == 2)
        #expect(answer.citations.filter { $0.path == "Sources/Use.swift" }.map(\.matches).reduce(0, +) == 3)

        // A hit is a candidate, never a resolved relation.
        #expect(answer.citations.allSatisfy { $0.confidence == "low" })
        #expect(answer.citations.allSatisfy { MemorySource.isValidHash($0.contentHash) })

        // `Greeter` is a whole word: `GreeterFactory` is a different name.
        #expect(!answer.citations.contains { $0.path == "Sources/Factory.swift" })
        #expect(answer.files.count == 2)
        // One fingerprint per file, shared by every citation in it.
        #expect(Set(answer.citations.map(\.contentHash)).count == answer.files.count)
        #expect(answer.files.first { $0.path == "Sources/Use.swift" }?.citations == 2)

        // Read again now: everything still holds.
        let before = try Self.decoded(Check.self, try tools.check(Self.pinned(answer)))
        #expect(before.checked == answer.citations.count)
        #expect(before.allCurrent)
        #expect(before.citations.allSatisfy { $0.state == "current" })

        // The file changes: that citation is stale, and the other still holds.
        try home.write("Sources/Use.swift", "// removed the uses\nlet g = 1\n")
        let changed = try Self.decoded(Check.self, try tools.check(Self.pinned(answer)))
        #expect(!changed.allCurrent)
        #expect(changed.citations.first { $0.path == "Sources/Use.swift" }?.state == "stale")
        #expect(changed.citations.first { $0.path == "Sources/Greeter.swift" }?.state == "current")
        #expect(changed.summary.contains("stale"))

        // The file is removed: gone, never pointed at another file of that name.
        try FileManager.default.removeItem(at: home.projectURL.appendingPathComponent("Sources/Use.swift"))
        let removed = try Self.decoded(Check.self, try tools.check(Self.pinned(answer)))
        #expect(removed.citations.first { $0.path == "Sources/Use.swift" }?.state == "gone")

        // A fingerprint that does not match is stale, never current.
        let wrong = KWWKAI.JSONValue.object([
            "citations": .array([.object([
                "path": .string("Sources/Greeter.swift"),
                "content_hash": .string("sha256:" + String(repeating: "0", count: 64)),
            ])]),
        ])
        let mismatched = try Self.decoded(Check.self, try tools.check(wrong))
        #expect(mismatched.citations.first?.state == "stale")

        // A path that leaves the project is unknown: not a conclusion.
        let outside = KWWKAI.JSONValue.object([
            "citations": .array([.object([
                "path": .string("../outside.swift"),
                "content_hash": .string(answer.citations[0].contentHash),
            ])]),
        ])
        #expect(try Self.decoded(Check.self, try tools.check(outside)).citations.first?.state == "unknown")

        // The reading changed nothing on disk.
        #expect(try home.read("Sources/Greeter.swift") == "struct Greeter {\n    let name: String\n}\n")
    }

    @Test
    func `a check refuses a citation with no usable fingerprint`() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.write("a.swift", "let a = 1\n")
        let tools = try Self.tools(home)
        // No citations at all, an empty list, a missing path, a hash that is
        // not one this store wrote: each is refused with what to send.
        #expect(throws: ToolArgumentError.self) { try tools.check([:]) }
        #expect(throws: ToolArgumentError.self) { try tools.check(["citations": .array([])]) }
        #expect(throws: ToolArgumentError.self) {
            try tools.check(["citations": .array([.object(["content_hash": .string("sha256:" + String(repeating: "a", count: 64))])])])
        }
        #expect(throws: ToolArgumentError.self) {
            try tools.check(["citations": .array([.object(["path": .string("a.swift"), "content_hash": .string("abc")])])])
        }
        #expect(throws: ToolArgumentError.self) { try tools.check(["citations": .string("a.swift")]) }
        // And resolve needs a name that a whole-word search can mean.
        #expect(throws: ToolArgumentError.self) { try tools.resolve([:]) }
        #expect(throws: ToolArgumentError.self) { try tools.resolve(["symbol": .string("Foo Bar")]) }
    }

    @Test
    func `the search never leaves the project it belongs to`() throws {
        // The two homes must not share a project name. With both called
        // "Hello" — what `TemporaryHome()` gives — `"../Hello"` spelled from
        // one project is that project itself, so such a spelling tests
        // nothing. Measured on the device with this very code: `"../Hello"`
        // with both named Hello resolves inside and finds the citation, while
        // the spellings below are all refused.
        let mine = try TemporaryHome(projectName: "Here")
        let other = try TemporaryHome(projectName: "Away")
        defer { mine.remove(); other.remove() }
        try other.write("Sources/Greeter.swift", "struct Greeter {}\n")
        let tools = try Self.tools(mine)
        // One level up, the Projects folder above it, the other project named
        // in full, and a home-relative path: each refused before anything is
        // read.
        for path in ["..", "../Projects", other.projectURL.path, "~"] {
            #expect(throws: ToolArgumentError.self) {
                try tools.resolve(["symbol": .string("Greeter"), "path": .string(path)])
            }
        }
        // And with no path named, the other project's symbol is not found.
        let answer = try Self.decoded(Answer.self, try tools.resolve(["symbol": .string("Greeter")]))
        #expect(answer.citations.isEmpty)
        #expect(answer.files.isEmpty)
        // The boundary is the project's own edge, not every path: a folder of
        // this project is read, and answered.
        try mine.write("Sources/Greeter.swift", "struct Greeter {}\n")
        let inside = try Self.decoded(Answer.self, try tools.resolve(["symbol": .string("Greeter"), "path": .string("Sources")]))
        #expect(inside.citations.contains { $0.relation == "declaration" })
        #expect(inside.files.map(\.path) == ["Sources/Greeter.swift"])
    }

    @Test
    func `a generated file is flagged, a binary one is left unread, and a cut is said`() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.write("Sources/Gen.swift", "// Generated by a tool. DO NOT EDIT.\nstruct Greeter {}\n")
        try home.write("Sources/Plain.swift", "struct Greeter {}\nstruct Greeter2 {}\n")
        let directory = home.projectURL.appendingPathComponent("Sources", isDirectory: true)
        try Data("struct Greeter {\u{0}}\n".utf8).write(to: directory.appendingPathComponent("Blob.swift"))
        let tools = try Self.tools(home)

        let cut = try Self.decoded(Answer.self, try tools.resolve(["symbol": .string("Greeter"), "max_citations": .int(1)]))
        #expect(cut.truncated)
        #expect(cut.citations.count == 1)

        let answer = try Self.decoded(Answer.self, try tools.resolve(["symbol": .string("Greeter")]))
        // The binary file is not read, and the generated one is said to be.
        #expect(!answer.citations.contains { $0.path == "Sources/Blob.swift" })
        #expect(answer.files.first { $0.path == "Sources/Gen.swift" }?.generated == true)
        #expect(answer.files.first { $0.path == "Sources/Plain.swift" }?.generated == false)
        #expect(answer.notes.contains { $0.contains("generated") })
    }

    /// A tool added without a place in the gate, the catalogue and the app's
    /// own title does not build; this holds what the wiring has to keep.
    @Test
    func `code_citations is a reading, offered and answered like one`() throws {
        #expect(AgentToolName.codeCitations.rawValue == "code_citations")
        #expect(AgentToolName.codeCitations.risk == .readOnly)
        #expect(AgentToolName.codeCitations.changesNothing)
        #expect(!AgentToolName.codeCitations.isSensitiveRead)
        let policy = ApprovalPolicy(mode: .confirm)
        #expect(policy.presets.readTools.contains(.codeCitations))
        #expect(!policy.presets.systemTools.contains(.codeCitations))
        #expect(!AgentToolName.codeCitations.summary.isEmpty)
        #expect(!ToolReason.adding(to: AgentToolName.codeCitations.parameters).canonicalJSON.isEmpty)
    }

    /// The call as the session runs it, over the session's own project: the
    /// answer comes back as the tool's JSON, and nothing on disk moves.
    @Test(.timeLimit(.minutes(1)))
    func `the session's runner answers a citation call without a card`() async throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.write("Sources/Greeter.swift", "struct Greeter {}\n")
        let runner = try ToolRunner(
            sessionID: UUID().uuidString,
            project: home.project,
            root: ScopedRoot(home.projectURL),
            policy: ApprovalPolicy(mode: .confirm),
            backend: MockBackend(),
            digests: MockDigestLedger(),
            gate: ApprovalGate { _ in },
        )
        let result = try await runner.run(
            .local(.codeCitations),
            toolCallID: UUID().uuidString,
            arguments: ["symbol": "Greeter"],
            cancellation: nil,
            mcp: nil,
        )
        let text = result.content.compactMap { block -> String? in
            if case let .text(text) = block { return text.text }
            return nil
        }.joined()
        let answer = try JSONDecoder().decode(Answer.self, from: Data(text.utf8))
        #expect(answer.citations.count == 1)
        #expect(answer.citations.first?.relation == "declaration")
        #expect(try home.read("Sources/Greeter.swift") == "struct Greeter {}\n")
    }
}
