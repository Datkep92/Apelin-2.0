import ApelinProtocol
import Foundation

/// Two device-wide choices, the mode and Ask Before Using the Screen,
/// synchronized to the receiving session on every send.
enum AgentPermissions {
    static var mode: ApprovalMode {
        get {
            UserDefaults.standard.string(forKey: "agent.permissionMode")
                .flatMap(ApprovalMode.init(rawValue:)) ?? .relaxed
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "agent.permissionMode") }
    }

    /// Ask Before Using the Screen (owner, 2026-10-30): on unless the reader
    /// turned it off. While on, the agent asks before every UI tree read,
    /// UI action and icli command, and the host holds it to that
    /// (`ScreenConsent`). Full mode is the exception and asks nothing at all
    /// (owner, 2026-12-09, `asksBeforeScreen(in:)`).
    static var asksBeforeScreen: Bool {
        get { UserDefaults.standard.object(forKey: "agent.asksBeforeScreen") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "agent.asksBeforeScreen") }
    }

    /// What a chat is told, from the mode it is given to: Full gives the
    /// agent every permission and raises no card, the screen's included
    /// (owner, 2026-12-09). FORK-PERSONALISATION: full-asks-nothing.
    static func asksBeforeScreen(in mode: ApprovalMode) -> Bool {
        ScreenConsent.asks(asksBeforeScreen, mode: mode)
    }

    // FORK-PERSONALISATION: chế độ tự nhận sửa tệp và chỉ bàn (owner, 09/12/2026)
    /// Accept project file edits on my own: a write, a create, an edit or a
    /// revert of a project file goes ahead with no card shown, while every
    /// other tool still asks as it did, in Strict and Relaxed. It says
    /// nothing in Full mode, which already asks nothing.
    static var autoAcceptFileEdits: Bool {
        get { UserDefaults.standard.object(forKey: "agent.autoAcceptFileEdits") as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: "agent.autoAcceptFileEdits") }
    }

    /// Propose-only: the chat reads and talks and changes nothing. Every tool
    /// that would change the device is refused — files, commands, installs,
    /// the screen — in every mode, Full included, and the agent is told to
    /// write its plan instead. Read-only tools run as usual.
    static var proposeOnly: Bool {
        get { UserDefaults.standard.object(forKey: "agent.proposeOnly") as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: "agent.proposeOnly") }
    }

    static func title(for mode: ApprovalMode) -> String {
        switch mode {
        case .confirm: String(localized: "Strict")
        case .relaxed: String(localized: "Relaxed")
        case .full: String(localized: "Full")
        }
    }

    static var explanation: String {
        String(localized: "Strict: asks before commands and sensitive changes.\n\nRelaxed: runs these operations without asking, within the app’s permissions, but asks before any command that runs as root.\n\nFull: runs commands as root without asking too.")
    }
}
