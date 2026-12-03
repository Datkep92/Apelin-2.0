import ApelinProtocol
import Foundation

/// A conversation row or an ordered entry in its summary's trace.
struct ChatMessage: Identifiable, Hashable {
    enum Role: Hashable {
        case user
        case assistant
        case thinking(seconds: Int?, tools: Int)
        case tool
        case approval(ApprovalDecision?)
        /// Where the reader's Compact… compacted the conversation; the
        /// row's text is the summary it goes on from, empty for a session
        /// that did not keep it.
        case compaction

        var isActivity: Bool {
            switch self {
            case .thinking, .tool: true
            default: false
            }
        }

        var isApproval: Bool {
            if case .approval = self {
                return true
            }
            return false
        }

        var needsApproval: Bool {
            if case .approval(nil) = self {
                return true
            }
            return false
        }

        var isThinking: Bool {
            if case .thinking(nil, _) = self {
                return true
            }
            return false
        }
    }

    let id: UUID
    var role: Role
    var text: String
    var detail = ""
    var trace: [ChatMessage] = []
    var attachments: [ComposerAttachment]
    /// A user message sent during a run that the run has not taken yet.
    var isQueued = false
    /// A user message another conversation's agent sent: the line shown
    /// over the bubble naming that conversation.
    var sender: String?
    /// A tool row's call, and on a running summary its newest call, for the
    /// line under the summary.
    var banner: ToolCallBanner?
    /// A tool row whose result has not come back yet.
    var awaitsResult = false
    /// On a running summary, the calls in its trace still waiting for a result.
    var runningTools = 0
    /// On the running summary, a model request that failed is being made
    /// again (the session's `reconnecting`) and nothing has come of it yet.
    var isReconnecting = false
    /// On the turn's latest summary while the run goes, the output tokens
    /// the run has received so far (the session's `received`); nil before
    /// the first count, once the run has ended, and for a session older
    /// than the count.
    var receivedTokens: Int?
    /// The summary's count belongs to a reply the run is writing after it:
    /// the figure settles in half a second, not five (`TokenClimb`).
    var receivedSettles = false
    /// On a summary whose run has ended, what the app itself read from that
    /// run's own counts (`ChatTranscript`): how much of its prompt the
    /// provider answered from its cache and how much of the model's window the
    /// prompt took up, shown after the title, as "82% cached · Context 42k / 1M
    /// · near compaction". Nil while the run goes, and for a run whose route
    /// reported no counts and whose model named no window.
    var runNote: String?
    /// An approval of a command that runs as root (`ApprovalCardText`):
    /// the card says so, and Approve checks the device owner first.
    var runsAsRoot = false
    var approvalSections: [ApprovalCardText.Section] = []

    var activityTitle: String {
        guard case let .thinking(seconds, tools) = role else { return text }
        // An unfinished summary counts only the calls still running; between
        // them the model is at work again, so it reads "Thinking…", or
        // "Reconnecting…" while a failed request is made again.
        guard let seconds else {
            if isReconnecting {
                return String(localized: "Reconnecting…")
            }
            guard runningTools > 0 else { return String(localized: "Thinking…") }
            return runningTools == 1
                ? String(localized: "Executing tool…")
                : String(localized: "Executing \(runningTools) tools…")
        }
        return noted(finishedTitle(seconds: seconds, tools: tools))
    }

    /// The title of a summary whose run has ended: how long it thought and
    /// how many calls it made.
    private func finishedTitle(seconds: Int, tools: Int) -> String {
        if seconds <= 0 {
            guard tools > 0 else { return "" }
            return tools == 1 ? String(localized: "Called 1 tool") : String(localized: "Called \(tools) tools")
        }
        if tools <= 0 {
            return seconds == 1
                ? String(localized: "Thought for 1 second")
                : String(localized: "Thought for \(seconds) seconds")
        }
        if seconds == 1 {
            return tools == 1
                ? String(localized: "Thought for 1 second and called 1 tool")
                : String(localized: "Thought for 1 second and called \(tools) tools")
        }
        return tools == 1
            ? String(localized: "Thought for \(seconds) seconds and called 1 tool")
            : String(localized: "Thought for \(seconds) seconds and called \(tools) tools")
    }

    /// `activityTitle` with what the run's own counts said after it, as
    /// "Thought for 3 seconds · 82% cached · Context 42k / 1M".
    private func noted(_ title: String) -> String {
        guard let runNote, !runNote.isEmpty else { return title }
        return title.isEmpty ? runNote : "\(title) · \(runNote)"
    }

    var approvalTitle: String {
        text.components(separatedBy: "\n\n").first ?? ""
    }

    var approvalDetail: String {
        text.components(separatedBy: "\n\n").dropFirst().joined(separator: "\n\n")
    }

    init(id: UUID = UUID(), role: Role, text: String, attachments: [ComposerAttachment] = []) {
        self.id = id
        self.role = role
        self.text = text
        self.attachments = attachments
    }
}

/// How much of a run's model window its prompt took up, as a summary's footer
/// puts it: "Context 42k / 1M", and, from the share at which the session
/// compacts the conversation, that the room left is nearly gone.
enum ContextBudget {
    /// `tokens` short enough to read in a one-line footer, in the reader's own
    /// digits: 850, 42k, 1,2M. Below a thousand the figure is exact; above it
    /// the thousands and the millions are rounded, because a footer says how
    /// big the prompt is, not exactly how many tokens it held.
    static func short(_ tokens: Int, locale: Locale = .current) -> String {
        let millions = 1_000_000
        if tokens < 1000 {
            return decimal(Double(tokens), digits: 0, locale: locale)
        }
        if tokens < millions {
            let thousands = Int((Double(tokens) / 1000).rounded())
            if thousands < 1000 {
                return decimal(Double(thousands), digits: 0, locale: locale) + "k"
            }
        }
        return decimal(Double(tokens) / Double(millions), digits: 1, locale: locale) + "M"
    }

    /// What the footer says about a prompt of `used` tokens in a model that
    /// answers within `window`; nil when the model named no window, because a
    /// size the app guessed would be a lie.
    ///
    /// From `compactThreshold` of the window the session compacts the
    /// conversation, so the line says the room is running out too: "Context
    /// 720k / 1M · near compaction". A window the app never had confirmed —
    /// one the reader typed, or the model's own stand-in — is marked with `~`,
    /// as "Context 42k / ~131k".
    static func note(
        used: Int,
        window: Int?,
        compactThreshold: Double?,
        estimated: Bool = false,
        locale: Locale = .current,
    ) -> String? {
        guard let window, window > 0, used > 0 else { return nil }
        let figure = estimated ? "~\(short(window, locale: locale))" : short(window, locale: locale)
        let room = String(localized: "Context \(short(used, locale: locale)) / \(figure)")
        guard let compactThreshold, compactThreshold > 0, Double(used) / Double(window) >= compactThreshold
        else { return room }
        return "\(room) · \(String(localized: "near compaction"))"
    }

    /// `value` in the reader's decimal sign, without grouping, at most `digits`
    /// decimal places.
    private static func decimal(_ value: Double, digits: Int, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = digits
        return formatter.string(from: value as NSNumber) ?? "\(Int(value.rounded()))"
    }
}
