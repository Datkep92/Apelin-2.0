import CoreFoundation
import Foundation

/// Where the `<system-state>` block's facts come from: the device's
/// language and region settings and its clock. The worker reads them
/// itself, as the mobile user it runs as, so a message another
/// conversation sends gets them too; tests hand in their own.
public struct SystemStateSource: Sendable {
    /// The preferred languages, most preferred first, as BCP 47 tags.
    public var languages: @Sendable () -> [String]
    /// The region, an ISO 3166 code such as `CN`; nil when unset.
    public var region: @Sendable () -> String?
    public var now: @Sendable () -> Date
    public var timeZone: @Sendable () -> TimeZone

    public init(
        languages: @escaping @Sendable () -> [String],
        region: @escaping @Sendable () -> String?,
        now: @escaping @Sendable () -> Date = { Date() },
        timeZone: @escaping @Sendable () -> TimeZone = SystemStateSource.systemTimeZone,
    ) {
        self.languages = languages
        self.region = region
        self.now = now
        self.timeZone = timeZone
    }

    /// The device's zone as it is now: Foundation keeps the one it read
    /// first, and a worker outlives a flight.
    public static let systemTimeZone: @Sendable () -> TimeZone = {
        NSTimeZone.resetSystemTimeZone()
        return TimeZone.current
    }

    /// The device's global preferences: `AppleLanguages` and `AppleLocale`
    /// of the user the process runs as, read again each time (Settings
    /// changes them while a worker runs), else what Foundation has.
    public static let device = preferences { key in
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return CFPreferencesCopyValue(
            key as CFString,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost,
        )
    }

    /// Facts read through `value`, a reader of the global preferences.
    public static func preferences(_ value: @escaping @Sendable (String) -> Any?) -> SystemStateSource {
        SystemStateSource(
            languages: {
                let languages = (value("AppleLanguages") as? [String]) ?? []
                return languages.isEmpty ? Locale.preferredLanguages : languages
            },
            region: {
                SystemState.region(locale: value("AppleLocale") as? String)
                    ?? SystemState.region(language: (value("AppleLanguages") as? [String])?.first)
            },
        )
    }
}

/// What the model reads before every message the user, or another
/// conversation, sends (`AgentSession.prompt` and `steer`): the system
/// language and the reply rule, the local time, the approval mode on now
/// and whether Ask Before Using the Screen is on (owner, 2026-10-30). Like
/// `<project-context>` it is added to the text the model sees,
/// never to the event the app shows, and it stays in that message of the
/// transcript, so every later request sends the same bytes. What changes
/// while a session runs lives here and nowhere in the system prompt, which
/// is the session's snapshot (`PromptState`) and whose cache it would break.
///
/// The language, the time, the mode and the screen setting are in every
/// block: a few dozen tokens, paid in full once and read from the cache
/// after. Saying only
/// what changed would save some forty a message, but the time changes on
/// every one anyway, and a compaction that summarises the message that
/// last named the language or the mode would leave the model guessing.
/// What the system prompt shows — instructions, skills, memory, the
/// environment — is said only when it changed, once, as a delta.
///
/// The reply rule names progress notes: on a device, a rule that said
/// only "Reply" left a Chinese chat's notes between tool calls in the
/// English of the build and install results before them.
///
/// Once per session host's run, the first message of a conversation that
/// ran before the host started also says the host restarted
/// (`restartNote`): on a roothide device the bootstrap's root had been
/// renamed meanwhile, and a chat that went on trusted the paths in its
/// history and spent a turn finding its toolchain and SDK "gone".
enum SystemState {
    static let openingTag = "<system-state>"
    static let closingTag = "</system-state>"
    /// How many preferred languages are named.
    static let maximumLanguages = 3

    // FORK-PERSONALISATION: gửi ngay mở phiên con (owner, 12/12/2026)
    /// The conversation a new one was opened from, when the app started it
    /// beside a turn that was still running. The reader's words crossed over
    /// whole, so where they came from and how to live beside that turn are
    /// said here instead of in the message.
    struct OpenedFrom: Sendable, Equatable {
        /// What the conversation was called, when it had a name.
        var title: String?
        /// `apelin://conversation/<session ID>`: the link that opens it.
        var link: String
    }

    struct Facts {
        // FORK-PERSONALISATION: Full asks nothing, the screen's included (owner, 2026-12-09)
        var languages: [String]
        var region: String?
        var date: Date
        var timeZone: TimeZone
        var mode: ApprovalMode
        /// Ask Before Using the Screen, the app's setting beside the mode.
        var asksBeforeScreen = true
        // FORK-PERSONALISATION: gửi ngay mở phiên con (owner, 12/12/2026)
        /// The conversation this one was opened from; nil for one the reader
        /// started, or one whose opener the app did not name.
        var openedFrom: OpenedFrom?
        // FORK-PERSONALISATION: chế độ tự nhận sửa tệp và chỉ bàn (owner, 09/12/2026)
        /// Propose-only, the app's setting beside the mode: the session
        /// reads and talks and changes nothing, whatever the mode says.
        var proposeOnly = false
        /// What changed since the model was last told (`PromptState`).
        var changes: [String] = []
        /// The session host restarted since the conversation last ran.
        var hostRestarted = false
        /// The install root now, which the restart note names.
        var installRoot: String?
        /// The plan the assistant is carrying out, as `AgentPlan.promptBlock`
        /// writes it: the steps and where each one stands, in every block, so
        /// a turn that follows a compaction, a model switch or a conversation
        /// opened again goes on from the right step instead of doing a done
        /// one twice.
        var plan: String?
        // FORK-PERSONALISATION: công cụ todo_update, danh sách việc còn lại (owner, 2026-12-10)
        /// The to-do list, as `AgentTodoList.promptBlock` writes it: the work
        /// that outlives the turn under way, apart from the plan above. It is
        /// in every block for the same reason — a turn after a compaction, a
        /// model switch or a conversation opened again knows what is left
        /// without the user saying it again.
        var todos: String?
    }

    static func facts(
        _ source: SystemStateSource,
        mode: ApprovalMode,
        asksBeforeScreen: Bool = true,
        // FORK-PERSONALISATION: gửi ngay mở phiên con (owner, 12/12/2026)
        openedFrom: OpenedFrom? = nil,
        proposeOnly: Bool = false,
        changes: [String] = [],
        hostRestarted: Bool = false,
        installRoot: String? = nil,
        plan: String? = nil,
        todos: String? = nil,
    ) -> Facts {
        Facts(
            languages: source.languages(),
            region: source.region(),
            date: source.now(),
            timeZone: source.timeZone(),
            mode: mode,
            asksBeforeScreen: asksBeforeScreen,
            openedFrom: openedFrom,
            proposeOnly: proposeOnly,
            changes: changes,
            hostRestarted: hostRestarted,
            installRoot: installRoot,
            plan: plan,
            todos: todos,
        )
    }

    /// The block, ending with a blank line, to put before the message.
    static func make(_ facts: Facts) -> String {
        let languages = facts.languages.compactMap(tag).prefix(maximumLanguages)
        let language = languages.first.map(name) ?? "not known"
        var system = "- System language: \(language)"
        if !languages.isEmpty {
            system += "; preferred: " + languages.joined(separator: ", ")
        }
        if let region = facts.region.flatMap(regionCode) {
            system += "; region \(region)"
        }
        let reply = languages.isEmpty
            ? "- Write to the user in the language they write in, progress notes included."
            : "- Write to the user in the language they write in, progress notes included; when that is unclear, in \(language)."
        var lines = [
            openingTag,
            "Apelin's note on this message, not the user's words; they do not see it.",
            system + ".",
            reply,
            "- Local time: \(time(facts.date, in: facts.timeZone)).",
            "- Approval mode: \(modeName(facts.mode)).",
            "- Ask Before Using the Screen: \(facts.asksBeforeScreen && facts.mode != .full ? "on" : "off").",
        ]
        // FORK-PERSONALISATION: gửi ngay mở phiên con (owner, 12/12/2026)
        // Where this conversation came from, when the app started it beside a
        // turn that was running: the reader's words crossed over as typed, so
        // where they came from and how to live beside that turn are said here.
        if let openedFrom = facts.openedFrom {
            let title = openedFrom.title ?? ""
            let named = title.isEmpty ? "another conversation" : "the conversation “\(title)”"
            lines.append(
                "- Opened from \(named) (\(openedFrom.link)), which was in the middle of a turn of its own when this one started. If that turn is still running and this work touches it, read that conversation, leave the files it is changing alone, and tell it what you found by message; if it is not running any more, or the work is unrelated, work on your own and say what you did when you are done."
            )
        }
        // FORK-PERSONALISATION: chế độ tự nhận sửa tệp và chỉ bàn (owner, 09/12/2026)
        // Named on its own line, whatever the mode: it overrides every mode,
        // so the model must not infer it from the approval mode alone.
        if facts.proposeOnly {
            lines.append("- Propose-only (plan, do not act): on — every tool that would change the device is refused, whatever the approval mode; read, then present a plan with apelin_plan_update.")
        }
        if let plan = facts.plan {
            lines.append(plan)
        }
        if let todos = facts.todos {
            lines.append(todos)
        }
        if facts.hostRestarted {
            lines.append(restartNote(installRoot: facts.installRoot, changesBelow: !facts.changes.isEmpty))
        }
        if !facts.changes.isEmpty {
            lines.append("- Changed since you were last told; the system prompt still shows the earlier state:")
            // an entry's later lines indented under it
            lines += facts.changes.map { "  - " + $0.replacingOccurrences(of: "\n", with: "\n    ") }
        }
        lines.append(closingTag)
        return lines.joined(separator: "\n") + "\n\n"
    }

    /// That Apelin's session host restarted since the conversation last
    /// ran, and what that means for the paths in its history. The system
    /// prompt is current: a session opened again takes it afresh.
    static func restartNote(installRoot: String?, changesBelow: Bool) -> String {
        let root = installRoot.map { " (install root now: \($0))" } ?? ""
        let current = changesBelow
            ? "the Environment section of the system prompt, with the changes below, is current"
            : "the Environment section of the system prompt is current"
        let sentences: [String] = [
            "- Apelin's background service has restarted since this conversation last ran: the device may have rebooted, and the jailbreak, Apelin or the bootstrap's root path may have changed\(root).",
            "Paths, toolchains, SDKs, processes and files named earlier in this conversation may be stale; \(current).",
            "Check an earlier path before relying on it, and set up, install or import nothing again before checking what is registered now.",
        ]
        return sentences.joined(separator: " ")
    }

    static func modeName(_ mode: ApprovalMode) -> String {
        switch mode {
        case .relaxed: "Relaxed"
        case .confirm: "Strict"
        case .full: "Full"
        }
    }

    /// `Saturday 2026-10-24 23:58, Asia/Shanghai (UTC+08:00)`.
    static func time(_ date: Date, in zone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone
        formatter.dateFormat = "EEEE yyyy-MM-dd HH:mm"
        let offset = zone.secondsFromGMT(for: date) / 60
        let sign = offset < 0 ? "-" : "+"
        let utc = String(format: "UTC%@%02d:%02d", sign, abs(offset) / 60, abs(offset) % 60)
        return "\(formatter.string(from: date)), \(zone.identifier) (\(utc))"
    }

    /// `zh-Hans-CN` as English names it: `Chinese (Simplified, China mainland)`.
    private static func name(_ tag: String) -> String {
        Locale(identifier: "en_US_POSIX").localizedString(forIdentifier: tag) ?? tag
    }

    /// A language tag as the preferences hold it, or nil for anything that
    /// is not one: they are a file the user can write.
    private static func tag(_ value: String) -> String? {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        guard !value.isEmpty, value.count <= 35, value.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return value.replacingOccurrences(of: "_", with: "-")
    }

    private static func regionCode(_ value: String) -> String? {
        let code = value.uppercased()
        guard (2 ... 3).contains(code.count), code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return code
    }

    /// The region of `AppleLocale` (`zh_CN`, `en_GB@calendar=…`).
    static func region(locale: String?) -> String? {
        guard let locale else { return nil }
        let base = locale.split(separator: "@").first.map(String.init) ?? locale
        let parts = base.split(whereSeparator: { $0 == "_" || $0 == "-" })
        guard parts.count >= 2, let last = parts.last else { return nil }
        return regionCode(String(last))
    }

    /// The region subtag of a language tag (`zh-Hans-CN` → `CN`).
    static func region(language: String?) -> String? {
        guard let language else { return nil }
        let parts = language.split(whereSeparator: { $0 == "_" || $0 == "-" }).dropFirst()
        return parts.last { $0.count == 2 || ($0.count == 3 && $0.allSatisfy(\.isNumber)) }.flatMap { regionCode(String($0)) }
    }
}
