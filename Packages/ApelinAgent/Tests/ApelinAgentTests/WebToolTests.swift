// FORK-PERSONALISATION: công cụ điều khiển trang web trong chat (owner, 10/12/2026)
@testable import ApelinAgent
import ApelinCore
import Foundation
import KWWKAI
import Testing

/// `apelin_page`: what a call is allowed to say, how the request is shaped
/// for the app, and what it does with the app's answer — including an answer
/// that never comes, which is what a backgrounded Apelin gives. Nothing here
/// opens a page: the app is the other process, and the tests stand in for it
/// on disk.
@Suite("Driving the web page a chat shows")
struct WebToolTests {
    private func invocation(_ fields: [String: KWWKAI.JSONValue]) throws -> WebPageTool.Invocation {
        try WebPageTool.invocation(from: .object(fields))
    }

    private func scratchDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("apelin-page-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Every action asks for the fields it needs, and nothing else: a call
    /// that has not said enough is refused before anyone is asked.
    @Test
    func `each action asks for the fields it needs`() throws {
        #expect(throws: ToolArgumentError.self) { try invocation(["action": .string("wander")]) }
        #expect(throws: ToolArgumentError.self) { try invocation(["action": .string("open")]) }
        #expect(throws: ToolArgumentError.self) { try invocation(["action": .string("find")]) }
        #expect(throws: ToolArgumentError.self) { try invocation(["action": .string("find"), "match": .string("   ")]) }
        #expect(throws: ToolArgumentError.self) { try invocation(["action": .string("click")]) }
        #expect(throws: ToolArgumentError.self) { try invocation(["action": .string("type"), "text": .string("")]) }
        #expect(throws: ToolArgumentError.self) { try invocation(["action": .string("key"), "key": .string("  ")]) }
        #expect(throws: ToolArgumentError.self) { try invocation(["action": .string("scroll"), "x": .int(5)]) }
        #expect(throws: ToolArgumentError.self) { try invocation(["action": .string("eval"), "script": .string("  ")]) }

        // The actions that need nothing still parse.
        for action in ["read", "wait", "close", "check"] {
            #expect(try invocation(["action": .string(action)]).action.rawValue == action)
        }
        // open takes an address or a document, and trims what it keeps.
        #expect(try invocation(["action": .string("open"), "html": .string("<p>hi</p>")]).html == "<p>hi</p>")
        #expect(try invocation(["action": .string("open"), "url": .string("https://example.com")]).url == "https://example.com")
    }

    /// What a call keeps is what it was given, cuts trimmed; the page's
    /// element number and the scroll point survive as numbers.
    @Test
    func `a call keeps what it was given`() throws {
        let click = try invocation(["action": .string("click"), "element": .int(12)])
        #expect(click.action == .click)
        #expect(click.element == 12)

        let scroll = try invocation([
            "action": .string("scroll"),
            "x": .int(180),
            "y": .int(420),
        ])
        #expect(scroll.x == 180)
        #expect(scroll.y == 420)
        #expect(scroll.distance == WebPageTool.defaultScrollDistance)

        let find = try invocation(["action": .string("find"), "match": .string("  Sign in  ")])
        #expect(find.match == "Sign in")
    }

    /// The wait is bounded: a short one is kept, an impossible one is capped,
    /// and a call that named none gets the default.
    @Test
    func `the wait is bounded at both ends`() throws {
        #expect(try invocation(["action": .string("read")]).timeoutMilliseconds == WebPageTool.defaultTimeoutMilliseconds)
        #expect(try invocation(["action": .string("read"), "timeout_ms": .int(1)]).timeoutMilliseconds == 1)
        #expect(
            try invocation(["action": .string("read"), "timeout_ms": .int(999_999)]).timeoutMilliseconds
                == WebPageTool.maximumTimeoutMilliseconds,
        )
    }

    /// The request is shaped the way the app reads it: the contract's own
    /// field names, and only the ones the action uses.
    @Test
    func `the request names the contract's fields`() throws {
        let click = try invocation([
            "action": .string("click"),
            "element": .int(12),
            "timeout_ms": .int(5000),
        ])
        let request = WebPageTool.Request(id: "abc", session: "s1", chat: "c1", invocation: click)
        let object = try JSONCoding.decode(ApelinCore.JSONValue.self, from: try request.encoded())
        #expect(object["id"]?.stringValue == "abc")
        #expect(object["session"]?.stringValue == "s1")
        #expect(object["chat"]?.stringValue == "c1")
        #expect(object["action"]?.stringValue == "click")
        #expect(object["element"]?.doubleValue == 12)
        #expect(object["timeoutMs"]?.doubleValue == 5000)
        // A field the action does not use is left out, not written as null.
        #expect(object["url"] == nil)
        #expect(object["html"] == nil)
        #expect(object["match"] == nil)
        #expect(object["script"] == nil)
    }

    /// A page use asks about the page the chat shows.
    @Test
    func `a page use asks about the chat's web page`() throws {
        let read = try invocation(["action": .string("read")])
        #expect(read.screenControl == .readTree(targetID: nil))
        #expect(read.approvalPhrase.contains("web page this chat shows"))

        let open = try invocation(["action": .string("open"), "url": .string("https://example.com")])
        #expect(open.approvalPhrase.contains("https://example.com"))
    }

    /// An answer is taken only for the call that asked: a good one decodes,
    /// and a file that is corrupt, has no id or names another call does not.
    @Test
    func `an answer is read only when its id is the one that asked`() throws {
        let good = Data(#"""
        {"id":"a","ok":true,"url":"https://example.com","title":"Example","text":"hello","elements":[{"element":12,"role":"button","tag":"button","text":"Go","value":"v"}],"note":"n","truncated":true}
        """#.utf8)
        let response = try WebPageTool.decode(good, expecting: "a")
        #expect(response.ok)
        #expect(response.url == "https://example.com")
        #expect(response.title == "Example")
        #expect(response.text == "hello")
        #expect(response.elements?.first?.element == 12)
        #expect(response.elements?.first?.role == "button")
        #expect(response.truncated == true)
        #expect(response.note == "n")

        #expect(throws: WebPageTool.MailboxError.self) {
            try WebPageTool.decode(Data("{not json".utf8), expecting: "a")
        }
        #expect(throws: WebPageTool.MailboxError.self) {
            try WebPageTool.decode(Data(#"{"ok":true}"#.utf8), expecting: "a")
        }
        #expect(throws: WebPageTool.MailboxError.self) {
            try WebPageTool.decode(Data(#"{"id":"b","ok":true}"#.utf8), expecting: "a")
        }
    }

    /// The app's answer is collected and both files are cleared, so nothing
    /// is left behind for the next call to trip over.
    @Test
    func `an answer the app leaves is collected, and both files are cleared`() async throws {
        let directory = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let mailbox = WebPageTool.Mailbox(directory: directory)
        let request = WebPageTool.Request(
            id: "req-2",
            session: "s",
            chat: "s",
            invocation: try invocation(["action": .string("read")]),
        )
        try Data(#"{"id":"req-2","ok":true,"text":"hello"}"#.utf8).write(to: mailbox.responseURL("req-2"))
        let response = try await mailbox.send(request, timeoutMilliseconds: 2000)
        #expect(response.text == "hello")
        #expect(!FileManager.default.fileExists(atPath: mailbox.responseURL("req-2").path))
        #expect(!FileManager.default.fileExists(atPath: mailbox.requestURL("req-2").path))
    }

    /// A wait with no app behind it runs out, clears the request it wrote,
    /// and says the page needs Apelin in front.
    @Test
    func `a wait with no app runs out and clears its request`() async throws {
        let directory = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let mailbox = WebPageTool.Mailbox(directory: directory)
        let request = WebPageTool.Request(
            id: "req-3",
            session: "s",
            chat: "s",
            invocation: try invocation(["action": .string("read")]),
        )
        var said: String?
        do {
            _ = try await mailbox.send(request, timeoutMilliseconds: 120)
        } catch let error as WebPageTool.MailboxError {
            said = error.message
        }
        #expect(said?.contains("open Apelin") == true)
        #expect(!FileManager.default.fileExists(atPath: mailbox.requestURL("req-3").path))
    }
}
