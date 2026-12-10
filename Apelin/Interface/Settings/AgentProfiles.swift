import ApelinProtocol
import Foundation

// FORK-PERSONALISATION: hồ sơ cấu hình (owner, 2026-12-10)
/// A named bundle of the agent's working settings, so the whole arrangement —
/// the approval mode, accepting project file edits on its own, Propose-only,
/// and the model in hand — is picked in one step instead of switching each
/// control on its own.
///
/// Nothing new travels the wire. Applying a profile writes the same
/// `AgentPermissions` values the app already sends on every `agentOpen` and
/// `agentPrompt`, and sets the same current model the composer sends with, so
/// a chat already running follows it exactly as it follows a change made on
/// the Permission Mode page: with the next message it sends.
struct AgentProfile: Codable, Identifiable, Equatable {
    var id: String
    /// The reader's own name. A built-in profile leaves this empty and names
    /// itself with `nameKey` instead, so its name is translated like any other
    /// text; a profile the reader names, or renames, carries the text here.
    var name: String
    var nameKey: String?
    var mode: ApprovalMode
    var autoAcceptFileEdits: Bool
    var proposeOnly: Bool
    /// The model the profile switches to, when it carries one.
    var provider: AgentProvider?
    var model: String?
    var profileID: String?

    init(
        id: String,
        name: String,
        nameKey: String? = nil,
        mode: ApprovalMode,
        autoAcceptFileEdits: Bool,
        proposeOnly: Bool,
        provider: AgentProvider? = nil,
        model: String? = nil,
        profileID: String? = nil,
    ) {
        self.id = id
        self.name = name
        self.nameKey = nameKey
        self.mode = mode
        self.autoAcceptFileEdits = autoAcceptFileEdits
        self.proposeOnly = proposeOnly
        self.provider = provider
        self.model = model
        self.profileID = profileID
    }

    /// What a row shows: a built-in's translated name, else the reader's.
    var displayName: String {
        guard let nameKey else { return name }
        return Self.builtInName(nameKey)
    }

    /// Whether the profile switches the model as well as the mode.
    var carriesModel: Bool { provider != nil && model != nil }

    /// The built-in names, each spelled as a catalogue key in a switch rather
    /// than through a variable, so the extractor sees every one of them.
    static func builtInName(_ key: String) -> String {
        switch key {
        case "Fast": String(localized: "Fast")
        case "Careful": String(localized: "Careful")
        case "Automatic": String(localized: "Automatic")
        case "Plan Only": String(localized: "Plan Only")
        default: key
        }
    }
}

/// The saved profiles and the one in hand, kept in the app's settings beside
/// the mode and the two switches they stand for. With nothing saved the
/// built-in profiles answer; with none chosen the app behaves exactly as it
/// did before profiles existed (`selected` is nil).
enum AgentProfiles {
    private static let listKey = "agent.profiles"
    private static let selectedKey = "agent.selectedProfileID"

    /// The profiles every device starts with: a fast one that edits files
    /// without showing each diff, a careful one that asks, a fully automatic
    /// one that asks nothing, and one that only plans.
    static var builtIn: [AgentProfile] {
        [
            AgentProfile(id: "fast", name: "", nameKey: "Fast", mode: .relaxed, autoAcceptFileEdits: true, proposeOnly: false),
            AgentProfile(id: "careful", name: "", nameKey: "Careful", mode: .confirm, autoAcceptFileEdits: false, proposeOnly: false),
            AgentProfile(id: "automatic", name: "", nameKey: "Automatic", mode: .full, autoAcceptFileEdits: false, proposeOnly: false),
            AgentProfile(id: "plan", name: "", nameKey: "Plan Only", mode: .relaxed, autoAcceptFileEdits: false, proposeOnly: true),
        ]
    }

    /// Every profile, the reader's own ones included. Nothing saved yet, or
    /// every one deleted, answers the built-ins.
    static var all: [AgentProfile] {
        get {
            guard let data = UserDefaults.standard.data(forKey: listKey),
                  let list = try? JSONDecoder().decode([AgentProfile].self, from: data),
                  !list.isEmpty
            else { return builtIn }
            return list
        }
        set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: listKey)
        }
    }

    /// The profile chosen, or nil when none is: nil is the app as it was.
    static var selectedID: String? {
        get { UserDefaults.standard.string(forKey: selectedKey) }
        set { UserDefaults.standard.set(newValue, forKey: selectedKey) }
    }

    static var selected: AgentProfile? {
        guard let selectedID else { return nil }
        return all.first { $0.id == selectedID }
    }

    static func profile(_ id: String) -> AgentProfile? {
        all.first { $0.id == id }
    }

    static func add(_ profile: AgentProfile) {
        var list = all
        list.append(profile)
        all = list
    }

    static func update(_ profile: AgentProfile) {
        var list = all
        guard let index = list.firstIndex(where: { $0.id == profile.id }) else { return }
        list[index] = profile
        all = list
    }

    static func remove(id: String) {
        all = all.filter { $0.id != id }
        if selectedID == id { selectedID = nil }
    }

    /// A new profile that starts from what is in hand now, so adding one is
    /// the current arrangement given a name.
    static func draft() -> AgentProfile {
        let current = ComposerModelSelection.current
        return AgentProfile(
            id: UUID().uuidString,
            name: "",
            mode: AgentPermissions.mode,
            autoAcceptFileEdits: AgentPermissions.autoAcceptFileEdits,
            proposeOnly: AgentPermissions.proposeOnly,
            provider: current?.provider,
            model: current?.model,
            profileID: current?.profileID,
        )
    }

    /// One line naming what the profile sets, for its row: the mode and the
    /// two switches it turns on, and the model it carries.
    static func summary(_ profile: AgentProfile) -> String {
        var parts = [AgentPermissions.title(for: profile.mode)]
        if profile.proposeOnly { parts.append(String(localized: "Propose Only, Change Nothing")) }
        if profile.autoAcceptFileEdits { parts.append(String(localized: "Accept Project File Edits on My Own")) }
        if let model = profile.model { parts.append(model) }
        return parts.joined(separator: " · ")
    }

    /// A change made by hand to the mode or the two switches leaves the
    /// selected profile's own arrangement: the selection then goes, so no row
    /// claims an arrangement that is no longer in hand. Ask Before Using the
    /// Screen carries no profile, so changing it leaves the selection alone.
    static func clearSelectionIfDiverged() {
        guard let profile = selected else { return }
        if profile.mode != AgentPermissions.mode
            || profile.autoAcceptFileEdits != AgentPermissions.autoAcceptFileEdits
            || profile.proposeOnly != AgentPermissions.proposeOnly
        {
            selectedID = nil
        }
    }

    /// Applies the profile at once: the three permission values the app sends
    /// on the next open and prompt, and the model it carries. The caller shows
    /// the Full-mode confirmation first, as the Permission Mode page does.
    @MainActor
    static func apply(_ profile: AgentProfile) {
        AgentPermissions.mode = profile.mode
        AgentPermissions.autoAcceptFileEdits = profile.autoAcceptFileEdits
        AgentPermissions.proposeOnly = profile.proposeOnly
        selectedID = profile.id
        guard let provider = profile.provider, let model = profile.model else { return }
        Task { await applyModel(provider: provider, model: model, profileID: profile.profileID) }
    }

    /// The model a profile carries, put in hand as the composer sends with it:
    /// resolved against the enabled configurations so its catalog snapshot
    /// comes along, as picking it in the model sheet would.
    @MainActor
    private static func applyModel(provider: AgentProvider, model: String, profileID: String?) async {
        guard let listed = try? await ApelinService.app.agentAccountList().accounts else { return }
        let accounts = EnabledModels.accounts(from: listed)
        guard let account = accounts.first(where: {
            $0.provider == provider && $0.profileID == profileID && ($0.models ?? []).contains(model)
        }) ?? accounts.first(where: {
            $0.provider == provider && $0.profileID == profileID
        }) else { return }
        ComposerModelSelection.current = ModelCandidate(account: account, model: model).selection
    }
}
