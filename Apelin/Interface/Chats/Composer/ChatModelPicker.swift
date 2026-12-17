import AlertController
import ApelinProtocol
import UIKit

/// One row of the picker's pages: a configuration, one of its models, a
/// model several of them serve, or a query nothing matched. The item
/// identifier tells rows apart within a snapshot, which two configurations
/// enabling the same model id need.
private enum PickerRow: Equatable {
    /// One provider group (possibly several configurations): the group index,
    /// its title, provider mark, and the line under the title.
    case configuration(Int, String, AgentProvider, String?)
    /// One model of the configuration at this index: the model, what the
    /// line under it holds (a search result names its configuration there),
    /// and whether the composer sends with it now.
    case model(Int, String, String?, Bool)
    /// One model the configuration offers but the reader has not enabled: the
    /// account index, the model, and the line under it saying so. Drawn
    /// dimmed so it reads as not in the list yet; tapping it enables the
    /// model and sends it, which is what Settings' Enable Models page does
    /// with the same catalogue.
    case dormantModel(Int, String, String?)
    /// One model several of the group's configurations serve: the model, the
    /// account indices that serve it, the line under it naming the key that
    /// will send it, and whether one of them is what the composer sends with
    /// now. The model is listed once; opening it picks it with a key that
    /// works, and the key button opens the list to choose another.
    case modelKeys(String, [Int], String?, Bool)
    /// One configuration that can serve the model of the page this is
    /// pushed over: the account index, its name, the address under it, and
    /// whether it is the key in use.
    case key(Int, String, String?, Bool)
    /// A query nothing matched.
    case empty
    /// No configuration offers a model at all, so no page here has anything
    /// to list: the reader turns some on first.
    case noModels

    var id: String {
        switch self {
        case let .configuration(index, _, _, _): "configuration \(index)"
        case let .model(index, model, _, _): "model \(index) \(model)"
        case let .dormantModel(index, model, _): "dormant \(index) \(model)"
        case let .modelKeys(model, _, _, _): "model keys \(model)"
        case let .key(index, _, _, _): "key \(index)"
        case .empty: "empty"
        case .noModels: "no models"
        }
    }

    /// The model the row offers, when it offers one: what a search reads and
    /// what a test probes.
    var modelName: String? {
        switch self {
        case let .model(_, model, _, _): model
        case let .dormantModel(_, model, _): model
        case let .modelKeys(model, _, _, _): model
        default: nil
        }
    }

    /// The configurations that can send this row's model: the list the key
    /// button opens, and what hides a model whose every key failed.
    var servers: [Int]? {
        switch self {
        case let .model(index, _, _, _): [index]
        case let .dormantModel(index, _, _): [index]
        case let .modelKeys(_, list, _, _): list
        default: nil
        }
    }
}

func probeTag(_ indexPath: IndexPath) -> Int {
    indexPath.section * 10_000 + indexPath.row
}

func probeIndexPath(_ tag: Int) -> IndexPath {
    IndexPath(row: tag % 10_000, section: tag / 10_000)
}

/// The small button that tests one model with the key saved in `account`:
/// the row's own tap stays free to pick the model.
@MainActor
private func pickerTestButton(
    model: String,
    account: AgentAccount,
    tag: Int,
    target: Any?,
    action: Selector?,
) -> UIButton {
    let button = UIButton(type: .custom)
    button.tag = tag
    button.frame = CGRect(x: 0, y: 0, width: 28, height: 28)
    if let action {
        button.addTarget(target, action: action, for: .touchUpInside)
    }
    button.accessibilityIdentifier = ModelProbe.retryKey(account: account, model: model)
    applyModelProbeState(to: button, model: model)
    return button
}

/// The button that opens the keys which can send a model, for a row that
/// names the model once and holds several of them.
@MainActor
private func pickerKeyButton(tag: Int, target: Any?, action: Selector?) -> UIButton {
    let button = UIButton(type: .custom)
    button.tag = tag
    button.frame = CGRect(x: 0, y: 0, width: 28, height: 28)
    if let action {
        button.addTarget(target, action: action, for: .touchUpInside)
    }
    button.setImage(UIImage(systemName: "key"), for: .normal)
    button.tintColor = .secondaryLabel
    button.accessibilityLabel = String(localized: "API Key")
    return button
}

/// The mark a picked row keeps in front of its buttons.
@MainActor
private func pickerCheckmark() -> UIImageView {
    let check = UIImageView(image: UIImage(systemName: "checkmark"))
    check.tintColor = .label
    check.contentMode = .center
    check.frame = CGRect(x: 0, y: 0, width: 28, height: 28)
    return check
}

/// One accessory row of controls, laid out with a frame: a cell's accessory
/// view gets no layout of its own, and a stack with no frame is zero wide.
@MainActor
private func pickerAccessory(in cell: UITableViewCell, views: [UIView]) {
    let stack = UIStackView(arrangedSubviews: views)
    stack.axis = .horizontal
    stack.spacing = 8
    let width = CGFloat(views.count) * 28 + CGFloat(max(views.count - 1, 0)) * 8
    stack.frame = CGRect(x: 0, y: 0, width: width, height: 28)
    cell.accessoryView = stack
    cell.accessoryType = .none
}

/// The cell for one row, drawn anew each time it lands: neither page reuses
/// a cell, so two different rows never meet in the same view. Model and key
/// rows get a test button; a row several keys can send gets the key button
/// beside it. Picking the row itself still works as before.
@MainActor
private func pickerCell(
    _ row: PickerRow,
    accounts: [AgentAccount]? = nil,
    selected: ComposerModelSelection? = nil,
    tag: Int = 0,
    target: Any? = nil,
    probeAction: Selector? = nil,
    keysAction: Selector? = nil,
) -> UITableViewCell {
    let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
    var content = UIListContentConfiguration.subtitleCell()
    content.secondaryTextProperties.color = .secondaryLabel
    content.secondaryTextProperties.numberOfLines = 1
    content.textProperties.numberOfLines = 1
    content.textToSecondaryTextVerticalPadding = 2
    switch row {
    case let .configuration(_, title, provider, detail):
        content.text = title
        content.secondaryText = detail
        content.image = provider.icon
        content.imageProperties.maximumSize = CGSize(width: 29, height: 29)
        content.imageProperties.reservedLayoutSize = CGSize(width: 29, height: 29)
        cell.accessoryType = .disclosureIndicator
        cell.accessibilityTraits = .button
    case let .model(index, model, detail, picked):
        content.text = model
        content.secondaryText = detail
        content.textProperties.numberOfLines = 0
        if let accounts, accounts.indices.contains(index), let probeAction {
            let account = accounts[index]
            configureModelProbeButton(
                in: cell,
                retryKey: ModelProbe.retryKey(account: account, model: model),
                model: model,
                selected: picked,
                tag: tag,
                target: target,
                action: probeAction,
            )
        } else {
            cell.accessoryType = picked ? .checkmark : .none
        }
        cell.accessibilityTraits = picked ? [.button, .selected] : [.button]
    case let .dormantModel(_, model, detail):
        content.text = model
        content.secondaryText = detail
        content.textProperties.numberOfLines = 0
        // Dimmed: the model is in the catalogue but not in the reader's list
        // yet. The line under it says so in words too, for VoiceOver.
        content.textProperties.color = .secondaryLabel
        cell.accessoryType = .none
        cell.accessibilityTraits = .button
    case let .modelKeys(model, list, detail, picked):
        content.text = model
        content.secondaryText = detail
        content.textProperties.numberOfLines = 0
        if let accounts, let probeAction, list.allSatisfy(accounts.indices.contains),
           let chosen = ModelChoice.preferred(among: list, accounts: accounts, current: selected, state: { account in
               ModelHealth.shared.state(for: ModelProbe.retryKey(account: account, model: model))
           })
        {
            var views: [UIView] = []
            if picked {
                views.append(pickerCheckmark())
            }
            if list.count > 1, keysAction != nil {
                views.append(pickerKeyButton(tag: tag, target: target, action: keysAction))
            }
            views.append(pickerTestButton(
                model: model,
                account: accounts[chosen],
                tag: tag,
                target: target,
                action: probeAction,
            ))
            pickerAccessory(in: cell, views: views)
        } else {
            cell.accessoryType = picked ? .checkmark : .none
        }
        cell.accessibilityTraits = picked ? [.button, .selected] : [.button]
    case let .key(_, name, detail, picked):
        content.text = name
        content.secondaryText = detail
        content.textProperties.numberOfLines = 0
        cell.accessoryType = picked ? .checkmark : .none
        cell.accessibilityTraits = picked ? [.button, .selected] : [.button]
    case .empty:
        content.text = String(localized: "No Results")
        content.textProperties.color = .secondaryLabel
        content.textProperties.alignment = .center
        cell.selectionStyle = .none
    case .noModels:
        content.text = String(localized: "No Models Enabled")
        content.secondaryText = String(localized: "Choose the models to show in the chat model picker. You can change this later in Model Providers.")
        content.textProperties.numberOfLines = 0
        content.secondaryTextProperties.numberOfLines = 0
        content.textProperties.alignment = .center
        cell.selectionStyle = .none
    }
    cell.contentConfiguration = content
    return cell
}

/// The line under a configuration's title: the Base URL its requests go to,
/// so two keys at two addresses on one host are told apart, the host when
/// only that is known, or the provider when nothing else tells where the row
/// leads.
private func pickerDetail(for account: AgentAccount) -> String? {
    if let endpoint = account.endpoint { return AgentEndpoint.title(endpoint) }
    if let host = account.account { return host }
    return account.name == nil ? nil : account.provider.displayName
}

/// The line under a key's name on the key list: the address it sends to.
private func pickerKeyDetail(for account: AgentAccount) -> String? {
    if let endpoint = account.endpoint { return AgentEndpoint.title(endpoint) }
    return account.account
}

/// The configurations of one group, each named so two are told apart without
/// a secret. `ModelKeys` is the one place that decides it, so a key of a
/// model's list here reads exactly as it does in the composer's key menu:
/// `Relay - API Key A`, the letter standing for its place in the list.
private func pickerKeyLabels(_ indices: [Int], _ accounts: [AgentAccount]) -> [String] {
    ModelKeys.labels(indices.map { accounts[$0] }, title: \.title)
}

/// Whether `account`'s `model` is the one the composer sends with now: the
/// same provider and configuration, the same model.
private func pickerHolds(_ model: String, _ account: AgentAccount, _ selected: ComposerModelSelection?) -> Bool {
    guard let selected else { return false }
    return selected.provider == account.provider
        && selected.profileID == account.profileID
        && selected.model == model
}

/// The configuration's models, each named once. The server sends names as
/// an array, which may repeat; two rows alike would ask the snapshot for one
/// identifier twice, and a snapshot answers such a request by throwing.
private func pickerModels(_ account: AgentAccount) -> [String] {
    var seen: Set<String> = []
    return (account.models ?? []).filter { seen.insert($0).inserted }
}

// FORK-PERSONALISATION: model-families
/// A family's name as a header shows it.
private func pickerFamilyTitle(_ family: String) -> String {
    family == ModelFamily.other ? String(localized: "Other") : family
}

/// `rows` without the models every key of which failed a test, where the
/// reader asked for only the working ones.
private func pickerWorkingRows(_ rows: [PickerRow], accounts: [AgentAccount]) -> [PickerRow] {
    guard ModelPickerPreferences.onlyWorking else { return rows }
    return rows.filter { row in
        guard let name = row.modelName, let servers = row.servers else { return true }
        return ModelChoice.isUsable(among: servers, accounts: accounts, state: { account in
            pickerState(model: name, account: account)
        })
    }
}

/// How a configuration's state with one model is read: the key's own record,
/// which is what the picker's test buttons and the composer's fallback use.
/// The identity comes from `ModelHealth` itself (not `ModelProbe`, which is
/// main-actor isolated), so a page can read a state while it builds rows.
private func pickerState(model: String, account: AgentAccount) -> ModelProbeState {
    let key = ModelHealth.makeRetryKey(provider: account.provider, profileID: account.profileID, model: model)
    return ModelHealth.shared.state(for: key)
}

/// The line under a model several configurations serve: which of them sends
/// it, so the reader knows before tapping, and the rest are one tap away
/// behind the key button.
private func pickerChoiceDetail(
    _ model: String,
    _ list: [Int],
    _ accounts: [AgentAccount],
    _ selected: ComposerModelSelection?,
) -> String? {
    guard let chosen = ModelChoice.preferred(among: list, accounts: accounts, current: selected, state: { account in
        pickerState(model: model, account: account)
    }) else { return nil }
    let label = ModelKeys.controlName(for: accounts[chosen], among: list.map { accounts[$0] }, title: \.title)
    return String(localized: "Sends with \(label)")
}

/// The models of `indices` configurations, each named once. A model one
/// configuration serves is picked here; one several of them serve is still
/// one row, whose tap sends it with a key that works and whose key button
/// opens the list of the others. Both the pushed list and the current
/// configuration's tab use this.
private func pickerModelRows(
    indices: [Int],
    accounts: [AgentAccount],
    selected: ComposerModelSelection?,
) -> [PickerRow] {
    var order: [String] = []
    var servers: [String: [Int]] = [:]
    for accountIndex in indices {
        for model in pickerModels(accounts[accountIndex]) where servers[model]?.contains(accountIndex) != true {
            if servers[model] == nil { order.append(model) }
            servers[model, default: []].append(accountIndex)
        }
    }
    let many = indices.count > 1
    return order.compactMap { model in
        guard let list = servers[model], let first = list.first else { return nil }
        let picked = list.contains { pickerHolds(model, accounts[$0], selected) }
        guard list.count > 1 else {
            return .model(first, model, many ? accounts[first].title : nil, picked)
        }
        return .modelKeys(model, list, pickerChoiceDetail(model, list, accounts, selected), picked)
    }
}

/// The models `indices` configurations offer but the reader has not enabled:
/// the catalogue each signed-in configuration lists, minus what is switched on
/// and what was hidden, each model named once across the page. This is what
/// makes a configuration's page in the picker as complete as Settings' Enable
/// Models page, which reads the same catalogue.
private func pickerDormantRows(
    indices: [Int],
    accounts: [AgentAccount],
    listed: [AgentAccount],
) -> [(Int, String)] {
    var seen: Set<String> = []
    var rows: [(Int, String)] = []
    for index in indices {
        guard let full = listed.first(where: { $0.id == accounts[index].id }) else { continue }
        let enabled = EnabledModels.ids(for: full)
        let hidden = full.isAPIKeyAccount ? EnabledModels.hiddenIDs(for: full) : []
        for model in pickerModels(full) where !enabled.contains(model) && !hidden.contains(model) {
            if seen.insert(model).inserted { rows.append((index, model)) }
        }
    }
    return rows
}

/// The sheet the composer's model button opens: the models of the
/// configuration in use, the enabled configurations, a flat list of every
/// model there is, and a search field answering over every model of every
/// configuration at once. The context menu this replaced had nowhere to
/// type, so a search could not be part of it.
final class ChatModelPickerController: TableController, UISearchResultsUpdating {
    private enum Section: Hashable {
        /// The configurations themselves, while nothing is typed.
        case configurations
        /// The models of the configuration serving the current model (first
        /// tab).
        case current
        /// The models of one configuration the typed query matched.
        case matches(Int)
        // FORK-PERSONALISATION: model-families
        /// One family of the flat list: every model of one maker's line.
        case family(String)
        /// A query nothing matched.
        case noResults
    }

    /// The configurations as the composer's own list held them when the
    /// sheet opened: signed in, enabled, each with something to choose.
    private var accounts: [AgentAccount]
    private var groups: [ModelPickerGrouping.Group]
    /// The Providers tab's own list: every signed-in configuration with a
    /// catalogue, whether or not a model of it is switched on, each holding
    /// only the models that are. Its rows index this list, not `accounts`.
    private var providers: [AgentAccount]
    private var providerGroups: [ModelPickerGrouping.Group]
    private var selected: ComposerModelSelection?
    private var query = ""
    private var sections: [(Section, [PickerRow])] = []
    private let search = UISearchController(searchResultsController: nil)
    private let onPickModel: ((ComposerModelSelection) -> Void)?
    private var currentTab = ModelPickerPreferences.tab
    private var tabSegment: UISegmentedControl!
    private var reloadTask: Task<Void, Never>?
    private var setupTask: Task<Void, Never>?
    /// Every model of every configuration, one row each, built once when the
    /// sheet opens: typing next narrows this list instead of building it
    /// again, which a long catalog made cost a pass over every configuration
    /// per keystroke.
    private var allRows: [PickerRow] = []

    /// The group of configurations serving the model the composer uses now:
    /// the one holding the account whose provider and profile match the
    /// selection, or the first group when nothing is picked yet. Its models
    /// are what the first tab lists.
    private var currentGroup: ModelPickerGrouping.Group? {
        if let selected,
           let index = accounts.firstIndex(where: {
               $0.provider == selected.provider && $0.profileID == selected.profileID
           }) {
            return groups.first { $0.indices.contains(index) }
        }
        return groups.first
    }

    private lazy var dataSource = TableDataSource<Section, String, PickerRow>(
        tableView: tableView,
        identifier: { $0.id },
    ) { [weak self] _, indexPath, row in
        guard let self else { return pickerCell(row) }
        return pickerCell(
            row,
            accounts: self.served(at: indexPath),
            selected: self.selected,
            tag: probeTag(indexPath),
            target: self,
            probeAction: #selector(self.testModel(_:)),
            keysAction: #selector(self.chooseKey(_:)),
        )
    }

    /// The list a row's own section counts: a model row under a search result
    /// belongs to the Providers tab's list, every other row to the enabled
    /// ones. A row drawn before its section is known never reaches past an
    /// array it does not belong to.
    private func served(at indexPath: IndexPath) -> [AgentAccount] {
        guard indexPath.section < sections.count else { return accounts }
        return list(for: sections[indexPath.section].0)
    }

    init(
        accounts: [AgentAccount],
        allAccounts: [AgentAccount]? = nil,
        selected: ComposerModelSelection?,
        onPickModel: ((ComposerModelSelection) -> Void)? = nil,
    ) {
        self.accounts = accounts
        self.selected = selected
        self.onPickModel = onPickModel
        self.groups = ModelPickerGrouping.groups(of: accounts, title: \.title)
        let providers = Self.providerList(from: allAccounts ?? accounts)
        self.providers = providers
        self.providerGroups = ModelPickerGrouping.groups(of: providers, title: \.title)
        super.init(style: .insetGrouped)
        allRows = pickerModelRows(indices: Array(accounts.indices), accounts: accounts, selected: selected)
    }

    /// The Providers tab's rows: every signed-in configuration that has a
    /// catalogue to offer, each as its enabled view. One the reader has
    /// switched nothing on for keeps an empty list, so it is still reachable
    /// and its own page can offer the whole catalogue and switch a model on.
    private static func providerList(from listed: [AgentAccount]) -> [AgentAccount] {
        listed.compactMap { account in
            guard account.signedIn else { return nil }
            let added = EnabledModels.ids(for: account)
            guard account.models?.isEmpty == false || !added.isEmpty else { return nil }
            return EnabledModels.enabledView(of: account)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    deinit {
        reloadTask?.cancel()
        setupTask?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Select Model")
        navigationItem.backButtonDisplayMode = .minimal
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = String(localized: "Search Models")
        search.searchBar.autocapitalizationType = .none
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        let tabs: [String.LocalizationValue] = ["In Use", "Providers", "All Models"]
        tabSegment = UISegmentedControl(items: tabs.map { String(localized: $0) })
        currentTab = min(max(currentTab, 0), 2)
        tabSegment.selectedSegmentIndex = currentTab
        tabSegment.addTarget(self, action: #selector(tabChanged), for: .valueChanged)
        navigationItem.titleView = tabSegment
        let setup = UIBarButtonItem(
            image: UIImage(systemName: "slider.horizontal.3"),
            primaryAction: UIAction { [weak self] _ in self?.showQuickSetup() },
        )
        setup.accessibilityLabel = String(localized: "Quick Setup")
        // FORK-PERSONALISATION: model-families — test theo họ model
        let test = UIBarButtonItem(image: UIImage(systemName: "bolt"), menu: testMenu())
        test.accessibilityLabel = String(localized: "Test Models")
        navigationItem.rightBarButtonItems = [setup, test]
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(healthChanged),
            name: .modelHealthDidUpdate,
            object: nil,
        )
        dataSource.headerTitle = { [weak self] section in
            self?.header(section)
        }
        // The configuration's own list changes while this sheet is open —
        // through Quick Setup — and the picker redraws from the new one
        // rather than from the list it opened with.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(preferencesChanged),
            name: .modelPickerPreferencesChanged,
            object: nil,
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(enabledModelsChanged),
            name: .enabledModelsChanged,
            object: nil,
        )
        regroup()
    }

    @objc private func tabChanged() {
        currentTab = tabSegment.selectedSegmentIndex
        ModelPickerPreferences.tab = currentTab
        regroup()
    }

    @objc private func preferencesChanged() {
        regroup()
    }

    @objc private func enabledModelsChanged() {
        reloadAccounts()
    }

    /// A test answered: the rows' marks, the key each row names and what
    /// "only working" hides all follow it.
    @objc private func healthChanged() {
        regroup(redraw: true)
    }

    /// Every enabled model, or one family of them, tested with each key that
    /// serves it. Built as the menu opens, so it counts today's list.
    private func testMenu() -> UIMenu {
        UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            guard let self else { return completion([]) }
            let targets = ModelHealthRun.targets(of: accounts)
            var actions: [UIMenuElement] = [UIAction(
                title: String(localized: "Test All (\(targets.count))"),
                attributes: targets.isEmpty || ModelHealthRun.isRunning ? .disabled : [],
            ) { [weak self] _ in
                guard let self else { return }
                ModelHealthRun.report(targets, from: self)
            }]
            actions += ModelFamily.grouped(targets) { $0.model }.map { group in
                UIAction(
                    title: "\(pickerFamilyTitle(group.family)) (\(group.items.count))",
                    attributes: ModelHealthRun.isRunning ? .disabled : [],
                ) { [weak self] _ in
                    guard let self else { return }
                    ModelHealthRun.report(group.items, from: self)
                }
            }
            completion(actions)
        }])
    }

    /// The enabled configurations again, after Quick Setup changed one: the
    /// rows, the groups and the flat list all follow the new list.
    private func reloadAccounts() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            guard let listed = try? await ApelinService.app.agentAccountList().accounts, !Task.isCancelled else { return }
            let accounts = EnabledModels.accounts(from: listed)
            let providers = Self.providerList(from: listed)
            guard let self, !Task.isCancelled else { return }
            self.accounts = accounts
            self.groups = ModelPickerGrouping.groups(of: accounts, title: \.title)
            self.providers = providers
            self.providerGroups = ModelPickerGrouping.groups(of: providers, title: \.title)
            self.allRows = pickerModelRows(indices: Array(accounts.indices), accounts: accounts, selected: self.selected)
            self.regroup()
        }
    }

    /// Quick Setup, pushed over the picker: the models each configuration
    /// offers, the ones it enables, and the tests that mark which of them
    /// work — from inside the conversation.
    private func showQuickSetup() {
        setupTask?.cancel()
        setupTask = Task { [weak self] in
            guard let listed = try? await ApelinService.app.agentAccountList().accounts, !Task.isCancelled else { return }
            guard let self, !Task.isCancelled else { return }
            let accounts = listed.filter(\.signedIn)
            guard !accounts.isEmpty else {
                navigationController?.pushViewController(ModelProvidersController(), animated: true)
                return
            }
            let page = ChatModelQuickSetupController(accounts: accounts)
            page.onPickModel = { [weak self] selection in
                self?.finish(with: selection)
            }
            navigationController?.pushViewController(page, animated: true)
        }
    }

    /// Every model across every configuration, listed once, in one section
    /// per family and by name inside it. The rows themselves were built with
    /// the sheet; typing and hiding what failed only narrow them, so a
    /// keystroke costs a filter rather than a pass over the catalog.
    private func buildFlatList() -> [(Section, [PickerRow])] {
        var rows = pickerWorkingRows(allRows, accounts: accounts)
        if !query.isEmpty {
            rows = rows.filter { $0.modelName?.localizedStandardContains(query) ?? false }
        }
        guard !rows.isEmpty else {
            return allRows.isEmpty ? [(.noResults, [.noModels])] : [(.noResults, [.empty])]
        }
        rows.sort { ($0.modelName ?? "").localizedStandardCompare($1.modelName ?? "") == .orderedAscending }
        return ModelFamily.grouped(rows) { $0.modelName ?? "" }
            .map { (.family($0.family), $0.items) }
    }

    func updateSearchResults(for searchController: UISearchController) {
        let text = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespaces)
        guard text != query else { return }
        query = text
        regroup()
    }

    private func header(_ section: Section) -> String? {
        switch section {
        case .configurations: nil
        case .current: currentGroup?.title
        case let .matches(index): providers[index].title
        case let .family(family): pickerFamilyTitle(family)
        case .noResults: nil
        }
    }

    /// The models of the configuration the composer sends with now, as its
    /// own page: one row per model, the keys behind a shared one opening
    /// their list, narrowed by the typed query like the other pages.
    private func buildCurrentList() -> [(Section, [PickerRow])] {
        guard let group = currentGroup else { return [(.noResults, [.noModels])] }
        var rows = pickerWorkingRows(
            pickerModelRows(indices: group.indices, accounts: accounts, selected: selected),
            accounts: accounts,
        )
        if !query.isEmpty {
            rows = rows.filter { row in
                guard let name = row.modelName else { return true }
                return name.localizedStandardContains(query)
            }
        }
        return [rows.isEmpty ? (.noResults, [.empty]) : (.current, rows)]
    }

    /// The configurations themselves, and — while a query is typed — the
    /// models of each one it matches, over the Providers tab's own list: a
    /// configuration with nothing switched on is listed too, and its page
    /// offers the whole catalogue.
    private func buildGroups() -> [(Section, [PickerRow])] {
        guard !query.isEmpty else {
            let rows = providerGroups.enumerated().map { groupIndex, group -> PickerRow in
                let first = providers[group.indices[0]]
                let title = group.title
                let detail: String? = group.indices.count > 1
                    ? String(localized: "\(group.indices.count) configurations")
                    : providerDetail(for: first)
                return .configuration(groupIndex, title, group.provider, detail)
            }
            return [(.configurations, rows.isEmpty ? [.noModels] : rows)]
        }
        let matched = providers.indices.compactMap { index -> (Section, [PickerRow])? in
            let account = providers[index]
            let models = pickerModels(account).filter { $0.localizedStandardContains(query) }
            guard !models.isEmpty else { return nil }
            let rows = models.map { model in
                PickerRow.model(index, model, nil, pickerHolds(model, account, selected))
            }
            return (.matches(index), rows)
        }
        return matched.isEmpty ? [(.noResults, [.empty])] : matched
    }

    /// The line under a provider's title on the Providers tab: the address its
    /// requests go to, or the word that nothing of it is switched on yet —
    /// its own page is where that is done, from the whole catalogue.
    private func providerDetail(for account: AgentAccount) -> String? {
        guard account.models?.isEmpty != false else { return pickerDetail(for: account) }
        return String(localized: "No Models Enabled")
    }

    /// The rows shown now: the configuration in use's models (tab 1), the
    /// configurations (tab 2), or every model (tab 3).
    private func regroup(redraw: Bool = false) {
        switch currentTab {
        case 0: sections = accounts.isEmpty ? [(.noResults, [.noModels])] : buildCurrentList()
        case 2: sections = accounts.isEmpty ? [(.noResults, [.noModels])] : buildFlatList()
        default: sections = buildGroups()
        }
        let drawn = redraw ? Set(sections.flatMap { $0.1.map(\.id) }) : []
        dataSource.update(sections, changedItems: drawn, animatingDifferences: redraw ? false : nil)
    }

    /// The configurations a section's rows index into: the Providers tab lists
    /// its own, which keeps a configuration with nothing switched on; every
    /// other section counts the configurations the composer can send with.
    private func list(for section: Section) -> [AgentAccount] {
        switch section {
        case .matches: providers
        default: accounts
        }
    }

    // MARK: - Table

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let list = served(at: indexPath)
        switch dataSource.value(at: indexPath) {
        case let .configuration(groupIndex, _, _, _):
            let indices = providerGroups[groupIndex].indices
            let page = ChatModelListController(
                accounts: providers,
                indices: indices,
                groupTitle: providerGroups[groupIndex].title,
                selected: selected,
                onPick: { [weak self] account, model in
                    guard let self else { return }
                    pick(model, in: account)
                },
            )
            navigationController?.pushViewController(page, animated: true)
        case let .model(index, model, _, _):
            pick(model, in: list[index])
        case let .modelKeys(model, servers, _, _):
            pickPreferred(model, servers: servers, in: list)
        default:
            break
        }
    }

    /// Test one model with the key saved in its configuration — the key the
    /// row says will send it. The button is an accessory view, so the row's
    /// own tap is still free to pick the model.
    @objc private func testModel(_ sender: UIButton) {
        let indexPath = probeIndexPath(sender.tag)
        guard let row = dataSource.value(at: indexPath), let model = row.modelName else { return }
        let list = served(at: indexPath)
        switch row {
        case let .model(index, _, _, _):
            probe(model, in: list[index], from: sender)
        case let .modelKeys(_, servers, _, _):
            guard let chosen = ModelChoice.preferred(among: servers, accounts: list, current: selected, state: { account in
                pickerState(model: model, account: account)
            }) else { return }
            probe(model, in: list[chosen], from: sender)
        default:
            break
        }
    }

    /// Which key sends a model several of them serve: the list, where each
    /// is named and can be tested on its own.
    @objc private func chooseKey(_ sender: UIButton) {
        let indexPath = probeIndexPath(sender.tag)
        guard case let .modelKeys(model, servers, _, _) = dataSource.value(at: indexPath) else { return }
        let page = ChatModelKeyController(
            accounts: served(at: indexPath),
            indices: servers,
            model: model,
            selected: selected,
            onPick: { [weak self] account, model in
                self?.pick(model, in: account)
            },
        )
        navigationController?.pushViewController(page, animated: true)
    }

    private func probe(_ model: String, in account: AgentAccount, from sender: UIButton) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            await ModelProbe.run(account: account, model: model, from: self)
            applyModelProbeState(to: sender, model: model)
        }
    }

    /// The model with the key that works: the row names a model once, and
    /// tapping it sends the model with the configuration whose key answered
    /// last — a failed key is the last one tried.
    private func pickPreferred(_ model: String, servers: [Int], in served: [AgentAccount]) {
        guard let index = ModelChoice.preferred(among: servers, accounts: served, current: selected, state: { account in
            pickerState(model: model, account: account)
        }) else { return }
        pick(model, in: served[index])
    }

    /// The reader's model: the composer sends with it from now on, and the
    /// sheet closes over the message it was opened from.
    private func pick(_ model: String, in account: AgentAccount) {
        finish(with: ChatController.selection(of: model, in: account))
    }

    private func finish(with choice: ComposerModelSelection) {
        selected = choice
        onPickModel?(choice)
        ComposerModelSelection.current = choice
        navigationController?.dismiss(animated: !UIAccessibility.isReduceMotionEnabled)
    }
}

/// One configuration's models, pushed over the picker: they are the models
/// the configuration enables, with the composer's own marked. The search
/// belongs to the page behind, which already reaches every configuration.
private final class ChatModelListController: TableController {
    private var accounts: [AgentAccount]
    private let indices: [Int]
    /// What the picker's row this page was pushed from is called: the shared
    /// Base URL when the group holds several configurations.
    private let groupTitle: String
    private let selected: ComposerModelSelection?
    private let onPick: (AgentAccount, String) -> Void
    /// The models the page's configurations offer but have not been enabled,
    /// loaded after the page opens so a tap is not held up by the catalogue
    /// request: they are listed dimmed under the enabled ones.
    private var dormant: [(Int, String)] = []
    /// The configurations' full catalogue, kept from the request that found
    /// the dimmed rows: a model tapped there is sent with the account as its
    /// catalog reads it, not with the enabled view that left it out.
    private var catalogue: [AgentAccount] = []
    private var catalogueTask: Task<Void, Never>?
    /// FORK-PERSONALISATION: multi-select+save
    /// Tracks which models are currently selected for enabling. When nil,
    /// the page is in immediate-use mode; when set, it's in multi-select mode.
    private var selectedForSaving: Set<String>?
    private var customModels: Set<String> = []
    private var hiddenModels: Set<String> = []
    /// The last family on the page, which carries the footer.
    private var lastFamily: String?

    private lazy var dataSource = TableDataSource<String, String, PickerRow>(
        tableView: tableView,
        identifier: { $0.id },
    ) { [weak self] _, indexPath, row in
        guard let self else { return pickerCell(row) }
        // FORK-PERSONALISATION: multi-select+save — while the page is in
        // multi-select mode a row shows a checkmark instead of the test and
        // key buttons, so a tap toggles the model rather than probing it. A
        // cell's accessory view wins over its accessory type, so the buttons
        // have to be left out for the tick to be drawn at all.
        let selection = self.selectedForSaving
        let cell = pickerCell(
            row,
            accounts: selection == nil ? self.accounts : nil,
            selected: self.selected,
            tag: probeTag(indexPath),
            target: self,
            probeAction: selection == nil ? #selector(self.testModel(_:)) : nil,
            keysAction: selection == nil ? #selector(self.chooseKey(_:)) : nil,
        )
        if let selection, let model = row.modelName {
            let chosen = selection.contains(model)
            cell.accessoryType = chosen ? .checkmark : .none
            cell.accessibilityTraits = chosen ? [.button, .selected] : [.button]
        }
        return cell
    }

    init(
        accounts: [AgentAccount],
        indices: [Int],
        groupTitle: String,
        selected: ComposerModelSelection?,
        onPick: @escaping (AgentAccount, String) -> Void,
    ) {
        self.accounts = accounts
        self.indices = indices
        self.groupTitle = groupTitle
        self.selected = selected
        self.onPick = onPick
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = indices.count == 1
            ? accounts[indices[0]].title
            : groupTitle

        // FORK-PERSONALISATION: multi-select+save — navigation bar buttons
        if indices.count == 1, let account = accounts.indices.contains(indices[0]) ? accounts[indices[0]] : nil, account.isAPIKeyAccount {
            let editButton = UIBarButtonItem(title: String(localized: "Edit"), primaryAction: UIAction { [weak self] _ in
                self?.toggleEditMode()
            })
            let addButton = UIBarButtonItem(
                image: UIImage(systemName: "plus"),
                primaryAction: UIAction { [weak self] _ in self?.addCustomModel() }
            )
            addButton.accessibilityLabel = String(localized: "Add Custom Model")
            navigationItem.rightBarButtonItems = [addButton, editButton]
        }

        dataSource.headerTitle = { pickerFamilyTitle($0) }
        dataSource.footerTitle = { [weak self] family in
            guard let self, family == self.lastFamily, !self.dormant.isEmpty else { return nil }
            return String(localized: "A dimmed model is offered here but not switched on. Tap it to switch it on and use it.")
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(healthChanged),
            name: .modelHealthDidUpdate,
            object: nil,
        )
        rewrite()
        loadCatalogue()
    }

    @objc private func healthChanged() {
        rewrite(redraw: true)
    }

    deinit {
        catalogueTask?.cancel()
    }

    /// The configurations' whole catalogue, so this page lists every model the
    /// way Settings' Enable Models page does: the ones switched on first, then
    /// the ones this provider offers and the reader has not enabled, dimmed.
    private func loadCatalogue() {
        catalogueTask?.cancel()
        let indices = self.indices
        let accounts = self.accounts
        catalogueTask = Task { [weak self] in
            guard let listed = try? await ApelinService.app.agentAccountList().accounts,
                  !Task.isCancelled
            else { return }
            let rows = pickerDormantRows(indices: indices, accounts: accounts, listed: listed)
            guard !Task.isCancelled, let self, !Task.isCancelled else { return }
            self.catalogue = listed
            self.dormant = rows
            self.rewrite()
        }
    }

    /// Every model across the selected configurations, each named once: a
    /// model one configuration serves is picked here, and one several of
    /// them serve is still one row, sent with a key that works unless the
    /// key button opens the list. A model the configuration offers without
    /// it being switched on is drawn dimmed under the others.
    private func rewrite(redraw: Bool = false) {
        var rows = pickerModelRows(indices: indices, accounts: accounts, selected: selected)
        rows += dormant.map { .dormantModel($0.0, $0.1, String(localized: "Not Enabled")) }
        let groups = ModelFamily.grouped(rows) { $0.modelName ?? "" }
        lastFamily = groups.last?.family
        let drawn = redraw ? Set(rows.map(\.id)) : []
        dataSource.update(
            groups.map { ($0.family, $0.items) },
            changedItems: drawn,
            animatingDifferences: redraw ? false : nil,
        )
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        // FORK-PERSONALISATION: multi-select+save — handle multi-select mode
        if selectedForSaving != nil {
            // In edit mode: toggle model selection
            guard let model = dataSource.value(at: indexPath)?.modelName else { return }
            if selectedForSaving!.contains(model) {
                selectedForSaving!.remove(model)
            } else {
                selectedForSaving!.insert(model)
            }
            rewrite(redraw: true)
            return
        }

        // Not in edit mode: original immediate-use behavior
        switch dataSource.value(at: indexPath) {
        case let .model(accountIndex, model, _, _):
            onPick(accounts[accountIndex], model)
        case let .dormantModel(accountIndex, model, _):
            // Switching it on first, so it stays in the lists after this page
            // closes: the tap both enables the model and sends with it.
            let account = accounts[accountIndex]
            EnabledModels.enable(model, for: account)
            // Sent with the configuration as its catalogue reads it, so the
            // composer keeps the effort and tier this model was offered with;
            // the page's own account is the enabled view, which left it out.
            let full = catalogue.first { $0.id == account.id } ?? account
            onPick(full, model)
        case let .modelKeys(model, list, _, _):
            guard let chosen = ModelChoice.preferred(among: list, accounts: accounts, current: selected, state: { account in
                pickerState(model: model, account: account)
            }) else { return }
            onPick(accounts[chosen], model)
        default:
            break
        }
    }

    @objc private func testModel(_ sender: UIButton) {
        let indexPath = probeIndexPath(sender.tag)
        guard let row = dataSource.value(at: indexPath), let model = row.modelName else { return }
        switch row {
        case let .model(index, _, _, _):
            probe(model, in: accounts[index], from: sender)
        case let .modelKeys(_, list, _, _):
            guard let chosen = ModelChoice.preferred(among: list, accounts: accounts, current: selected, state: { account in
                pickerState(model: model, account: account)
            }) else { return }
            probe(model, in: accounts[chosen], from: sender)
        default:
            break
        }
    }

    @objc private func chooseKey(_ sender: UIButton) {
        let indexPath = probeIndexPath(sender.tag)
        guard case let .modelKeys(model, list, _, _) = dataSource.value(at: indexPath) else { return }
        let page = ChatModelKeyController(
            accounts: accounts,
            indices: list,
            model: model,
            selected: selected,
            onPick: onPick,
        )
        navigationController?.pushViewController(page, animated: true)
    }

    private func probe(_ model: String, in account: AgentAccount, from sender: UIButton) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            await ModelProbe.run(account: account, model: model, from: self)
            applyModelProbeState(to: sender, model: model)
        }
    }

    // FORK-PERSONALISATION: multi-select+save — helper methods

    /// Toggles between immediate-use mode and multi-select mode
    private func toggleEditMode() {
        guard indices.count == 1, let accountIndex = indices.first, accounts.indices.contains(accountIndex) else { return }
        let account = accounts[accountIndex]

        if selectedForSaving == nil {
            // Enter edit mode: start with currently enabled models
            let enabled = EnabledModels.ids(for: account)
            selectedForSaving = enabled
            customModels = Set(EnabledModels.customIDs(for: account))
            hiddenModels = EnabledModels.hiddenIDs(for: account)

            // Update navigation bar
            let cancelButton = UIBarButtonItem(title: String(localized: "Cancel"), primaryAction: UIAction { [weak self] _ in
                self?.cancelEditMode()
            })
            let saveButton = UIBarButtonItem(title: String(localized: "Save"), primaryAction: UIAction { [weak self] _ in
                self?.saveSelection()
            })
            let addButton = UIBarButtonItem(
                image: UIImage(systemName: "plus"),
                primaryAction: UIAction { [weak self] _ in self?.addCustomModel() }
            )
            addButton.accessibilityLabel = String(localized: "Add Custom Model")
            navigationItem.leftBarButtonItem = cancelButton
            navigationItem.rightBarButtonItems = [saveButton, addButton]
        } else {
            // Exit edit mode (without saving)
            cancelEditMode()
        }

        rewrite(redraw: true)
    }

    /// Exits edit mode without saving
    private func cancelEditMode() {
        selectedForSaving = nil
        customModels.removeAll()
        hiddenModels.removeAll()

        // Restore original navigation bar
        guard indices.count == 1, let account = accounts.indices.contains(indices[0]) ? accounts[indices[0]] : nil, account.isAPIKeyAccount else { return }
        let editButton = UIBarButtonItem(title: String(localized: "Edit"), primaryAction: UIAction { [weak self] _ in
            self?.toggleEditMode()
        })
        let addButton = UIBarButtonItem(
            image: UIImage(systemName: "plus"),
            primaryAction: UIAction { [weak self] _ in self?.addCustomModel() }
        )
        addButton.accessibilityLabel = String(localized: "Add Custom Model")
        navigationItem.leftBarButtonItem = nil
        navigationItem.rightBarButtonItems = [addButton, editButton]

        rewrite(redraw: true)
    }

    /// Saves the selected models
    private func saveSelection() {
        guard let selection = selectedForSaving,
              indices.count == 1,
              let accountIndex = indices.first,
              accounts.indices.contains(accountIndex)
        else { return }

        let account = accounts[accountIndex]
        EnabledModels.save(selection, custom: customModels, hidden: hiddenModels, for: account)

        // Exit edit mode
        selectedForSaving = nil
        customModels.removeAll()
        hiddenModels.removeAll()

        // Show confirmation
        presentNotice(title: "Models Saved", message: "Your model selection has been saved.")

        // Restore navigation bar
        cancelEditMode()
        // The page this far lists what was switched on when it opened, and the
        // save changed exactly that.
        refreshAfterSave()
    }

    /// The page again after a save: what is switched on now comes from the
    /// same store Settings' Enable Models page writes, so a model just
    /// switched on stops being dimmed and one switched off takes its place.
    /// The catalogue itself did not change, so no request is made.
    private func refreshAfterSave() {
        guard indices.count == 1, let accountIndex = indices.first,
              accounts.indices.contains(accountIndex)
        else { return }
        let before = accounts[accountIndex]
        let view = EnabledModels.enabledView(of: before)
        let hidden = EnabledModels.hiddenIDs(for: view)
        let enabled = Set(view.models ?? [])
        let known = Set(pickerModels(before)).union(dormant.filter { $0.0 == accountIndex }.map { $0.1 })
        accounts[accountIndex] = view
        dormant = known.subtracting(enabled).subtracting(hidden).sorted().map { (accountIndex, $0) }
        rewrite()
    }

    /// Adds a custom model ID
    private func addCustomModel() {
        guard indices.count == 1, let accountIndex = indices.first, accounts.indices.contains(accountIndex) else { return }

        let alert = AlertInputViewController(
            title: "Add Custom Model",
            message: "Enter the model ID accepted by this provider.",
            placeholder: "Model ID",
            text: "",
            doneButtonText: "Add"
        ) { [weak self] value in
            guard let self else { return }
            let id = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, id.count <= 256, !id.contains(where: \.isWhitespace) else {
                self.presentNotice(
                    title: "Invalid Model ID",
                    message: String(localized: "Enter a model ID without spaces or line breaks.")
                )
                return
            }

            // If in edit mode, add to selection and custom set
            if self.selectedForSaving != nil {
                self.customModels.insert(id)
                self.hiddenModels.remove(id)
                self.selectedForSaving?.insert(id)

                // Add to dormant list if not already present
                let accountIndex = self.indices[0]
                if !self.dormant.contains(where: { $0.1 == id }) {
                    self.dormant.append((accountIndex, id))
                }
            } else {
                // Not in edit mode: enable it immediately and use it
                let account = self.accounts[accountIndex]
                EnabledModels.enable(id, for: account)
                self.onPick(account, id)
            }

            self.rewrite()
        }
        present(alert, animated: true)
    }
}

/// The configurations that can serve one model, pushed over its page: a
/// reader with several keys on one Base URL picks which one sends, and the
/// model is still named once. Each key is named the way Settings names it —
/// never a secret — with the address under it.
private final class ChatModelKeyController: TableController {
    private let accounts: [AgentAccount]
    private let indices: [Int]
    private let model: String
    private let selected: ComposerModelSelection?
    private let onPick: (AgentAccount, String) -> Void

    private lazy var dataSource = TableDataSource<Int, String, PickerRow>(
        tableView: tableView,
        identifier: { $0.id },
    ) { [weak self] _, indexPath, row in
        guard let self else { return pickerCell(row) }
        let cell = pickerCell(
            row,
            accounts: self.accounts,
            selected: self.selected,
            tag: probeTag(indexPath),
        )
        // The test button probes this page's model with the key the row
        // names, so it is added here rather than by the shared row builder.
        if case let .key(index, _, _, picked) = row {
            let account = self.accounts[index]
            configureModelProbeButton(
                in: cell,
                retryKey: ModelProbe.retryKey(account: account, model: self.model),
                model: self.model,
                selected: picked,
                tag: probeTag(indexPath),
                target: self,
                action: #selector(self.testModel(_:)),
            )
        }
        return cell
    }

    init(
        accounts: [AgentAccount],
        indices: [Int],
        model: String,
        selected: ComposerModelSelection?,
        onPick: @escaping (AgentAccount, String) -> Void,
    ) {
        self.accounts = accounts
        self.indices = indices
        self.model = model
        self.selected = selected
        self.onPick = onPick
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = model
        let names = pickerKeyLabels(indices, accounts)
        let rows: [PickerRow] = indices.enumerated().map { position, index in
            let account = accounts[index]
            return .key(
                index,
                names[position],
                pickerKeyDetail(for: account),
                pickerHolds(model, account, selected),
            )
        }
        dataSource.update([(0, rows)])
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(healthChanged),
            name: .modelHealthDidUpdate,
            object: nil,
        )
    }

    @objc private func healthChanged() {
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard case let .key(accountIndex, _, _, _) = dataSource.value(at: indexPath) else { return }
        onPick(accounts[accountIndex], model)
    }

    @objc private func testModel(_ sender: UIButton) {
        let indexPath = probeIndexPath(sender.tag)
        guard case let .key(index, _, _, _) = dataSource.value(at: indexPath) else { return }
        let account = accounts[index]
        let model = self.model
        Task { @MainActor [weak self] in
            guard let self else { return }
            await ModelProbe.run(account: account, model: model, from: self)
            applyModelProbeState(to: sender, model: model)
        }
    }
}
