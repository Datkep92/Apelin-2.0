import ApelinProtocol
import UIKit

/// What a chat can configure about its models without opening Settings:
/// every signed-in configuration and the models it offers, the model list
/// each one enables, a run that tests every enabled model, and whether the
/// picker hides the ones a test marked failed.
///
/// Pushed from the model picker, and opened by the composer's Models button.
/// A model picked on a configuration's page lands in the conversation, and
/// the sheet closes over it.
final class ChatModelQuickSetupController: TableController {
    private enum Section: Hashable {
        case configurations
        case options
    }

    private struct Row: Equatable {
        enum Kind: Equatable {
            case account(Int)
            case modelProviders
            case healthCheck
            case onlyWorking
        }

        let kind: Kind
        let title: String
        let detail: String?
        let count: Int
        /// The health check's row while its run is going.
        var busy = false

        var id: String {
            switch kind {
            case let .account(index): "account \(index)"
            case .modelProviders: "model providers"
            case .healthCheck: "model health check"
            case .onlyWorking: "only working models"
            }
        }
    }

    /// Every signed-in configuration, including the ones enabling no model:
    /// turning those on is what this page is for.
    private var accounts: [AgentAccount]
    private var sections: [(Section, [Row])] = []
    private var runningCheck: Bool { ModelHealthRun.isRunning }

    /// Where a model picked on a configuration's page goes: the chat sets the
    /// conversation's model with it, so choosing what to enable and using it
    /// are one gesture.
    var onPickModel: ((ComposerModelSelection) -> Void)?

    init(accounts: [AgentAccount]) {
        self.accounts = accounts
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(accounts:) is not used")
    }

    private lazy var dataSource = TableDataSource<Section, String, Row>(
        tableView: tableView,
        identifier: { $0.id },
    ) { [weak self] _, indexPath, row in
        self?.cell(for: row, at: indexPath)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Quick Setup")
        navigationItem.largeTitleDisplayMode = .never
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(checkFinished),
            name: .modelHealthCheckDidFinish,
            object: nil,
        )
        // The run's first test is what says it is going.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(checkFinished),
            name: .modelHealthDidUpdate,
            object: nil,
        )
        reload()
    }

    /// The configurations again, each with the models it has now, and the
    /// options beside them.
    private func reload() {
        let configurations = accounts.enumerated().map { index, account in
            Row(
                kind: .account(index),
                title: account.title,
                detail: modelsPreview(of: account),
                count: account.models?.count ?? 0,
            )
        }
        let options: [Row] = [
            Row(
                kind: .modelProviders,
                title: String(localized: "Model Providers"),
                detail: nil,
                count: 0,
            ),
            Row(
                kind: .healthCheck,
                title: String(localized: "Model Health Check"),
                detail: String(localized: "Probe all models to mark inactive ones"),
                count: 0,
                busy: runningCheck,
            ),
            Row(
                kind: .onlyWorking,
                title: String(localized: "Only Working Models"),
                detail: nil,
                count: 0,
            ),
        ]
        sections = [(.configurations, configurations), (.options, options)]
        // Cells here are made anew, so a changed row is reloaded, never
        // reconfigured, which UIKit refuses for a new cell.
        dataSource.update(sections)
    }

    /// The first models a configuration offers, so a row says what is behind
    /// it; the provider when it lists none yet.
    private func modelsPreview(of account: AgentAccount) -> String? {
        let models = account.models ?? []
        guard !models.isEmpty else { return account.provider.displayName }
        return models.prefix(3).joined(separator: ", ")
    }

    private func cell(for row: Row, at _: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var content = UIListContentConfiguration.subtitleCell()
        content.text = row.title
        content.secondaryText = row.detail
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 2
        content.textProperties.numberOfLines = 1
        cell.contentConfiguration = content
        switch row.kind {
        case .account, .modelProviders:
            cell.accessoryType = .disclosureIndicator
            cell.accessibilityTraits = .button
        case .healthCheck:
            cell.accessoryType = .none
            cell.accessibilityTraits = .button
            // A second run while one is going would test the same models
            // twice and answer two progress notices.
            if runningCheck {
                cell.selectionStyle = .none
                cell.isUserInteractionEnabled = false
            } else {
                cell.selectionStyle = .default
                cell.isUserInteractionEnabled = true
            }
        case .onlyWorking:
            let toggle = UISwitch()
            toggle.isOn = ModelPickerPreferences.onlyWorking
            toggle.addAction(UIAction { [weak self] action in
                guard let toggle = action.sender as? UISwitch else { return }
                ModelPickerPreferences.onlyWorking = toggle.isOn
                self?.reload()
            }, for: .valueChanged)
            toggle.accessibilityLabel = String(localized: "Only Working Models")
            cell.accessoryView = toggle
            cell.selectionStyle = .none
            cell.accessibilityTraits = .none
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let row = dataSource.value(at: indexPath) else { return }
        switch row.kind {
        case let .account(index):
            let page = ModelActivationController(account: accounts[index]) { [weak self] selection in
                self?.onPickModel?(selection)
                self?.dismiss(animated: true)
            }
            navigationController?.pushViewController(page, animated: true)
        case .modelProviders:
            navigationController?.pushViewController(ModelProvidersController(), animated: true)
        case .healthCheck:
            runCheck()
        case .onlyWorking:
            break
        }
    }

    /// Every enabled model of every configuration, one after another, with
    /// the result kept: the picker then names the key that works and can
    /// hide the models none of which answered.
    private func runCheck() {
        guard !runningCheck, !accounts.isEmpty else { return }
        let targets = ModelHealthRun.targets(of: accounts)
        ModelHealthRun.report(targets, from: self)
    }

    @objc private func checkFinished() {
        reload()
    }
}
