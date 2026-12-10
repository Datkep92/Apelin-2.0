import ApelinProtocol
import UIKit

/// The approval mode, and below it Ask Before Using the Screen, which holds
/// in Strict and Relaxed and asks nothing in Full (owner, 2026-12-09).
/// FORK-PERSONALISATION: full-asks-nothing.
/// Two settings of their own sit under those: accepting a project file
/// change without the diff card, and Propose-only, which refuses every tool
/// that would change the device in every mode (owner, 09/12/2026).
/// FORK-PERSONALISATION: chế độ tự nhận sửa tệp và chỉ bàn (owner, 09/12/2026)
final class PermissionModeController: TableController {
    private let modes: [ApprovalMode] = [.confirm, .relaxed, .full]

    private enum Section: Hashable {
        case modes
        case screen
        case autoAccept
        case proposeOnly
    }

    private enum RowID: Hashable {
        case mode(ApprovalMode)
        case asksBeforeScreen
        case autoAcceptFileEdits
        case proposeOnly
    }

    private struct Row: Equatable {
        let id: RowID
        let selected: Bool
    }

    private lazy var dataSource = TableDataSource<Section, RowID, Row>(
        tableView: tableView,
        identifier: { $0.id },
    ) { [weak self] table, _, row in
        self?.cell(in: table, row: row)
    }

    private func updateRows() {
        dataSource.footerTitle = { section in
            switch section {
            case .modes: AgentPermissions.explanation
            case .screen: String(localized: "While this is on, the agent asks you before it opens an app or a link, reads what is on the screen or acts on it, through Apelin’s screen tools or icli, in Strict and Relaxed; Full mode asks nothing at all. A screenshot, too, asks in Strict and Relaxed and never in Full. Each chat follows a change when you send its next message.")
            case .autoAccept: String(localized: "While this is on, a change to a file of the project — a new file, an edit, a rewrite or taking one back — goes ahead without the card that shows the change first. Every other tool still asks as it did, in Strict and Relaxed; Full mode asks nothing anyway. Each chat follows a change when you send its next message.")
            case .proposeOnly: String(localized: "While this is on the chat only reads, explains and gives you a plan: every tool that would change this device is refused, in every mode, Full included, and the agent is told to write its plan instead. Turn it off when you want the plan carried out. Each chat follows a change when you send its next message.")
            }
        }
        dataSource.update([
            (.modes, modes.map { Row(id: .mode($0), selected: $0 == AgentPermissions.mode) }),
            (.screen, [Row(id: .asksBeforeScreen, selected: AgentPermissions.asksBeforeScreen)]),
            (.autoAccept, [Row(id: .autoAcceptFileEdits, selected: AgentPermissions.autoAcceptFileEdits)]),
            (.proposeOnly, [Row(id: .proposeOnly, selected: AgentPermissions.proposeOnly)]),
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
        title = String(localized: "Permission Mode")
        updateRows()
    }

    private func cell(in tableView: UITableView, row: Row) -> UITableViewCell {
        switch row.id {
        case let .mode(mode):
            let cell = tableView.dequeueReusableCell(withIdentifier: "mode")
                ?? UITableViewCell(style: .default, reuseIdentifier: "mode")
            var content = cell.defaultContentConfiguration()
            content.text = AgentPermissions.title(for: mode)
            cell.contentConfiguration = content
            let selected = row.selected
            cell.accessoryType = selected ? .checkmark : .none
            cell.accessibilityTraits = selected ? [.button, .selected] : [.button]
            return cell
        case .asksBeforeScreen, .autoAcceptFileEdits, .proposeOnly:
            // The switch says on or off itself; the row's text names it.
            let cell = tableView.dequeueReusableCell(withIdentifier: "toggle")
                ?? UITableViewCell(style: .default, reuseIdentifier: "toggle")
            var content = cell.defaultContentConfiguration()
            content.text = switchTitle(for: row.id)
            cell.contentConfiguration = content
            cell.selectionStyle = .none
            let toggle = (cell.accessoryView as? UISwitch) ?? UISwitch()
            toggle.isOn = row.selected
            toggle.removeTarget(nil, action: nil, for: .valueChanged)
            switch row.id {
            case .autoAcceptFileEdits:
                toggle.addTarget(self, action: #selector(autoAcceptFileEditsChanged(_:)), for: .valueChanged)
            case .proposeOnly:
                toggle.addTarget(self, action: #selector(proposeOnlyChanged(_:)), for: .valueChanged)
            default:
                toggle.addTarget(self, action: #selector(asksBeforeScreenChanged(_:)), for: .valueChanged)
            }
            cell.accessoryView = toggle
            return cell
        }
    }

    /// The name of each switch row; the state is the switch's own.
    private func switchTitle(for id: RowID) -> String {
        switch id {
        case .asksBeforeScreen: String(localized: "Ask Before Using the Screen")
        case .autoAcceptFileEdits: String(localized: "Accept Project File Edits on My Own")
        case .proposeOnly: String(localized: "Propose Only, Change Nothing")
        case .mode: ""
        }
    }

    override func tableView(_: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool {
        if case .mode = dataSource.value(at: indexPath)?.id {
            return true
        }
        return false
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard case let .mode(mode) = dataSource.value(at: indexPath)?.id else { return }
        let current = AgentPermissions.mode
        guard mode != current else { return }
        switch mode {
        // Root without asking: confirmed in words, then by the device owner.
        // Leaving Full never asks.
        case .full:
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
                    self?.save(mode)
                }
            }
        case .relaxed where current == .confirm:
            presentConfirmation(
                title: "Enable Relaxed Mode?",
                message: "The agent can run commands and make changes without asking, within the app’s permissions. Each chat switches when you send its next message.",
                confirmTitle: "Enable Relaxed Mode",
            ) { [weak self] in self?.save(mode) }
        default:
            save(mode)
        }
    }

    private func save(_ mode: ApprovalMode) {
        AgentPermissions.mode = mode
        // A profile's own arrangement no longer stands; the selection goes.
        AgentProfiles.clearSelectionIfDiverged()
        updateRows()
    }

    @objc private func asksBeforeScreenChanged(_ toggle: UISwitch) {
        AgentPermissions.asksBeforeScreen = toggle.isOn
        updateRows()
    }

    // FORK-PERSONALISATION: chế độ tự nhận sửa tệp và chỉ bàn (owner, 09/12/2026)
    @objc private func autoAcceptFileEditsChanged(_ toggle: UISwitch) {
        AgentPermissions.autoAcceptFileEdits = toggle.isOn
        AgentProfiles.clearSelectionIfDiverged()
        updateRows()
    }

    @objc private func proposeOnlyChanged(_ toggle: UISwitch) {
        AgentPermissions.proposeOnly = toggle.isOn
        AgentProfiles.clearSelectionIfDiverged()
        updateRows()
    }
}
