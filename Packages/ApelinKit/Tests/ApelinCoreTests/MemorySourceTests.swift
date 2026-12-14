import ApelinCore
import Foundation
import XCTest

/// A memory's sources: the file is read once to be fingerprinted, and read
/// again to say whether what the record was written against is still there.
final class MemorySourceTests: XCTestCase {
    private func file(_ root: URL, _ name: String, _ text: String) throws -> String {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url.path
    }

    func testStatesFollowThePinnedContentAndNeverGuess() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try file(root, "Sources/One.swift", "let one = 1\n")
        let pinned = MemorySource(path: "Sources/One.swift", contentHash: MemorySource.digest(ofFileAt: root.appendingPathComponent("Sources/One.swift").path))
        XCTAssertEqual(pinned.contentHash.map(MemorySource.isValidHash), true)
        XCTAssertEqual(pinned.state(inRoot: root.path), .current)

        // The same symbol, the file changed: stale, never "still current".
        _ = try file(root, "Sources/One.swift", "let one = 2\n")
        XCTAssertEqual(pinned.state(inRoot: root.path), .stale)

        // A file that is not there is gone; nothing is looked up by name.
        try FileManager.default.removeItem(at: root.appendingPathComponent("Sources/One.swift"))
        XCTAssertEqual(pinned.state(inRoot: root.path), .gone)

        // A record that names a file without pinning it proves nothing.
        let unpinned = MemorySource(path: "Sources/One.swift")
        XCTAssertNil(unpinned.contentHash)
        XCTAssertEqual(unpinned.state(inRoot: root.path), .unpinned)

        // A path that leaves the project, and one that resolves through a
        // link to outside it, are `unknown` — not read, not "current".
        let outside = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: outside) }
        let secret = try file(outside, "Secret.swift", "let secret = 1\n")
        let escaping = MemorySource(path: "../secret", contentHash: MemorySource.digest(ofFileAt: secret))
        XCTAssertEqual(escaping.state(inRoot: root.path), .unknown)
        XCTAssertEqual(MemorySource(path: "/etc/passwd", contentHash: escaping.contentHash).state(inRoot: root.path), .unknown)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("Linked.swift"),
            withDestinationURL: URL(fileURLWithPath: secret),
        )
        let linked = MemorySource(path: "Linked.swift", contentHash: MemorySource.digest(ofFileAt: secret))
        XCTAssertEqual(linked.state(inRoot: root.path), .unknown)

        // A file larger than the fingerprint reads is not known, not current.
        let huge = root.appendingPathComponent("Huge.json")
        try Data(repeating: 0x41, count: MemorySource.maximumFileBytes + 1).write(to: huge)
        XCTAssertNil(MemorySource.digest(ofFileAt: huge.path))
    }

    func testDigestRefusesDirectoriesAndMissingFiles() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertNil(MemorySource.digest(ofFileAt: root.path))
        XCTAssertNil(MemorySource.digest(ofFileAt: root.appendingPathComponent("absent").path))
        let path = try file(root, "A.txt", "a")
        XCTAssertEqual(MemorySource.digest(ofFileAt: path), MemorySource.digest(ofFileAt: path))
        XCTAssertNotEqual(MemorySource.digest(ofFileAt: path), MemorySource.digest(ofFileAt: try file(root, "B.txt", "b")))
    }

    func testStoreKeepsSourcesAndRefusesOnesItCannotHaveWritten() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MemoryStore(root: root)
        let hash = MemorySource.digest(ofFileAt: try file(root, "A.swift", "let a = 1\n"))
        let record = MemoryRecord(
            title: "Entry point",
            body: "main starts the app.",
            projectID: "p",
            sources: [MemorySource(path: "A.swift", contentHash: hash, line: 1, symbol: "main")],
        )
        let saved = try store.save(record, revision: store.read().revision)
        XCTAssertEqual(try MemoryStore(root: root).read(), saved)
        XCTAssertEqual(saved.records.first?.sources, record.sources)

        func refused(_ sources: [MemorySource]) throws {
            let bad = MemoryRecord(title: "Bad", body: "Text", sources: sources)
            XCTAssertThrowsError(try store.save(bad, revision: saved.revision)) {
                XCTAssertEqual($0 as? MemoryStoreError, .invalidContent)
            }
        }
        try refused([MemorySource(path: "/etc/passwd")])
        try refused([MemorySource(path: "../outside")])
        try refused([MemorySource(path: "~/notes")])
        try refused([MemorySource(path: "")])
        try refused([MemorySource(path: "a\u{0}b")])
        try refused([MemorySource(path: "A.swift", contentHash: "md5:abc")])
        try refused([MemorySource(path: "A.swift", contentHash: hash, line: 0)])
        try refused([MemorySource(path: "A.swift"), MemorySource(path: "A.swift")])
        try refused((0 ... MemorySource.maximumSources).map { MemorySource(path: "F\($0).swift") })
        XCTAssertEqual(try store.read(), saved, "a refused record left the store as it was")
    }

    func testARecordAnEarlierBuildWroteStillReads() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let revision = UUID().uuidString.lowercased()
        let id = UUID().uuidString.lowercased()
        let json = """
        {"revision":"\(revision)","records":[{"body":"Short replies.","id":"\(id)","title":"Style"}]}
        """
        try Data(json.utf8).write(to: root.appendingPathComponent("memories.json"))
        let snapshot = try MemoryStore(root: root).read()
        XCTAssertEqual(snapshot.revision, revision)
        XCTAssertEqual(snapshot.records.count, 1)
        XCTAssertEqual(snapshot.records.first?.title, "Style")
        XCTAssertNil(snapshot.records.first?.sources)
    }
}