// FORK-PERSONALISATION: hộp thư điều khiển khối web (agent đặt yêu cầu, app
// thi hành trên khung web của chat) (owner, 10/12/2026)
import ApelinCore
import Darwin
import Foundation
import os
import UIKit

/// The mailbox between an agent and a chat's web block. The agent writes a
/// request file into `~/Documents/wiki.qaq.apelin/web-panel/` — atomically —
/// and the app, which owns the one `WKWebView`, writes the answer back and
/// takes the request away.
///
/// Nothing on the wire is a command: a request says what to do to a page
/// (`open`, `read`, `click`, …) and the answer says what came of it. Requests
/// are handled strictly in the order they arrive; a second one that lands
/// while one is running waits its turn.
///
/// The wire is `req-<id>.json` in, `res-<id>.json` out. The request carries
/// `id`, `session`, `chat`, `action` and the action's own fields; the answer
/// carries `id`, `ok`, `error`, `url`, `title`, `text`, `elements`, `result`,
/// `note` and `truncated` (`ChatWebBlockCard` does the page work).
@MainActor
final class WebPanelMailbox {
    static let shared = WebPanelMailbox()

    /// The conversation the reader is looking at, set by `ChatController`, so
    /// a request that names neither a chat nor a session can still be placed
    /// on the chat on screen.
    var shownChat: UUID?
    /// The chat's state changed and the block must be drawn again.
    var onStateChange: (() -> Void)?

    private weak var runtime: ChatRuntime?
    private weak var card: ChatWebBlockCard?

    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private var isProcessing = false
    private var hasPending = false

    private let log = Logger(subsystem: "wiki.qaq.apelin", category: "web-panel")

    /// The folder both sides meet in: the app's data folder plus `web-panel/`.
    var folder: URL {
        DataFolder.app.root.appendingPathComponent("web-panel", isDirectory: true)
    }

    private init() {}

    /// Wires the mailbox to the one chat screen's runtime and web block.
    func configure(runtime: ChatRuntime, card: ChatWebBlockCard) {
        self.runtime = runtime
        self.card = card
    }

    /// The reader tapped Close on the block: the page's chat stops showing its
    /// block. The page itself stays loaded, so the agent's next request still
    /// finds it, and opening the chat again draws it where it was.
    func hideFromReader() {
        guard let card, let chat = card.currentChat else { return }
        if var state = runtime?.webPanel(for: chat) {
            state.isShowing = false
            runtime?.setWebPanel(state, for: chat)
        }
        card.hide()
        onStateChange?()
    }

    // MARK: - Watching the folder

    /// Starts reading the folder. Safe to call more than once.
    func start() {
        try? DataFolder.app.makeLevels(to: folder)
        restartWatch()
        handlePending()
    }

    func stop() {
        pending?.cancel()
        pending = nil
        source?.cancel()
        source = nil
    }

    private func restartWatch() {
        source?.cancel()
        source = nil
        let descriptor = Darwin.open(folder.path, O_EVTONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .rename, .delete],
            queue: .main,
        )
        source.setEventHandler { [weak self] in self?.schedule() }
        source.setCancelHandler { Darwin.close(descriptor) }
        self.source = source
        source.resume()
    }

    private func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            restartWatch()
            handlePending()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    // MARK: - Reading the requests

    private func handlePending() {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix("req-") && $0.hasSuffix(".json") }
            .sorted()
        guard !names.isEmpty else { return }
        guard !isProcessing else {
            hasPending = true
            return
        }
        isProcessing = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            for name in names {
                await self.process(name: name)
            }
            self.isProcessing = false
            if self.hasPending {
                self.hasPending = false
                self.handlePending()
            }
        }
    }

    private func process(name: String) async {
        let path = folder.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: path),
              let request = try? JSONDecoder().decode(WebPanelRequest.self, from: data)
        else {
            // Nothing to answer: a file this side cannot read is dropped, so it
            // does not sit in the folder and block the queue behind it.
            try? FileManager.default.removeItem(at: path)
            return
        }
        let answer = await perform(request)
        write(answer, id: request.id)
        try? FileManager.default.removeItem(at: path)
    }

    private func write(_ answer: [String: Any], id: String) {
        guard let data = try? JSONSerialization.data(
            withJSONObject: answer, options: [.prettyPrinted, .sortedKeys],
        ) else { return }
        let name = "res-\(Self.safe(id)).json"
        try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    /// An id kept from reaching out of the folder.
    private static func safe(_ id: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        let cleaned = String(id.prefix(64)).map { allowed.contains($0) ? $0 : "_" }
        return cleaned.isEmpty ? "unknown" : String(cleaned)
    }

    // MARK: - Placing a request on a chat

    private func chatID(for request: WebPanelRequest) -> UUID? {
        guard let runtime else { return nil }
        if let chat = request.chat, let id = UUID(uuidString: chat), runtime.records[id] != nil {
            return id
        }
        if let session = request.session,
           let match = runtime.records.values.first(where: { $0.sessionID == session })
        {
            return match.summary.id
        }
        // A `chat` that is in fact a session id: the field is a convenience,
        // not a promise about which of the two it holds.
        if let chat = request.chat,
           let match = runtime.records.values.first(where: { $0.sessionID == chat })
        {
            return match.summary.id
        }
        if request.chat == nil, request.session == nil {
            return shownChat
        }
        return nil
    }

    // MARK: - Doing the work

    private func perform(_ request: WebPanelRequest) async -> [String: Any] {
        let action = request.action.lowercased()
        guard let card else {
            return failure(request, "Apelin's chat screen is not built yet: open a chat first.")
        }
        if UIApplication.shared.applicationState != .active, action != "close" {
            return failure(request, "Apelin is in the background: open the app first.")
        }
        guard let chat = chatID(for: request) else {
            let named = request.chat ?? request.session
            return failure(request, named == nil
                ? "No chat was named and none is on screen."
                : "No chat matches “\(named!)”: open that chat in Apelin first.")
        }
        let timeout = Self.clamp(request.timeoutMs)
        let max = request.max ?? 60

        switch action {
        case "open":
            return await open(request, chat: chat, card: card, timeout: timeout)
        case "close":
            return close(request, chat: chat, card: card)
        case "read", "find", "click", "type", "key", "scroll", "wait", "eval", "check":
            guard card.currentChat == chat else {
                return failure(request, card.currentChat == nil
                    ? "The web block has no page yet: open one first."
                    : "The web block holds another chat's page: open a page in this chat first.")
            }
            do {
                return try await act(request, action: action, chat: chat, card: card, timeout: timeout, max: max)
            } catch {
                return failure(request, error.localizedDescription)
            }
        default:
            return failure(request, "Unknown action “\(request.action)”.")
        }
    }

    private func open(_ request: WebPanelRequest, chat: UUID, card: ChatWebBlockCard, timeout: Int) async -> [String: Any] {
        // The page under the reader stays unless the address is a different
        // one: a refresh of the block never rebuilds the web view.
        if let url = request.url, !url.isEmpty, request.html == nil,
           card.currentChat == chat, card.pageURLString == url
        {
            return await settled(request, chat: chat, card: card)
        }
        do {
            let page = try await card.load(url: request.url, html: request.html, timeoutMs: timeout)
            card.take(chat: chat)
            runtime?.setWebPanel(
                WebPanelState(chatID: chat, url: page.url, title: page.title, isShowing: true),
                for: chat,
            )
            onStateChange?()
            return success(request, extra: [
                "url": page.url,
                "title": page.title,
                "note": "The page finished loading.",
            ])
        } catch {
            return failure(request, error.localizedDescription)
        }
    }

    /// The block is already showing this page: its address and title stand.
    private func settled(_ request: WebPanelRequest, chat: UUID, card: ChatWebBlockCard) async -> [String: Any] {
        let page = await (try? card.read(max: 1))
        runtime?.setWebPanel(
            WebPanelState(chatID: chat, url: card.pageURLString ?? "", title: card.pageTitle, isShowing: true),
            for: chat,
        )
        onStateChange?()
        return success(request, extra: [
            "url": card.pageURLString ?? page?.url ?? "",
            "title": card.pageTitle,
            "note": "The page was already showing; nothing was reloaded.",
        ])
    }

    private func close(_ request: WebPanelRequest, chat: UUID, card: ChatWebBlockCard) -> [String: Any] {
        if var state = runtime?.webPanel(for: chat) {
            state.isShowing = false
            runtime?.setWebPanel(state, for: chat)
        } else {
            runtime?.setWebPanel(
                WebPanelState(chatID: chat, url: card.currentChat == chat ? (card.pageURLString ?? "") : "",
                              title: card.currentChat == chat ? card.pageTitle : "", isShowing: false),
                for: chat,
            )
        }
        if card.currentChat == chat {
            card.hide()
        }
        onStateChange?()
        return success(request, extra: ["note": "The web block was hidden."])
    }

    private func act(
        _ request: WebPanelRequest,
        action: String,
        chat: UUID,
        card: ChatWebBlockCard,
        timeout: Int,
        max: Int,
    ) async throws -> [String: Any] {
        switch action {
        case "read":
            let page = try await card.read(max: max)
            var extra: [String: Any] = [
                "url": page.url,
                "title": page.title,
                "text": page.text,
                "elements": Self.encode(page.elements),
                "truncated": page.truncated,
            ]
            if page.truncated {
                extra["note"] = "The page's words or elements were cut: read again with match to reach the rest."
            }
            runtime?.setWebPanel(
                WebPanelState(chatID: chat, url: page.url, title: page.title, isShowing: true),
                for: chat,
            )
            onStateChange?()
            return success(request, extra: extra)

        case "find":
            guard let match = request.match, !match.isEmpty else {
                throw WebPanelError.badRequest("find needs match: the text to look for.")
            }
            let found = try await card.find(match: match, max: max)
            var extra: [String: Any] = ["elements": Self.encode(found)]
            if found.isEmpty {
                extra["note"] = "Nothing on the page holds “\(match)”."
            }
            return success(request, extra: extra)

        case "click":
            guard let element = request.element else {
                throw WebPanelError.badRequest("click needs element: the number read gave it.")
            }
            let page = try await card.click(element: element, timeoutMs: timeout)
            let current = try await card.read(max: 1)
            return success(request, extra: [
                "url": current.url.isEmpty ? page.url : current.url,
                "title": current.title.isEmpty ? page.title : current.title,
                "note": "The element was tapped; read the page to see what came of it.",
            ])

        case "type":
            guard let element = request.element else {
                throw WebPanelError.badRequest("type needs element: the number read gave it.")
            }
            try await card.type(element: element, text: request.text ?? "")
            return success(request, extra: ["note": "The text went into element \(element)."])

        case "key":
            guard let key = request.key, !key.isEmpty else {
                throw WebPanelError.badRequest("key needs key, such as return, escape or tab.")
            }
            try await card.press(key: key)
            return success(request, extra: ["note": "The key went to whatever holds the keyboard."])

        case "scroll":
            try await card.scroll(x: request.x, y: request.y, distance: request.distance)
            return success(request, extra: ["note": "The page moved; read again to see what is there now."])

        case "wait":
            guard let expect = request.expect, !expect.isEmpty else {
                throw WebPanelError.badRequest("wait needs expect: the text to wait for.")
            }
            let found = try await card.wait(for: expect, timeoutMs: timeout)
            return success(request, extra: [
                "result": found,
                "note": found
                    ? "The page shows “\(expect)”."
                    : "The page did not show “\(expect)” within \(timeout) ms.",
            ])

        case "eval":
            guard let script = request.script, !script.isEmpty else {
                throw WebPanelError.badRequest("eval needs script.")
            }
            let (value, truncated) = try await card.evaluate(script: script)
            return success(request, extra: [
                "result": value,
                "truncated": truncated,
                "note": truncated ? "The script's answer was cut at the size limit." : "",
            ])

        case "check":
            let result = try await card.check(expect: request.expect)
            return success(request, extra: [
                "url": result.url,
                "title": result.title,
                "text": result.text,
                "result": result.problems.isEmpty,
                "note": result.problems.isEmpty ? "The page came." : result.problems.joined(separator: " "),
            ])

        default:
            throw WebPanelError.badRequest("Unknown action “\(action)”.")
        }
    }

    // MARK: - Answers

    private func failure(_ request: WebPanelRequest, _ message: String) -> [String: Any] {
        log.error("web panel request failed: \(message, privacy: .public)")
        return ["id": request.id, "ok": false, "error": message]
    }

    private func success(_ request: WebPanelRequest, extra: [String: Any] = [:]) -> [String: Any] {
        var answer: [String: Any] = ["id": request.id, "ok": true]
        for (key, value) in extra where !(value is String && (value as? String)?.isEmpty == true) {
            answer[key] = value
        }
        return answer
    }

    private static func encode(_ elements: [WebPanelElement]) -> [[String: Any]] {
        elements.map { element in
            ["element": element.element, "role": element.role, "tag": element.tag,
             "text": element.text, "value": element.value]
        }
    }

    private static func clamp(_ timeoutMs: Int?) -> Int {
        max(1, min(timeoutMs ?? 15_000, 60_000))
    }
}

/// One request file, as the agent writes it. Every field but `id` and `action`
/// is the action's own; a field an action does not use is simply absent.
struct WebPanelRequest: Decodable {
    let id: String
    let action: String
    let session: String?
    let chat: String?
    let url: String?
    let html: String?
    let match: String?
    let element: Int?
    let text: String?
    let key: String?
    let x: Double?
    let y: Double?
    let distance: Double?
    let script: String?
    let expect: String?
    let timeoutMs: Int?
    let max: Int?
}
