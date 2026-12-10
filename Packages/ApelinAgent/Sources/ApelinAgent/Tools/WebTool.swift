// FORK-PERSONALISATION: công cụ điều khiển trang web Apelin hiện trong chat (owner, 10/12/2026)
import ApelinCore
import Foundation
import KWWKAI

/// `apelin_page`: driving the web page Apelin itself shows inside the chat,
/// by its DOM rather than by the screen's accessibility tree.
///
/// `apelin_browser` drives whatever browser is in front through the UI tree;
/// this tool drives the panel the app draws in the conversation, and it is
/// that panel's own page that answers. The worker and the app are two
/// processes, so they talk through a mailbox on disk rather than through a
/// return value:
///
/// - the worker writes `req-<id>.json` under the data folder's `web-panel/`
///   **atomically** (a temporary file renamed into place, so the app never
///   reads a half-written request);
/// - the app reads it, does the one thing it names, writes `res-<id>.json`
///   and removes the request file;
/// - the worker polls for the answer every `pollIntervalMilliseconds` until
///   `timeoutMs`, checks that the answer's `id` is the one it asked under,
///   and clears both files. An answer that is missing, corrupt or about
///   another id is not taken; the wait runs out instead.
///
/// The page only runs while Apelin is in front: a backgrounded app stops
/// driving its page, so the wait runs out and the tool says so, telling the
/// model to have the user open Apelin first. The app writes no install
/// prefix and neither does this: the folder comes from `ApelinDataRoot`.
public enum WebPageTool {
    /// What one call does. One call is one thing, as the browser tool's.
    public enum Action: String, CaseIterable, Sendable {
        /// Show an address (or an HTML document) in the panel's page.
        case open
        /// Answer the page: its words and its elements, each with a number.
        case read
        /// Answer the elements whose text contains `match`.
        case find
        /// Click one element, by the number a read answered.
        case click
        /// Type into the field in focus.
        case type
        /// Press one key.
        case key
        /// Scroll the page.
        case scroll
        /// Wait for the page.
        case wait
        /// Run JavaScript in the page.
        case eval
        /// Say whether the page holds `expect`, or what is wrong with it.
        case check
        /// Take the panel's page down.
        case close
    }

    // MARK: - Limits

    public static let defaultTimeoutMilliseconds = 15_000
    public static let maximumTimeoutMilliseconds = 60_000
    /// How often the worker looks for the app's answer while it waits.
    public static let pollIntervalMilliseconds = 150
    public static let defaultScrollDistance = 500.0

    /// The mailbox folder's name under the app's data folder:
    /// `<home>/Documents/wiki.qaq.apelin/web-panel/`.
    public static let folderName = "web-panel"

    // MARK: - One call, parsed

    /// One call, parsed: the gate and the run both build their request from
    /// it, so the card names exactly what happens.
    public struct Invocation: Sendable, Hashable {
        public var action: Action
        public var url: String?
        public var html: String?
        public var match: String?
        public var element: Int?
        public var text: String?
        public var key: String?
        public var x: Double?
        public var y: Double?
        public var distance: Double?
        public var script: String?
        public var expect: String?
        public var timeoutMilliseconds: Int
        public var max: Int?

        public init(action: Action) {
            self.action = action
            timeoutMilliseconds = WebPageTool.defaultTimeoutMilliseconds
        }

        /// What a use of the page does, for the approval card, in English as
        /// every card is; the reason the model sent is shown beside it.
        public var approvalPhrase: String {
            switch action {
            case .open:
                return "Opens \(url ?? "an HTML document") in the web page this chat shows"
            case .read:
                return "Reads the web page this chat shows"
            case .find:
                return "Looks for “\(match ?? "")” in the web page this chat shows"
            case .click:
                return "Clicks element \(element.map(String.init) ?? "") in the web page this chat shows"
            case .type:
                return "Types into the web page this chat shows"
            case .key:
                return "Presses \(key ?? "a key") in the web page this chat shows"
            case .scroll:
                return "Scrolls the web page this chat shows"
            case .wait:
                return "Waits on the web page this chat shows"
            case .eval:
                return "Runs script in the web page this chat shows"
            case .check:
                return "Checks the web page this chat shows"
            case .close:
                return "Takes down the web page this chat shows"
            }
        }

        /// The screen use this call asks the host about. The page is the
        /// app's own, so the host spends nothing on it: this is what the
        /// card is built from, and the reason beside it names the page.
        public var screenControl: ScreenControlApproval {
            .readTree(targetID: nil)
        }
    }

    /// Reads the arguments of one call, refusing a call that has not said
    /// enough to do anything: what the model wrote, never a guess.
    public static func invocation(from arguments: KWWKAI.JSONValue) throws -> Invocation {
        let name = try arguments.requireString("action").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let action = Action(rawValue: name) else {
            throw ToolArgumentError("action must be one of \(Action.allCases.map(\.rawValue).joined(separator: ", "))")
        }
        var invocation = Invocation(action: action)
        switch action {
        case .open:
            let url = arguments.argNonEmptyString("url")
            let html = arguments.argNonEmptyString("html")
            guard url != nil || html != nil else {
                throw ToolArgumentError("open needs url or html: the address to show, or the document to show.")
            }
            invocation.url = url
            invocation.html = html
        case .read:
            invocation.match = arguments.argNonEmptyString("match")
            invocation.max = arguments.argInt("max").map { max(1, $0) }
        case .find:
            let match = (arguments.argNonEmptyString("match") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !match.isEmpty else {
                throw ToolArgumentError("find needs match: the text to look for on the page.")
            }
            invocation.match = match
        case .click:
            guard let element = arguments.argInt("element") else {
                throw ToolArgumentError("click needs element: the number a read answered for the element to click.")
            }
            invocation.element = element
        case .type:
            let text = try arguments.requireString("text")
            guard !text.isEmpty else { throw ToolArgumentError("type needs text: what to type.") }
            invocation.text = text
        case .key:
            let key = (arguments.argNonEmptyString("key") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { throw ToolArgumentError("key needs key: the key to press.") }
            invocation.key = key
        case .scroll:
            guard let x = arguments.argDouble("x"), let y = arguments.argDouble("y") else {
                throw ToolArgumentError("scroll needs x and y: a point on the page to scroll from.")
            }
            invocation.x = x
            invocation.y = y
            invocation.distance = arguments.argDouble("distance") ?? defaultScrollDistance
        case .wait:
            break
        case .eval:
            let script = (arguments.argNonEmptyString("script") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !script.isEmpty else { throw ToolArgumentError("eval needs script: the JavaScript to run.") }
            invocation.script = script
        case .check:
            invocation.expect = arguments.argNonEmptyString("expect")
        case .close:
            break
        }
        let asked = arguments.argInt("timeout_ms") ?? defaultTimeoutMilliseconds
        invocation.timeoutMilliseconds = min(maximumTimeoutMilliseconds, max(1, asked))
        return invocation
    }

    // MARK: - The mailbox's two files

    /// The request the worker leaves for the app.
    public struct Request: Codable, Sendable {
        public var id: String
        /// The agent session (a conversation's id).
        public var session: String
        /// The chat, when the caller knows one apart from the session.
        public var chat: String?
        public var action: String
        public var url: String?
        public var html: String?
        public var match: String?
        public var element: Int?
        public var text: String?
        public var key: String?
        public var x: Double?
        public var y: Double?
        public var distance: Double?
        public var script: String?
        public var expect: String?
        public var timeoutMs: Int?
        public var max: Int?

        public init(
            id: String,
            session: String,
            chat: String?,
            action: String,
            url: String? = nil,
            html: String? = nil,
            match: String? = nil,
            element: Int? = nil,
            text: String? = nil,
            key: String? = nil,
            x: Double? = nil,
            y: Double? = nil,
            distance: Double? = nil,
            script: String? = nil,
            expect: String? = nil,
            timeoutMs: Int? = nil,
            max: Int? = nil
        ) {
            self.id = id
            self.session = session
            self.chat = chat
            self.action = action
            self.url = url
            self.html = html
            self.match = match
            self.element = element
            self.text = text
            self.key = key
            self.x = x
            self.y = y
            self.distance = distance
            self.script = script
            self.expect = expect
            self.timeoutMs = timeoutMs
            self.max = max
        }

        /// The same, from a parsed call: the one place the wire is shaped.
        public init(id: String, session: String, chat: String?, invocation: Invocation) {
            self.init(
                id: id,
                session: session,
                chat: chat,
                action: invocation.action.rawValue,
                url: invocation.url,
                html: invocation.html,
                match: invocation.match,
                element: invocation.element,
                text: invocation.text,
                key: invocation.key,
                x: invocation.x,
                y: invocation.y,
                distance: invocation.distance,
                script: invocation.script,
                expect: invocation.expect,
                timeoutMs: invocation.timeoutMilliseconds,
                max: invocation.max,
            )
        }

        /// The request as it is written: one line of JSON, keys sorted.
        public func encoded() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return try encoder.encode(self)
        }
    }

    /// One control or one piece of the page a read answered, with the number
    /// a later click names.
    public struct Element: Codable, Sendable, Hashable {
        public var element: Int
        public var role: String?
        public var tag: String?
        public var text: String?
        public var value: String?
    }

    /// The app's answer.
    public struct Response: Codable, Sendable {
        public var id: String
        public var ok: Bool
        public var error: String?
        public var url: String?
        public var title: String?
        public var text: String?
        public var elements: [Element]?
        /// Anything else a call answered, such as what `eval` returned.
        public var result: ApelinCore.JSONValue?
        /// What the answer could not do, in plain words: iframes of another
        /// origin that could not be reached, a page that was too long.
        public var note: String?
        public var truncated: Bool?
    }

    // MARK: - Reading an answer

    public struct MailboxError: Error, LocalizedError {
        public var message: String
        public init(_ message: String) { self.message = message }
        public var errorDescription: String? { message }
    }

    /// The answer, when its `id` is the one asked under; anything else (a
    /// wrong id, a missing one, a file that will not decode) throws, so the
    /// wait goes on rather than acting on an answer that is not this call's.
    public static func decode(_ data: Data, expecting id: String) throws -> Response {
        let response: Response
        do {
            response = try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw MailboxError("the answer is not readable yet")
        }
        guard response.id == id else {
            throw MailboxError("the answer is about another call")
        }
        return response
    }

    /// What the model reads back: the answer as JSON, keys sorted.
    public static func report(_ response: Response) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = (try? encoder.encode(response)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - The mailbox

    /// Where the worker and the app trade files. The worker writes the
    /// request atomically and polls for the answer.
    public struct Mailbox: Sendable {
        public let directory: URL

        public init(directory: URL) {
            self.directory = directory
        }

        /// The device's own: `<home>/Documents/wiki.qaq.apelin/web-panel/`.
        public static var current: Mailbox {
            Mailbox(directory: ApelinDataRoot.current.url.appendingPathComponent(folderName, isDirectory: true))
        }

        public func requestURL(_ id: String) -> URL {
            directory.appendingPathComponent("req-\(id).json")
        }

        public func responseURL(_ id: String) -> URL {
            directory.appendingPathComponent("res-\(id).json")
        }

        /// Writes the request, atomically, then waits for the app's answer
        /// up to `timeoutMilliseconds`, polling every
        /// `pollIntervalMilliseconds`. A missing, corrupt or foreign answer
        /// is not taken. On a timeout both files are cleared and it throws,
        /// saying to bring Apelin to the front; on an answer both are
        /// cleared and it returns.
        public func send(_ request: Request, timeoutMilliseconds: Int) async throws -> Response {
            let timeout = min(maximumTimeoutMilliseconds, max(1, timeoutMilliseconds))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let askedURL = requestURL(request.id)
            let answerURL = responseURL(request.id)
            // A temporary file renamed into place: the app never reads a
            // half-written request.
            try request.encoded().write(to: askedURL, options: .atomic)
            let deadline = Date().addingTimeInterval(Double(timeout) / 1000)
            while true {
                try Task.checkCancellation()
                if let data = try? Data(contentsOf: answerURL),
                   let response = try? WebPageTool.decode(data, expecting: request.id)
                {
                    try? FileManager.default.removeItem(at: answerURL)
                    try? FileManager.default.removeItem(at: askedURL)
                    return response
                }
                if Date() >= deadline {
                    try? FileManager.default.removeItem(at: answerURL)
                    try? FileManager.default.removeItem(at: askedURL)
                    throw timeoutError(milliseconds: timeout)
                }
                let remaining = max(0, deadline.timeIntervalSinceNow)
                let interval = min(Double(pollIntervalMilliseconds) / 1000, remaining)
                if interval > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                }
            }
        }

        /// What a wait that ran out says: the app did not answer, and the
        /// page only runs while Apelin is in front.
        private func timeoutError(milliseconds: Int) -> MailboxError {
            MailboxError(
                "Apelin did not answer within \(milliseconds) ms. The web page a chat shows only runs while "
                    + "Apelin is in front, so ask the user to open Apelin and bring this conversation to the "
                    + "front, then call apelin_page again. If Apelin is already open, the page may be waiting "
                    + "on something: try again, or raise timeout_ms up to \(maximumTimeoutMilliseconds)."
            )
        }
    }
}
