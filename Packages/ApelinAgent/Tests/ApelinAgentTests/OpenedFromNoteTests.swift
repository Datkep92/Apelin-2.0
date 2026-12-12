// FORK-PERSONALISATION: gửi ngay mở phiên con (owner, 12/12/2026)

@testable import ApelinAgent
import enum ApelinProtocol.ApprovalMode
import Foundation
import Testing

/// Send Now takes what the reader typed and starts a conversation of its own
/// beside the turn that is running, which goes on untouched. The reader's words
/// cross over as typed, so where the new conversation came from — and how to
/// work beside that turn — is said in the `<system-state>` block of every
/// message it is sent, never in the message itself.
@Suite("A conversation opened from another one")
struct OpenedFromNoteTests {
    private static let source = SystemStateSource(
        languages: { ["vi-VN", "en-US"] },
        region: { "VN" },
        now: { Date(timeIntervalSince1970: 1_797_000_000) },
        timeZone: { TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current },
    )

    private static func block(_ openedFrom: SystemState.OpenedFrom?) -> String {
        SystemState.make(SystemState.facts(source, mode: .confirm, openedFrom: openedFrom))
    }

    /// The line the block carries, and nothing else in it, so a change of
    /// wording elsewhere does not hide this one.
    private static func openedLines(_ block: String) -> [String] {
        block.components(separatedBy: "\n").filter { $0.hasPrefix("- Opened from ") }
    }

    @Test("the opener is named with its own link, and the turn it was in")
    func `the note names the conversation it came from`() {
        let lines = Self.openedLines(Self.block(
            SystemState.OpenedFrom(title: "Sửa nút gửi", link: "apelin://conversation/abc-123"),
        ))
        #expect(lines.count == 1)
        let line = lines.first ?? ""
        #expect(line.contains("Sửa nút gửi"))
        #expect(line.contains("apelin://conversation/abc-123"))
        #expect(line.contains("middle of a turn"))
        #expect(line.contains("leave the files it is changing alone"))
    }

    @Test("an opener with no name is still placed, and never as an empty name")
    func `an unnamed opener is described rather than named`() {
        let lines = Self.openedLines(Self.block(
            SystemState.OpenedFrom(title: nil, link: "apelin://conversation/abc-123"),
        ))
        #expect(lines.count == 1)
        let line = lines.first ?? ""
        #expect(line.contains("another conversation"))
        #expect(line.contains("apelin://conversation/abc-123"))
        #expect(!line.contains("“”"))
    }

    @Test("a conversation the reader started says nothing about an opener")
    func `a conversation started by the reader has no note`() {
        #expect(Self.openedLines(Self.block(nil)).isEmpty)
    }
}
