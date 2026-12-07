import ApelinProtocol
import Foundation

extension Notification.Name {
    /// Posted when the picker's own settings change — which tab it opens at,
    /// and whether it hides the models that failed a test — so a sheet that
    /// is open follows them.
    static let modelPickerPreferencesChanged = Notification.Name("wiki.qaq.apelin.modelPickerPreferencesChanged")
}

/// Which of the configurations that serve one model should send it.
///
/// A model id is not a secret of one configuration: the same `deepseek` id is
/// served by several API keys at several Base URLs, and the picker lists it
/// once. Picking that row has to answer which key sends it, and the answer
/// that costs the reader nothing is the key that last answered with it — a
/// key a test marked failed is the last one tried.
enum ModelChoice {
    /// How good a state is for sending: a key that works, then one never
    /// tested (nothing says it will fail), then one being tested, and last
    /// one that failed.
    static func rank(_ state: ModelProbeState) -> Int {
        switch state {
        case .healthy: 0
        case .idle: 1
        case .probing: 2
        case .unhealthy: 3
        }
    }

    /// Whether `account` is the configuration the reader sends with now, the
    /// tie-breaker between two keys that are as good: keeping the key in hand
    /// changes nothing the reader can see.
    static func isCurrent(_ account: AgentAccount, _ current: ComposerModelSelection?) -> Bool {
        guard let current else { return false }
        return account.provider == current.provider && account.profileID == current.profileID
    }

    /// The configuration of `indices` that should send the model, or nil
    /// when none can. `state` answers how a configuration's saved key last
    /// did with the model.
    static func preferred(
        among indices: [Int],
        accounts: [AgentAccount],
        current: ComposerModelSelection?,
        state: (AgentAccount) -> ModelProbeState,
    ) -> Int? {
        indices.min { left, right in
            let leftAccount = accounts[left]
            let rightAccount = accounts[right]
            let leftRank = rank(state(leftAccount))
            let rightRank = rank(state(rightAccount))
            if leftRank != rightRank { return leftRank < rightRank }
            let leftCurrent = isCurrent(leftAccount, current)
            let rightCurrent = isCurrent(rightAccount, current)
            if leftCurrent != rightCurrent { return leftCurrent }
            return left < right
        }
    }

    /// Whether a row should still be offered while the picker hides what
    /// failed: a model with no key marked failed, which keeps every model
    /// that was simply never tested.
    static func isUsable(
        among indices: [Int],
        accounts: [AgentAccount],
        state: (AgentAccount) -> ModelProbeState,
    ) -> Bool {
        indices.contains { rank(state(accounts[$0])) != 3 }
    }
}

/// The picks the model picker keeps for itself, so reopening it lands where
/// the reader left it.
enum ModelPickerPreferences {
    private static let tabKey = "modelPicker.tab"
    private static let workingKey = "modelPicker.onlyWorking"

    /// The tab the sheet opens at: 0 the models of the configuration in use,
    /// 1 the configurations, 2 every model there is.
    static var tab: Int {
        get { UserDefaults.standard.object(forKey: tabKey) as? Int ?? 1 }
        set { UserDefaults.standard.set(newValue, forKey: tabKey) }
    }

    /// Whether the flat list hides a model whose every key failed a test.
    static var onlyWorking: Bool {
        get { UserDefaults.standard.bool(forKey: workingKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: workingKey)
            NotificationCenter.default.post(name: .modelPickerPreferencesChanged, object: nil)
        }
    }
}
