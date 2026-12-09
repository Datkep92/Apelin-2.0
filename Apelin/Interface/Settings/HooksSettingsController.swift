import UIKit

// FORK-PERSONALISATION: hook vòng đời công cụ (owner, 09/12/2026)
/// The tool hooks' switch, the file they are read from and how many of them
/// are on. The agent reads both on every call, so a change here holds for a
/// conversation that is already running.
final class HooksSettingsController: TableController {
    private enum Section: Hashable {
        case toggle
        case file
    }

    private enum RowID: Hashable {
        case enabled
        case path
        case count
        case blocking
    }

    private struct Row: Equatable {
        let id: RowID
        let detail: String?
        let on: Bool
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
            case .toggle:
                String(localized: "Runs the hooks in the file below around a tool call, around a model run, and as the session opens and closes. A preTool hook that exits non-zero blocks the call and its output is the tool’s answer; one that fails to run blocks it too when its onFailure is block. The agent’s own file tools never write this folder: only you change a hook.")
            case .file:
                String(localized: "Each hook is an object with event (sessionStart, sessionEnd, preModel, postModel, preTool or postTool), tool (a tool name, or * for every tool; a session or model hook matches only *), command (a shell command), timeoutSeconds (10 unless given, at most 60), enabled, and onFailure (continue, the default, or block). With no file, no hook runs.")
            }
        }
        let summary = AgentHooks.summary()
        dataSource.update([
            (.toggle, [Row(id: .enabled, detail: nil, on: AgentHooks.isEnabled)]),
            (.file, [
                Row(id: .path, detail: AgentHooks.file.path, on: false),
                Row(id: .count, detail: "\(summary.enabled) / \(summary.total)", on: false),
                Row(id: .blocking, detail: "\(summary.blocking)", on: false),
            ]),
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
        title = String(localized: "Tool Hooks")
        updateRows()
    }

    private func cell(in tableView: UITableView, row: Row) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "hook")
            ?? UITableViewCell(style: .value1, reuseIdentifier: "hook")
        var content = UIListContentConfiguration.valueCell()
        content.secondaryText = row.detail
        switch row.id {
        case .enabled:
            content.text = String(localized: "Tool Hooks")
            content.secondaryText = nil
            cell.contentConfiguration = content
            cell.selectionStyle = .none
            let toggle = (cell.accessoryView as? UISwitch) ?? UISwitch()
            toggle.isOn = row.on
            toggle.removeTarget(nil, action: nil, for: .valueChanged)
            toggle.addTarget(self, action: #selector(enabledChanged(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            return cell
        case .path:
            content.text = String(localized: "Hooks File")
        case .count:
            content.text = String(localized: "Enabled Hooks")
        case .blocking:
            content.text = String(localized: "Hooks That Block On Failure")
        }
        content.secondaryTextProperties.lineBreakMode = .byTruncatingMiddle
        cell.contentConfiguration = content
        cell.accessoryType = .none
        cell.selectionStyle = .none
        return cell
    }

    override func tableView(_: UITableView, shouldHighlightRowAt _: IndexPath) -> Bool {
        false
    }

    @objc private func enabledChanged(_ toggle: UISwitch) {
        AgentHooks.isEnabled = toggle.isOn
        updateRows()
    }
}
