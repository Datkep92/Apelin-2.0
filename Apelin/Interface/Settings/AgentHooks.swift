import ApelinCore
import CoreFoundation
import Foundation

// FORK-PERSONALISATION: hook vòng đời công cụ (owner, 09/12/2026)
/// The tool hooks' one switch and the file they are read from, as the
/// Settings page shows them. The hooks themselves run in the agent's own
/// process (`ToolHooks` in ApelinAgent), which reads this same preference
/// and the same file on every call: a change here reaches a session that is
/// already running.
enum AgentHooks {
    /// The key `ToolHooks.enabledKey` reads too.
    static let key = "agent.toolHooks"

    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            // the agent's process reads it through CFPreferences; say so now
            _ = CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
        }
    }

    static var folder: URL {
        DataFolder.app.root.appendingPathComponent("Settings", isDirectory: true)
    }

    static var file: URL {
        folder.appendingPathComponent("hooks.json")
    }

    /// How many hooks the file holds, how many of those are on, and how many
    /// of the on ones refuse a call when the hook itself fails to run.
    struct Summary: Equatable {
        var enabled = 0
        var total = 0
        var blocking = 0
    }

    static func summary() -> Summary {
        guard let data = try? Data(contentsOf: file),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entries = root["hooks"] as? [Any]
        else { return Summary() }
        let hooks = entries.compactMap { $0 as? [String: Any] }
        return Summary(
            enabled: hooks.filter { ($0["enabled"] as? Bool) ?? true }.count,
            total: hooks.count,
            blocking: hooks.filter {
                (($0["enabled"] as? Bool) ?? true) && ($0["onFailure"] as? String) == "block"
            }.count,
        )
    }
}
