import ApelinCore
import Foundation
import XCTest

final class SkillLearnedMarkerTests: XCTestCase {
    private func makeRoot() throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("apelin-learned-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url.resolvingSymlinksInPath()
    }

    private func makeSkill(_ name: String, at root: URL) throws {
        let folder = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("---\nname: \(name)\n".utf8).write(to: folder.appendingPathComponent("SKILL.md"))
    }

    func testMarkerReadsBackFromAndAt() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeSkill("demo", at: root)
        let folder = SkillFolder(root: root)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try folder.markLearned(at: "demo", from: "https://example.test/demo", at: date)
        XCTAssertEqual(folder.learned(at: "demo"), SkillFolder.Learned(from: "https://example.test/demo", at: date))
        XCTAssertEqual(folder.learned(at: "demo")?.from, "https://example.test/demo")
        XCTAssertEqual(folder.learned(at: "demo")?.at, date)
    }

    func testNoMarkerReturnsNil() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeSkill("demo", at: root)
        let folder = SkillFolder(root: root)
        XCTAssertNil(folder.learned(at: "demo"))
        XCTAssertNil(folder.learned(at: "missing"))
    }

    func testBrokenMarkerReturnsNilWithoutThrowing() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeSkill("demo", at: root)
        try makeSkill("huge", at: root)
        let folder = SkillFolder(root: root)
        try Data("not json".utf8).write(to: root.appendingPathComponent("demo").appendingPathComponent(SkillFolder.learnedFileName))
        try Data(String(repeating: "x", count: 4097).utf8).write(to: root.appendingPathComponent("huge").appendingPathComponent(SkillFolder.learnedFileName))
        XCTAssertNil(folder.learned(at: "demo"))
        XCTAssertNil(folder.learned(at: "huge"))
    }

    func testSecondMarkKeepsTheFirstFromAndAt() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeSkill("demo", at: root)
        let folder = SkillFolder(root: root)
        let first = SkillFolder.Learned(from: "first", at: Date(timeIntervalSince1970: 1_700_000_000))
        let second = SkillFolder.Learned(from: "second", at: Date(timeIntervalSince1970: 1_800_000_000))
        try folder.markLearned(at: "demo", from: first.from, at: first.at)
        try folder.markLearned(at: "demo", from: second.from, at: second.at)
        XCTAssertEqual(folder.learned(at: "demo"), first)
    }

    func testMarkRefusesPathsOutsideTheFolderAndNonSkillFolders() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = SkillFolder(root: root)
        try Data("x".utf8).write(to: root.appendingPathComponent("plain.txt"))
        XCTAssertThrowsError(try folder.markLearned(at: "plain.txt", from: "source", at: Date())) {
            XCTAssertEqual($0 as? SkillFolder.Failure, .notASkill)
        }
        XCTAssertThrowsError(try folder.markLearned(at: "..", from: "source", at: Date())) {
            XCTAssertEqual($0 as? SkillFolder.Failure, .invalidLocation)
        }
        let outside = root.deletingLastPathComponent()
            .appendingPathComponent("apelin-outside-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        try makeSkill("skill", at: outside)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: outside)
        XCTAssertThrowsError(try folder.markLearned(at: "link/skill", from: "source", at: Date())) {
            XCTAssertEqual($0 as? SkillFolder.Failure, .invalidLocation)
        }
        XCTAssertNil(folder.learned(at: "link/skill"))
    }
}
