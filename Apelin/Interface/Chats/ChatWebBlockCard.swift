// FORK-PERSONALISATION: khối web trong màn chat — khung WKWebView sống, hộp
// thư điều khiển trang (owner, 10/12/2026)
import SnapKit
import UIKit
import WebKit

/// One element of the page the block holds, as the mailbox hands it to the
/// agent: the stable number the element carries in its own attribute, what it
/// is and what it says (`WebPanelMailbox`).
struct WebPanelElement {
    let element: Int
    let role: String
    let tag: String
    let text: String
    let value: String
}

/// A page as it stands: where it is, what it is called, its words and its
/// elements.
struct WebPanelPage {
    let url: String
    let title: String
    let text: String
    let truncated: Bool
    let elements: [WebPanelElement]
}

/// What one chat's web block is: the page it holds and whether the block is
/// showing. Kept per chat in `ChatRuntime`, as `plans`/`todos` are, so a chat
/// drawn again shows the block where it was without the session carrying it.
struct WebPanelState {
    var chatID: UUID
    var url: String
    var title: String
    var isShowing: Bool
}

enum WebPanelError: Error, LocalizedError {
    case timeout
    case badRequest(String)
    case noPage
    case notFound(String)
    case javascript(String)

    var errorDescription: String? {
        switch self {
        case .timeout: "The page did not finish loading in time."
        case let .badRequest(reason): reason
        case .noPage: "The web block has no page yet: open one first."
        case let .notFound(what): what
        case let .javascript(reason): reason
        }
    }
}

/// The web block: a real `WKWebView` a chat draws above the composer, with a
/// compact header — the page's title and its domain — a thin progress bar and
/// two buttons, Stop and Close.
///
/// One `WKWebView` is made once and kept: a refresh of the block never builds
/// a new one, and a page is loaded only when its address changes, so the page
/// under the reader stays where it is (`ChatController`). The block draws and
/// it acts; what to do comes from `WebPanelMailbox`, which reads the agent's
/// request files and calls these methods.
@MainActor
final class ChatWebBlockCard: UIView {
    /// The room it now needs changed: the block showing or hiding is its own
    /// doing, and the height it is given is its host's, which moves the
    /// conversation list with it.
    var onHeightChange: (() -> Void)?
    /// The reader tapped Close: the block hides and its chat's state says so.
    var onClose: (() -> Void)?

    /// The chat whose page the web view currently holds, nil until one is
    /// loaded. The block shows only while the chat on screen is this one, so a
    /// page is never drawn under another conversation.
    private(set) var currentChat: UUID?
    /// Records that the held page belongs to `chat`: the mailbox calls this
    /// after a load finishes, so `currentChat` stays the block's own to write.
    func take(chat: UUID) {
        currentChat = chat
    }

    /// Where the held page is, and a load is not in flight.
    private(set) var pageURLString: String?
    private(set) var pageTitle: String = ""
    private(set) var isShown = false
    private(set) var isLoading = false

    static let headerHeight: CGFloat = 42
    static let bodyHeight: CGFloat = 200
    static let progressHeight: CGFloat = 2
    static let topInset: CGFloat = 5
    static let bottomInset: CGFloat = 8
    static let cornerRadius: CGFloat = 16
    static let surfaceInset: CGFloat = 10
    static let webCornerRadius: CGFloat = 10

    private let surface = UIView()
    private let header = UIView()
    private let titleLabel = UILabel()
    private let domainLabel = UILabel()
    private let stopButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    private let progress = UIProgressView(progressViewStyle: .default)
    private let webView: WKWebView
    private var progressObservation: NSKeyValueObservation?

    /// The load waited on right now, and the task that gives up on it.
    private var pendingLoad: CheckedContinuation<WebPanelPage, Error>?
    private var loadTimeout: Task<Void, Never>?
    /// The content process ended once already: a second time is a page this
    /// block cannot draw, not a hiccup.
    private var processEndedOnce = false

    init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init(frame: .zero)
        build()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init()")
    }

    // MARK: - Drawing

    private func build() {
        backgroundColor = .clear
        clipsToBounds = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.10
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 3)

        surface.layer.cornerRadius = Self.cornerRadius
        surface.layer.cornerCurve = .continuous
        surface.clipsToBounds = true
        addSubview(surface)
        surface.snp.makeConstraints { make in
            make.edges.equalTo(self).inset(UIEdgeInsets(
                top: 1,
                left: Self.surfaceInset,
                bottom: 1,
                right: Self.surfaceInset
            ))
        }

        let background: UIVisualEffectView
        if #available(iOS 26, *) {
            let glass = UIGlassEffect()
            glass.isInteractive = true
            background = UIVisualEffectView(effect: glass)
        } else {
            background = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
        }
        background.layer.cornerRadius = Self.cornerRadius
        background.layer.cornerCurve = .continuous
        background.clipsToBounds = true
        surface.addSubview(background)
        background.snp.makeConstraints { $0.edges.equalToSuperview() }

        let separator = UIView()
        separator.backgroundColor = .separator.withAlphaComponent(0.35)
        surface.addSubview(separator)
        separator.snp.makeConstraints { make in
            make.leading.top.trailing.equalToSuperview()
            make.height.equalTo(1 / max(traitCollection.displayScale, 1))
        }

        titleLabel.font = .preferredFont(forTextStyle: .subheadline).with(weight: .semibold)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        domainLabel.font = .preferredFont(forTextStyle: .caption1)
        domainLabel.adjustsFontForContentSizeCategory = true
        domainLabel.textColor = .secondaryLabel
        domainLabel.numberOfLines = 1
        domainLabel.lineBreakMode = .byTruncatingMiddle

        let labels = UIStackView(arrangedSubviews: [titleLabel, domainLabel])
        labels.axis = .vertical
        labels.spacing = 0
        labels.isUserInteractionEnabled = false

        configureButton(stopButton, symbol: "xmark", label: String(localized: "Stop"))
        stopButton.addAction(UIAction { [weak self] _ in self?.stopLoading() }, for: .touchUpInside)
        configureButton(closeButton, symbol: "chevron.down", label: String(localized: "Close"))
        closeButton.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)

        header.addSubview(labels)
        header.addSubview(stopButton)
        header.addSubview(closeButton)
        surface.addSubview(header)
        header.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(Self.topInset)
            make.leading.trailing.equalToSuperview().inset(8)
            make.height.equalTo(Self.headerHeight)
        }
        labels.snp.makeConstraints { make in
            make.leading.centerY.equalToSuperview()
            make.trailing.lessThanOrEqualTo(closeButton.snp.leading).offset(-8)
        }
        closeButton.snp.makeConstraints { make in
            make.trailing.centerY.equalToSuperview()
            make.width.height.equalTo(30)
        }
        stopButton.snp.makeConstraints { make in
            make.trailing.equalTo(closeButton.snp.leading).offset(-6)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(30)
        }

        progress.trackTintColor = .separator.withAlphaComponent(0.25)
        progress.progressTintColor = AppAccent.color(glass: .systemBlue)
        progress.progress = 0
        progress.isHidden = true
        surface.addSubview(progress)
        progress.snp.makeConstraints { make in
            make.top.equalTo(header.snp.bottom)
            make.leading.trailing.equalToSuperview().inset(8)
            make.height.equalTo(Self.progressHeight)
        }

        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.layer.cornerRadius = Self.webCornerRadius
        webView.layer.cornerCurve = .continuous
        webView.clipsToBounds = true
        surface.addSubview(webView)
        webView.snp.makeConstraints { make in
            make.top.equalTo(progress.snp.bottom)
            make.leading.trailing.equalToSuperview().inset(8)
            make.bottom.equalToSuperview().inset(Self.bottomInset)
        }
        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
            let value = webView.estimatedProgress
            Task { @MainActor in
                guard let self else { return }
                self.progress.progress = Float(value)
                self.progress.isHidden = !self.isLoading || value >= 1
            }
        }
        updateHeader()
    }

    private func configureButton(_ button: UIButton, symbol: String, label: String) {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: symbol)
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        config.contentInsets = .init(top: 0, leading: 0, bottom: 0, trailing: 0)
        button.configuration = config
        button.tintColor = .secondaryLabel
        button.accessibilityLabel = label
        button.layer.cornerRadius = 15
        button.layer.cornerCurve = .continuous
    }

    /// The room it asks for: nothing while its chat is not the one on screen,
    /// otherwise the header, the page and the progress bar.
    var preferredHeight: CGFloat {
        guard isShown else { return 0 }
        return Self.headerHeight + Self.bodyHeight + Self.progressHeight
            + Self.topInset + Self.bottomInset + 2
    }

    /// Draws the block for the chat whose page it holds: shown only when
    /// `state` is that chat's and it is showing, so a page is never drawn
    /// under another conversation. Nothing here touches the web view, which
    /// stays as it is whatever the reader moves to.
    func show(_ state: WebPanelState?) {
        let shouldShow = state != nil && state?.chatID == currentChat
        guard shouldShow != isShown else { return }
        isShown = shouldShow
        surface.isHidden = !shouldShow
        onHeightChange?()
    }

    /// Hides the block for `chat`, keeping its page alive.
    func hide() {
        guard isShown else { return }
        isShown = false
        surface.isHidden = true
        onHeightChange?()
    }

    // MARK: - Header

    private func updateHeader() {
        let title = pageTitle.isEmpty ? String(localized: "Web page") : pageTitle
        titleLabel.text = title
        let host = pageURLString.flatMap { URL(string: $0)?.host }
        domainLabel.text = host ?? pageURLString ?? ""
        domainLabel.isHidden = domainLabel.text?.isEmpty ?? true
        stopButton.isEnabled = isLoading
    }

    // MARK: - Loading

    /// Loads `url` (or `html`) into the held web view and waits for it to
    /// finish, answering where it landed and what it is called. The web view
    /// is never rebuilt: the page under the reader stays unless the address
    /// is a different one.
    @discardableResult
    func load(url: String?, html: String?, timeoutMs: Int) async throws -> WebPanelPage {
        finishLoad(.failure(WebPanelError.badRequest("A newer request replaced this one.")))
        let request: URLRequest
        if let url, !url.isEmpty {
            guard let parsed = URL(string: url) else {
                throw WebPanelError.badRequest("The address “\(url)” is not a URL.")
            }
            request = URLRequest(url: parsed)
        } else if let html, !html.isEmpty {
            // A page of the agent's own: its base is about:blank, so relative
            // links go nowhere, which is honest for a page written on the spot.
            webView.loadHTMLString(html, baseURL: nil)
            return try await awaitLoad(timeoutMs: timeoutMs)
        } else {
            throw WebPanelError.badRequest("Nothing to open: neither a url nor html was given.")
        }
        webView.load(request)
        return try await awaitLoad(timeoutMs: timeoutMs)
    }

    /// A load already under way, waited on with its own timeout.
    private func awaitLoad(timeoutMs: Int) async throws -> WebPanelPage {
        let timeout = max(1, min(timeoutMs, 60_000))
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<WebPanelPage, Error>) in
            pendingLoad = continuation
            loadTimeout = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(timeout))
                guard !Task.isCancelled else { return }
                self?.finishLoad(.failure(WebPanelError.timeout))
            }
        }
    }

    private func finishLoad(_ result: Result<WebPanelPage, Error>) {
        loadTimeout?.cancel()
        loadTimeout = nil
        guard let continuation = pendingLoad else { return }
        pendingLoad = nil
        continuation.resume(with: result)
    }

    private func page() -> WebPanelPage {
        WebPanelPage(
            url: webView.url?.absoluteString ?? pageURLString ?? "",
            title: webView.title ?? pageTitle,
            text: "",
            truncated: false,
            elements: [],
        )
    }

    func stopLoading() {
        webView.stopLoading()
        isLoading = false
        progress.isHidden = true
        updateHeader()
    }

    // MARK: - Acting on the page

    /// Marks and reads the page: its words and up to `max` elements, each with
    /// the number the page's own attribute carries, so a later call finds the
    /// same element again.
    func read(max: Int) async throws -> WebPanelPage {
        try requirePage()
        let value = try await runJS(Self.snapshotJS, arguments: [:])
        guard let object = value as? [String: Any] else {
            throw WebPanelError.javascript("The page answered something this block cannot read.")
        }
        let everything = Self.elements(in: object)
        let cap = Swift.max(1, max)
        let shown = Array(everything.prefix(cap))
        return WebPanelPage(
            url: object["url"] as? String ?? "",
            title: object["title"] as? String ?? "",
            text: object["text"] as? String ?? "",
            truncated: (everything.count > cap) || (object["truncated"] as? Bool ?? false),
            elements: shown,
        )
    }

    /// The page's elements whose words, value or role contain `match`.
    func find(match: String, max: Int) async throws -> [WebPanelElement] {
        try requirePage()
        let value = try await runJS(Self.snapshotJS, arguments: [:])
        guard let object = value as? [String: Any] else { return [] }
        let needle = match.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        let found = Self.elements(in: object).filter { element in
            let haystack = "\(element.text) \(element.value) \(element.role)".folding(
                options: [.diacriticInsensitive, .caseInsensitive], locale: nil,
            )
            return haystack.contains(needle)
        }
        return Array(found.prefix(Swift.max(1, max)))
    }

    /// Taps the element numbered `element`, then answers where the page is.
    @discardableResult
    func click(element: Int, timeoutMs: Int) async throws -> WebPanelPage {
        try requirePage()
        let value = try await runJS(Self.clickJS, arguments: ["n": element])
        try checkElementResult(value)
        _ = timeoutMs
        return page()
    }

    /// Types `text` into the element numbered `element`.
    func type(element: Int, text: String) async throws {
        try requirePage()
        let value = try await runJS(Self.typeJS, arguments: ["n": element, "text": text])
        try checkElementResult(value)
    }

    /// Sends one key to the element holding the keyboard.
    func press(key: String) async throws {
        try requirePage()
        let mapped = Self.keyMapping(key)
        _ = try await runJS(Self.keyJS, arguments: [
            "keyName": mapped.name,
            "keyCode": mapped.code,
        ])
    }

    /// Moves the page: `distance` points down, or `x`/`y` points across.
    func scroll(x: Double?, y: Double?, distance: Double?) async throws {
        try requirePage()
        let dx = x ?? 0
        let dy = distance ?? y ?? 0
        _ = try await runJS(Self.scrollJS, arguments: ["dx": dx, "dy": dy])
    }

    /// Waits until the page shows `expect`, or until `timeoutMs` runs out.
    func wait(for expect: String, timeoutMs: Int) async throws -> Bool {
        try requirePage()
        let timeout = max(1, min(timeoutMs, 60_000))
        let value = try await runJS(Self.waitJS, arguments: ["expect": expect, "timeoutMs": timeout])
        return (value as? [String: Any])?["found"] as? Bool ?? false
    }

    /// Runs `script` in the page and answers what it returned, bounded in size.
    /// An expression is tried first (`document.title`), a statement body after
    /// it (`return document.title`), so either spelling works.
    func evaluate(script: String) async throws -> (value: Any, truncated: Bool) {
        try requirePage()
        let expression = "const __v = await (async function(){ return (\n\(script)\n); })();\n\(Self.evalTailJS)"
        let statements = "const __v = await (async function(){\n\(script)\n})();\n\(Self.evalTailJS)"
        let value: Any
        do {
            value = try await runJS(expression, arguments: [:])
        } catch {
            value = try await runJS(statements, arguments: [:])
        }
        guard let object = value as? [String: Any], let text = object["value"] as? String else {
            throw WebPanelError.javascript("The script answered something this block cannot read.")
        }
        return (Self.decode(text) as Any, object["truncated"] as? Bool ?? false)
    }

    /// Whether the page came: what is wrong with it and whether it shows
    /// `expect`.
    func check(expect: String?) async throws -> (problems: [String], url: String, title: String, text: String) {
        try requirePage()
        let value = try await runJS(Self.checkJS, arguments: [:])
        guard let object = value as? [String: Any] else {
            throw WebPanelError.javascript("The page answered something this block cannot read.")
        }
        let url = object["url"] as? String ?? ""
        let title = object["title"] as? String ?? ""
        let text = object["text"] as? String ?? ""
        var problems: [String] = []
        if object["blank"] as? Bool == true {
            problems.append("Nothing was inside the page: it may still be loading, or it is empty.")
        }
        let errors = object["errors"] as? [String] ?? []
        if !errors.isEmpty {
            problems.append("The page's own error text is there: “\(errors.joined(separator: ", "))”.")
        }
        if let expect, !expect.isEmpty {
            let haystack = Self.fold(text + " " + title + " " + url)
            if !haystack.contains(Self.fold(expect)) {
                problems.append("The page does not show “\(expect)”.")
            }
        }
        return (problems, url, title, text)
    }

    private func requirePage() throws {
        guard webView.url != nil else { throw WebPanelError.noPage }
    }

    private func checkElementResult(_ value: Any) throws {
        guard let object = value as? [String: Any] else { return }
        if object["ok"] as? Bool == false {
            throw WebPanelError.notFound(object["error"] as? String ?? "The element was not found.")
        }
    }

    // MARK: - Talking to the page

    /// Runs `body` in the page. The body is a function body: it may `await` and
    /// it must `return`. It always answers something the block can read, or
    /// throws — a page error is a failed call, never a crash.
    private func runJS(_ body: String, arguments: [String: Any]) async throws -> Any {
        guard let value = try await webView.callAsyncJavaScript(
            Self.domHelpers + body,
            arguments: arguments,
            in: nil,
            contentWorld: .page,
        ) else {
            throw WebPanelError.javascript("The page gave no answer.")
        }
        return value
    }

    private static func keyMapping(_ key: String) -> (name: String, code: Int) {
        switch key.lowercased() {
        case "return", "enter": ("Enter", 13)
        case "escape", "esc": ("Escape", 27)
        case "tab": ("Tab", 9)
        case "backspace", "delete": ("Backspace", 8)
        case "up": ("ArrowUp", 38)
        case "down": ("ArrowDown", 40)
        case "left": ("ArrowLeft", 37)
        case "right": ("ArrowRight", 39)
        case "space": (" ", 32)
        default: (key, 0)
        }
    }

    private static func fold(_ string: String) -> String {
        string
            .lowercased()
            .folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "đ", with: "d")
    }

    private static func elements(in object: [String: Any]) -> [WebPanelElement] {
        let raw = object["elements"] as? [[String: Any]] ?? []
        return raw.compactMap { item in
            guard let number = item["element"] as? Int else { return nil }
            return WebPanelElement(
                element: number,
                role: item["role"] as? String ?? "",
                tag: item["tag"] as? String ?? "",
                text: String((item["text"] as? String ?? "").prefix(200)),
                value: String((item["value"] as? String ?? "").prefix(200)),
            )
        }
    }

    /// The string a script answered, read back as JSON where it is JSON.
    private static func decode(_ text: String) -> Any {
        guard let data = text.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data)
        else { return text }
        return parsed
    }
}

extension ChatWebBlockCard: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation _: WKNavigation!) {
        isLoading = true
        progress.progress = 0
        progress.isHidden = false
        updateHeader()
    }

    func webView(_ webView: WKWebView, didFinish _: WKNavigation!) {
        isLoading = false
        progress.progress = 1
        progress.isHidden = true
        pageURLString = webView.url?.absoluteString
        pageTitle = webView.title ?? ""
        updateHeader()
        finishLoad(.success(page()))
    }

    func webView(_ webView: WKWebView, didFail _: WKNavigation!, withError error: Error) {
        failed(with: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError error: Error) {
        failed(with: error)
    }

    private func failed(with error: Error) {
        let failure = error as NSError
        // A page a tap or a redirect replaced is not a failure.
        guard failure.code != NSURLErrorCancelled else { return }
        isLoading = false
        progress.isHidden = true
        updateHeader()
        finishLoad(.failure(error))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if pendingLoad != nil {
            finishLoad(.failure(WebPanelError.badRequest("The page's own process ended before it loaded.")))
            return
        }
        guard !processEndedOnce else { return }
        processEndedOnce = true
        if let url = webView.url {
            webView.load(URLRequest(url: url))
        }
    }
}

// MARK: - The scripts the page runs

extension ChatWebBlockCard {
    /// The functions every call is given: they mark elements with the number
    /// they keep, and read the page back. `window.__apelinNext` holds the
    /// counter, so a number given to an element is never given to another.
    fileprivate static let domHelpers: String = #"""
    function __apelinTag(el){ return el.tagName ? el.tagName.toLowerCase() : ''; }
    function __apelinVisible(el){
      const r = el.getBoundingClientRect();
      if (r.width < 2 || r.height < 2) return false;
      const s = getComputedStyle(el);
      return s.visibility !== 'hidden' && s.display !== 'none' && s.opacity !== '0';
    }
    function __apelinRole(el){ return (el.getAttribute('role') || '').toLowerCase(); }
    function __apelinInteractive(el){
      const tag = __apelinTag(el);
      const role = __apelinRole(el);
      if (['a','button','input','select','textarea','summary','option','label','details'].indexOf(tag) >= 0) return true;
      if (['button','link','checkbox','radio','tab','menuitem','textbox','combobox','switch','searchbox','option','slider'].indexOf(role) >= 0) return true;
      if (el.isContentEditable) return true;
      if (el.hasAttribute('onclick')) return true;
      return false;
    }
    function __apelinValue(el){
      if (el.value !== undefined && el.value !== null) return String(el.value);
      return '';
    }
    function __apelinText(el){
      return (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim();
    }
    function __apelinScan(limit){
      if (!window.__apelinNext) window.__apelinNext = 0;
      const all = document.querySelectorAll('*');
      const skip = { script:1, style:1, meta:1, link:1, head:1, html:1, body:1, noscript:1, template:1 };
      for (let i = 0; i < all.length; i++){
        if (i > 6000) break;
        const el = all[i];
        if (el.hasAttribute('data-apelin-element')) continue;
        const tag = __apelinTag(el);
        if (skip[tag]) continue;
        if (!__apelinVisible(el)) continue;
        if (!__apelinInteractive(el) && __apelinText(el).length === 0) continue;
        if (window.__apelinNext >= limit) break;
        el.setAttribute('data-apelin-element', String(window.__apelinNext++));
      }
    }
    function __apelinCollect(){
      const out = [];
      const nodes = document.querySelectorAll('[data-apelin-element]');
      for (let i = 0; i < nodes.length; i++){
        const el = nodes[i];
        if (!__apelinVisible(el)) continue;
        const n = parseInt(el.getAttribute('data-apelin-element'), 10);
        if (isNaN(n)) continue;
        out.push({ element:n, role:__apelinRole(el), tag:__apelinTag(el), text:__apelinText(el), value:__apelinValue(el) });
      }
      out.sort(function(a, b){ return a.element - b.element; });
      return out;
    }
    """#

    fileprivate static let snapshotJS = #"""
    __apelinScan(600);
    const __els = __apelinCollect();
    let __text = '';
    try { __text = (document.body ? document.body.innerText : '').replace(/\s+/g, ' ').trim(); } catch (e) { __text = ''; }
    const __budget = 4000;
    const __cut = __text.length > __budget;
    if (__cut) __text = __text.slice(0, __budget);
    return { url: location.href, title: document.title || '', text: __text, truncated: __cut, elements: __els };
    """#

    fileprivate static let clickJS = #"""
    const __el = document.querySelector('[data-apelin-element="' + n + '"]');
    if (!__el) return { ok:false, error:'element not found' };
    try { __el.scrollIntoView({ block:'center' }); } catch (e) {}
    try { __el.focus(); } catch (e) {}
    __el.click();
    await new Promise(function(r){ setTimeout(r, 600); });
    return { ok:true, url: location.href, title: document.title || '' };
    """#

    fileprivate static let typeJS = #"""
    const __el = document.querySelector('[data-apelin-element="' + n + '"]');
    if (!__el) return { ok:false, error:'element not found' };
    try { __el.focus(); } catch (e) {}
    if (__el.isContentEditable) { __el.textContent = text; }
    else if ('value' in __el) { __el.value = text; }
    else { __el.textContent = text; }
    __el.dispatchEvent(new Event('input', { bubbles:true }));
    __el.dispatchEvent(new Event('change', { bubbles:true }));
    return { ok:true, value: __apelinValue(__el) };
    """#

    fileprivate static let keyJS = #"""
    const __el = document.activeElement || document.body || document.documentElement;
    const __opt = { key:keyName, code:keyName, keyCode:keyCode, which:keyCode, bubbles:true, cancelable:true };
    try { __el.dispatchEvent(new KeyboardEvent('keydown', __opt)); } catch (e) {}
    try { __el.dispatchEvent(new KeyboardEvent('keypress', __opt)); } catch (e) {}
    try { __el.dispatchEvent(new KeyboardEvent('keyup', __opt)); } catch (e) {}
    return { ok:true };
    """#

    fileprivate static let scrollJS = #"""
    window.scrollBy(dx, dy);
    return { ok:true, x: window.scrollX, y: window.scrollY };
    """#

    fileprivate static let waitJS = #"""
    const __needle = (expect || '').toLowerCase();
    if (__needle === '') return { ok:true, found:true };
    const __deadline = Date.now() + timeoutMs;
    const __found = function(){
      try {
        const body = document.body ? document.body.innerText : '';
        return (body + ' ' + (document.title || '')).toLowerCase().indexOf(__needle) >= 0;
      } catch (e) { return false; }
    };
    while (Date.now() < __deadline){
      if (__found()) return { ok:true, found:true };
      await new Promise(function(r){ setTimeout(r, 150); });
    }
    return { ok:true, found:__found() };
    """#

    fileprivate static let evalTailJS = #"""
    let __out = __v;
    if (typeof __out !== 'string') { try { __out = JSON.stringify(__out); } catch (e) { __out = String(__out); } }
    if (typeof __out !== 'string') { __out = String(__out); }
    const __limit = 8000;
    const __over = __out.length > __limit;
    return { value: __over ? __out.slice(0, __limit) : __out, truncated: __over };
    """#

    fileprivate static let checkJS = #"""
    const __words = (document.body ? document.body.innerText : '').trim();
    const __low = __words.toLowerCase();
    const __phrases = ['this site can not be reached','this site can\u2019t be reached',"this site can't be reached",'err_connection','err_name','404 not found','page not found','unable to connect','no internet'];
    const __errors = [];
    for (let i = 0; i < __phrases.length; i++){ if (__low.indexOf(__phrases[i]) >= 0) __errors.push(__phrases[i]); }
    return { url: location.href, title: document.title || '', blank: __words.length === 0, errors: __errors, text: __words.slice(0, 800) };
    """#
}
