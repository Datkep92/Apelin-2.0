import ApelinProtocol
import UIKit

// FORK-PERSONALISATION: hồ sơ cấu hình (owner, 2026-12-10)
/// The configuration profiles: one row each, the one in hand ticked, a tap on
/// a row choosing it. Adding one starts it from the settings in hand; a row
/// swiped open is edited or deleted.
final class AgentProfilesController: TableController {
    private enum Section: Hashable {
        case profiles
        case add
    }

    private enum RowID: Hashable {
        case profile(String)
        case add
    }

    private struct Row: Equatable {
        let id: RowID
        let name: String
        let detail: String
        let selected: Bool
    }

    private lazy var dataSource = TableDataSource<Section, RowID, Row>(
        tableView: tableView,
        identifier: { $0.id },
    ) { [weak self] table, _, row in
        self?.cell(in: table, row: row)
    }

    private func updateRows() {
        dataSource.headerTitle = { section in
            switch section {
            case .profiles: String(localized: "Profiles")
            case .add: nil
            }
        }
        dataSource.footerTitle = { section in
            switch section {
            case .profiles:
                String(localized: "A profile gathers the approval mode, accepting project file edits on its own, Propose-only and the model. Choosing one applies it at once; a chat already running follows it with the next message it sends, exactly as a change on the Permission Mode page does.")
            case .add:
                String(localized: "A new profile starts from the settings in hand. Swipe a profile to edit or delete it.")
            }
        }
        dataSource.update([
            (.profiles, AgentProfiles.all.map { profile in
                Row(
                    id: .profile(profile.id),
                    name: profile.displayName,
                    detail: AgentProfiles.summary(profile),
                    selected: profile.id == AgentProfiles.selectedID,
                )
            }),
            (.add, [Row(id: .add, name: String(localized: "Add Profile"), detail: "", selected: false)]),
        ], reconfigure: true)
    }

    init() {
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init()")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Configuration Profiles")
        updateRows()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateRows()
    }

    private func cell(in tableView: UITableView, row: Row) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "profile")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "profile")
        var content = cell.defaultContentConfiguration()
        content.text = row.name
        content.secondaryText = row.detail.isEmpty ? nil : row.detail
        content.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = content
        switch row.id {
        case .profile:
            cell.accessoryType = row.selected ? .checkmark : .none
        case .add:
            cell.accessoryType = .none
        }
        cell.selectionStyle = .default
        return cell
    }

    override func tableView(_: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let row = dataSource.value(at: indexPath) else { return }
        switch row.id {
        case let .profile(id):
            guard let profile = AgentProfiles.profile(id) else { return }
            choose(profile)
        case .add:
            edit(AgentProfiles.draft(), isNew: true)
        }
    }

    /// Choosing a profile applies it, taking the device owner's word first
    /// when it turns on Full mode, exactly as the Permission Mode page does.
    private func choose(_ profile: AgentProfile) {
        if profile.mode == .full, AgentPermissions.mode != .full {
            presentConfirmation(
                title: "Enable Full Mode?",
                message: "The agent can run commands as root without asking, with full control of this device. Each chat switches when you send its next message.",
                confirmTitle: "Enable Full Mode",
                destructive: true,
            ) { [weak self] in
                Task { @MainActor in
                    guard await DeviceOwnerCheck.confirm(
                        reason: String(localized: "Let the agent run commands as root without asking."),
                    ) else { return }
                    AgentProfiles.apply(profile)
                    self?.updateRows()
                }
            }
            return
        }
        AgentProfiles.apply(profile)
        updateRows()
    }

    private func edit(_ profile: AgentProfile, isNew: Bool) {
        let editor = AgentProfileEditorController(profile: profile, isNew: isNew) { [weak self] saved in
            if isNew {
                AgentProfiles.add(saved)
            } else {
                AgentProfiles.update(saved)
            }
            self?.updateRows()
        }
        navigationController?.pushViewController(editor, animated: true)
    }

    override func tableView(
        _: UITableView,
        leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath,
    ) -> UISwipeActionsConfiguration? {
        guard case let .profile(id)? = dataSource.value(at: indexPath)?.id,
              let profile = AgentProfiles.profile(id)
        else { return nil }
        let swipe = UIContextualAction(style: .normal, title: String(localized: "Edit")) { [weak self] _, _, done in
            self?.edit(profile, isNew: false)
            done(true)
        }
        swipe.backgroundColor = .systemBlue
        return UISwipeActionsConfiguration(actions: [swipe])
    }

    override func tableView(
        _: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath,
    ) -> UISwipeActionsConfiguration? {
        guard case let .profile(id)? = dataSource.value(at: indexPath)?.id,
              AgentProfiles.profile(id) != nil
        else { return nil }
        let swipe = UIContextualAction(style: .destructive, title: String(localized: "Delete")) { [weak self] _, _, done in
            AgentProfiles.remove(id: id)
            self?.updateRows()
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [swipe])
    }
}

// FORK-PERSONALISATION: hồ sơ cấu hình (owner, 2026-12-10)
/// One profile, edited: its name, the approval mode, the two switches and
/// whether it also switches the model. New, it starts from the settings in
/// hand; the sheet builds nothing until Save.
final class AgentProfileEditorController: TableController {
    private enum Section: Hashable {
        case name
        case mode
        case options
        case model
    }

    private enum RowID: Hashable {
        case name
        case mode(ApprovalMode)
        case autoAccept
        case proposeOnly
        case model
    }

    private struct Row: Equatable {
        let id: RowID
        let selected: Bool
        let detail: String?
    }

    private let isNew: Bool
    private let onSave: (AgentProfile) -> Void
    private var draft: AgentProfile
    private var includeModel: Bool
    private let nameField = UITextField()

    private lazy var dataSource = TableDataSource<Section, RowID, Row>(
        tableView: tableView,
        identifier: { $0.id },
    ) { [weak self] table, _, row in
        self?.cell(in: table, row: row)
    }

    init(profile: AgentProfile, isNew: Bool, onSave: @escaping (AgentProfile) -> Void) {
        draft = profile
        self.isNew = isNew
        self.onSave = onSave
        includeModel = profile.carriesModel || (isNew && ComposerModelSelection.current != nil)
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init(profile:isNew:onSave:)")
    }

    private var modes: [ApprovalMode] { [.confirm, .relaxed, .full] }

    private func updateRows() {
        dataSource.headerTitle = { section in
            switch section {
            case .name: String(localized: "Name")
            case .mode: String(localized: "Permission Mode")
            case .options: String(localized: "Options")
            case .model: String(localized: "Model")
            }
        }
        dataSource.footerTitle = { section in
            switch section {
            case .name, .mode: nil
            case .options:
                String(localized: "Accepting project file edits on its own and Propose-only are applied with the mode when the profile is chosen.")
            case .model:
                String(localized: "When this is on, the profile switches to the model the composer is set to now, and switching to the profile later moves the model back to it.")
            }
        }
        dataSource.update([
            (.name, [Row(id: .name, selected: false, detail: nil)]),
            (.mode, modes.map { Row(id: .mode($0), selected: $0 == draft.mode, detail: nil) }),
            (.options, [
                Row(id: .autoAccept, selected: draft.autoAcceptFileEdits, detail: nil),
                Row(id: .proposeOnly, selected: draft.proposeOnly, detail: nil),
            ]),
            (.model, [Row(id: .model, selected: includeModel, detail: modelDetail)]),
        ], reconfigure: true)
    }

    /// The model that would be saved: the reader's current one, else the one
    /// the profile already carried.
    private var modelDetail: String? {
        guard includeModel else { return nil }
        if let current = ComposerModelSelection.current { return current.model }
        return draft.model
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = isNew ? String(localized: "New Profile") : String(localized: "Edit Profile")
        nameField.font = .preferredFont(forTextStyle: .body)
        nameField.adjustsFontForContentSizeCategory = true
        nameField.autocapitalizationType = .words
        nameField.autocorrectionType = .no
        nameField.spellCheckingType = .no
        nameField.clearButtonMode = .whileEditing
        nameField.returnKeyType = .done
        nameField.text = draft.displayName
        nameField.placeholder = String(localized: "Name")
        nameField.accessibilityLabel = String(localized: "Name")
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: String(localized: "Save"),
            primaryAction: UIAction { [weak self] _ in self?.save() },
        )
        updateRows()
    }

    private func cell(in tableView: UITableView, row: Row) -> UITableViewCell {
        switch row.id {
        case .name:
            let cell = tableView.dequeueReusableCell(withIdentifier: "name")
                ?? nameCell()
            return cell
        case let .mode(mode):
            let cell = tableView.dequeueReusableCell(withIdentifier: "mode")
                ?? UITableViewCell(style: .default, reuseIdentifier: "mode")
            var content = cell.defaultContentConfiguration()
            content.text = AgentPermissions.title(for: mode)
            cell.contentConfiguration = content
            cell.accessoryType = row.selected ? .checkmark : .none
            cell.accessibilityTraits = row.selected ? [.button, .selected] : [.button]
            cell.selectionStyle = .default
            return cell
        case .autoAccept, .proposeOnly, .model:
            let cell = tableView.dequeueReusableCell(withIdentifier: "toggle")
                ?? UITableViewCell(style: .subtitle, reuseIdentifier: "toggle")
            var content = cell.defaultContentConfiguration()
            content.text = switchTitle(for: row.id)
            content.secondaryText = row.detail
            content.secondaryTextProperties.color = .secondaryLabel
            cell.contentConfiguration = content
            cell.accessoryType = .none
            cell.selectionStyle = .none
            let toggle = (cell.accessoryView as? UISwitch) ?? UISwitch()
            toggle.isOn = row.selected
            toggle.removeTarget(nil, action: nil, for: .valueChanged)
            toggle.addTarget(self, action: #selector(toggled(_:)), for: .valueChanged)
            toggle.tag = tag(for: row.id)
            cell.accessoryView = toggle
            return cell
        }
    }

    private func nameCell() -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: "name")
        cell.selectionStyle = .none
        cell.isAccessibilityElement = false
        nameField.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(nameField)
        let margins = cell.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            nameField.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            nameField.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            nameField.topAnchor.constraint(equalTo: margins.topAnchor),
            nameField.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            cell.contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 52),
        ])
        return cell
    }

    private func switchTitle(for id: RowID) -> String {
        switch id {
        case .autoAccept: String(localized: "Accept Project File Edits on My Own")
        case .proposeOnly: String(localized: "Propose Only, Change Nothing")
        case .model: String(localized: "Switch the Model Too")
        case .name, .mode: ""
        }
    }

    /// The switch rows, as tags, so one action serves all three.
    private func tag(for id: RowID) -> Int {
        switch id {
        case .autoAccept: 0
        case .proposeOnly: 1
        case .model: 2
        case .name, .mode: -1
        }
    }

    override func tableView(_: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool {
        if case .mode = dataSource.value(at: indexPath)?.id { return true }
        return false
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard case let .mode(mode) = dataSource.value(at: indexPath)?.id else { return }
        draft.mode = mode
        updateRows()
    }

    @objc private func toggled(_ toggle: UISwitch) {
        switch toggle.tag {
        case 0: draft.autoAcceptFileEdits = toggle.isOn
        case 1: draft.proposeOnly = toggle.isOn
        case 2: includeModel = toggle.isOn
        default: return
        }
        updateRows()
    }

    private func save() {
        view.endEditing(true)
        let typed = (nameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else {
            nameField.becomeFirstResponder()
            presentNotice(
                title: "Name the Profile",
                message: "Give the profile a name so it can be told apart from the others.",
            )
            return
        }
        var profile = draft
        profile.name = typed
        // A name left as a built-in's keeps its translated key; a name the
        // reader typed or changed becomes their own text.
        profile.nameKey = typed == draft.displayName ? draft.nameKey : nil
        if includeModel {
            if let current = ComposerModelSelection.current {
                profile.provider = current.provider
                profile.model = current.model
                profile.profileID = current.profileID
            }
        } else {
            profile.provider = nil
            profile.model = nil
            profile.profileID = nil
        }
        onSave(profile)
        navigationController?.popViewController(animated: true)
    }
}
