import AlertController
import ApelinProtocol
import UIKit

/// Saves one provider's enabled models only when the user confirms.
final class ModelActivationController: TableController, UISearchResultsUpdating {
    private let account: AgentAccount
    private var selected: Set<String>
    private var shown: [String]
    private var models: [String]
    private var custom: Set<String>
    private var hidden: Set<String>
    private var loader: Task<Void, Never>?
    private var discoveryFailed = false
    /// A "Check Selected" run is going: the menu's own item is off until it
    /// finishes.
    private var checkingSelected = false
    private var saving = false
    private var verification: TaskHandle?
    private let search = UISearchController(searchResultsController: nil)
    /// Where a model picked here goes. The chat supplies one so the choice
    /// lands in that conversation; Settings, sign-in and onboarding leave it
    /// nil and keep setting the reader's default.
    private let onUseModel: ((ComposerModelSelection) -> Void)?

    init(account: AgentAccount, onUseModel: ((ComposerModelSelection) -> Void)? = nil) {
        self.account = account
        self.onUseModel = onUseModel
        let available = account.models ?? []
        let enabled = EnabledModels.ids(for: account)
        custom = Set(EnabledModels.customIDs(for: account))
        hidden = account.isAPIKeyAccount ? EnabledModels.hiddenIDs(for: account) : []
        selected = account.isAPIKeyAccount ? enabled.subtracting(hidden) : enabled.intersection(available)
        models = account.isAPIKeyAccount
            ? Array(Set(available).union(custom).union(selected).subtracting(hidden)).sorted()
            : available
        shown = models
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init(account:)")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Enable Models")
        navigationItem.largeTitleDisplayMode = .never
        let menu = usesAPIKey && probesModels
            ? UIMenu(children: [UIAction(title: String(localized: "Save Without Verification")) { [weak self] _ in
                self?.save(verify: false)
            }])
            : nil
        let save = UIBarButtonItem(
            title: String(localized: "Save"),
            primaryAction: UIAction { [weak self] _ in self?.save() },
            menu: menu,
        )
        // FORK-PERSONALISATION: model-page-bar-overflow
        // Save, + and "…" are what a 375-point iPhone's bar holds. "Use
        // Selected" and "Check Selected" sat beside them as their own text
        // buttons, and the bar drew them on top of one another with Save and
        // + off the screen — the + the footer tells the reader to tap was not
        // reachable at all. They are in the "…" menu now.
        let add = UIBarButtonItem(
            image: UIImage(systemName: "plus"),
            primaryAction: UIAction { [weak self] _ in self?.addCustomModel() },
        )
        add.accessibilityLabel = String(localized: "Add Custom Model")
        navigationItem.rightBarButtonItems = usesAPIKey ? [save, add, moreButton] : [save, moreButton]
        navigationItem.leftBarButtonItem = selectAllButton
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = String(localized: "Search Models")
        search.searchBar.autocapitalizationType = .none
        navigationItem.searchController = search
        definesPresentationContext = true
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "model")
        updateRows()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(modelHealthDidUpdate(_:)),
            name: .modelHealthDidUpdate,
            object: nil,
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(modelHealthCheckDidFinish(_:)),
            name: .modelHealthCheckDidFinish,
            object: nil,
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private struct ModelRow: Equatable {
        let id: String
        let selected: Bool
    }

    private lazy var dataSource = TableDataSource<Int, String, ModelRow>(
        tableView: tableView,
        identifier: { $0.id },
    ) { [weak self] table, indexPath, row in
        self?.cell(in: table, at: indexPath, row: row)
    }

    private lazy var selectAllButton: UIBarButtonItem = {
        UIBarButtonItem(
            image: UIImage(systemName: "checkmark.circle"),
            menu: UIMenu(children: [
                UIAction(title: String(localized: "Select All"), image: UIImage(systemName: "checkmark.circle")) { [weak self] _ in
                    self?.selectAll()
                },
                UIAction(title: String(localized: "Deselect All"), image: UIImage(systemName: "circle")) { [weak self] _ in
                    self?.deselectAll()
                },
            ]),
        ).then {
            $0.accessibilityLabel = String(localized: "Select or Deselect All")
        }
    }()

    /// The bar's own overflow: a control whose title is a picture needs a
    /// name, and a menu attached to it is opened by a tap on it.
    private lazy var moreButton: UIBarButtonItem = {
        let button = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: nil)
        button.accessibilityLabel = String(localized: "More")
        return button
    }()

    /// What the "…" menu holds: the models the checked rows can be used with,
    /// as a section of its own so picking one is still two taps, and the
    /// health check over them, off while nothing is checked or a run is going.
    private func moreMenu() -> UIMenu {
        let choices = selected.sorted()
        var children: [UIMenuElement] = []
        if !choices.isEmpty {
            children.append(UIMenu(
                title: String(localized: "Use This Model"),
                options: .displayInline,
                children: choices.map { model in
                    UIAction(title: model) { [weak self] _ in self?.useSelectedModel(model) }
                },
            ))
        }
        children.append(UIAction(
            title: String(localized: "Check Selected"),
            image: UIImage(systemName: "bolt"),
            attributes: choices.isEmpty || checkingSelected ? .disabled : [],
        ) { [weak self] _ in self?.checkSelected() })
        return UIMenu(children: children)
    }

    private func updateRows() {
        dataSource.headerTitle = { [weak self] _ in
            self.map { $0.account.name ?? $0.account.account ?? $0.account.provider.displayName }
        }
        dataSource.footerTitle = { [weak self] _ in
            guard let self, self.discoveryFailed else {
                return String(localized: "Choose the models to show in the chat model picker. You can change this later in Model Providers.")
            }
            return String(localized: "This provider did not return a model list. Tap + to add a model ID yourself; your configuration is saved.")
        }
        dataSource.allowsEditing = usesAPIKey
        dataSource.update([(0, shown.map { ModelRow(id: $0, selected: selected.contains($0)) })], reconfigure: true)
        moreButton.menu = moreMenu()
    }

    /// Selects every shown model.
    private func selectAll() {
        for model in shown { selected.insert(model) }
        updateRows()
    }

    /// Deselects every shown model.
    private func deselectAll() {
        for model in shown { selected.remove(model) }
        updateRows()
    }

    private var usesAPIKey: Bool {
        account.isAPIKeyAccount
    }

    /// Whether apelin-agent probes a model before enabling it. A typed key is
    /// probed one model at a time, except for the two providers that keep
    /// their own keys and endpoints — an OpenAI-compatible one and an
    /// Anthropic API key — where what a catalog lists and what the endpoint
    /// serves drift apart too often (free tiers, relays, a key let into a few
    /// models only) to hold a save back over a failed request.
    private var probesModels: Bool {
        account.provider == .githubCopilot
            || (usesAPIKey && account.provider != .openAICompatible && account.provider != .anthropic)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard usesAPIKey, loader == nil else { return }
        dataSource.beginLoad()
        loader = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await ProviderProgress.run(title: "Fetching Models", from: self) {
                    try await ApelinService.app.agentModelList(
                        provider: self.account.provider,
                        profileID: self.account.profileID,
                    )
                }
                discoveryFailed = response.discoveryFailed
                models = Array(Set(response.models).union(custom).union(selected).subtracting(hidden)).sorted()
                updateSearchResults(for: search)
            } catch {
                presentNotice(title: "Unable to Fetch Models", message: error.readableMessage)
            }
        }
    }

    func updateSearchResults(for searchController: UISearchController) {
        let query = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        shown = models.filter { query.isEmpty || $0.localizedStandardContains(query) }
        updateRows()
    }

    private func cell(in tableView: UITableView, at indexPath: IndexPath, row: ModelRow) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "model", for: indexPath)
        let model = row.id
        var content = cell.defaultContentConfiguration()
        content.text = model
        content.textProperties.numberOfLines = 0
        cell.contentConfiguration = content
        configureModelProbeButton(
            in: cell,
            retryKey: ModelProbe.retryKey(account: account, model: model),
            model: model,
            selected: row.selected,
            tag: probeTag(indexPath),
            target: self,
            action: #selector(testModel(_:)),
        )
        cell.accessibilityTraits = row.selected ? [.button, .selected] : [.button]
        return cell
    }

    /// Test the model with the key this configuration saved. The cell's own
    /// tap still toggles whether the model is enabled.
    @objc private func testModel(_ sender: UIButton) {
        guard let model = dataSource.itemIdentifier(for: probeIndexPath(sender.tag)) else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await ModelProbe.run(account: self.account, model: model, from: self)
            applyModelProbeState(to: sender, model: model)
        }
    }

    /// Repaint the test buttons when a probe result lands. The data source
    /// reads `ModelHealth` for each row, so a reload draws the new verdict.
    @objc private func modelHealthDidUpdate(_ notification: Notification) {
        tableView.reloadData()
    }

    /// Repaint the whole list when a "Check Selected" run finishes, so the
    /// "Check" button and every test button show their final verdict.
    @objc private func modelHealthCheckDidFinish(_ notification: Notification) {
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !saving, let model = dataSource.itemIdentifier(for: indexPath) else { return }
        if !selected.insert(model).inserted {
            selected.remove(model)
        }
        updateRows()
    }

    override func tableView(
        _: UITableView,
        contextMenuConfigurationForRowAt indexPath: IndexPath,
        point _: CGPoint,
    ) -> UIContextMenuConfiguration? {
        guard !saving,
              let model = dataSource.itemIdentifier(for: indexPath),
              selected.contains(model)
        else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self else { return nil }
            let use = UIAction(
                title: String(localized: "Use This Model"),
                image: UIImage(systemName: "checkmark.circle.fill"),
            ) { [weak self] _ in
                self?.useModel(model)
            }
            return UIMenu(children: [use])
        }
    }

    /// Sends `model` to the chat that opened this page, or sets the reader's
    /// default when it came from Settings, sign-in or onboarding.
    private func useModel(_ model: String) {
        let selection = ChatController.selection(of: model, in: account)
        if let onUseModel {
            onUseModel(selection)
        } else {
            ComposerModelSelection.current = selection
        }
        let message = String(localized: "Model set to: \(model)")
        presentNotice(title: "Model Selected", message: message)
    }

    /// The reader picks the model from the menu; the checked list is saved
    /// with it so the choice stays enabled.
    private func useSelectedModel(_ model: String) {
        guard selected.contains(model) else { return }
        useModel(model)
        EnabledModels.save(selected, custom: custom, hidden: hidden, for: account)
    }

    /// Probes every selected model with this configuration's saved key, one
    /// after another, so the reader sees which of the models they turned on
    /// actually answer. Only the models of this account are probed, and the
    /// results are shared with the chat's model picker.
    private func checkSelected() {
        guard !selected.isEmpty, account.baseURL != nil else { return }
        checkingSelected = true
        moreButton.menu = moreMenu()
        let models = Array(selected)
        ModelHealth.shared.runHealthCheck(
            accounts: [account],
            models: models,
            onProgress: { _, _, _ in },
            completion: { [weak self] in
                guard let self else { return }
                self.checkingSelected = false
                self.moreButton.menu = self.moreMenu()
                let failed = models.compactMap { model in
                    let key = ModelProbe.retryKey(account: self.account, model: model)
                    return ModelHealth.shared.state(for: key) == .unhealthy ? model : nil
                }
                if failed.isEmpty {
                    self.presentNotice(title: "Check Complete", message: "Every selected model answered.")
                } else {
                    self.presentNotice(
                        title: "Check Complete",
                        message: failed.joined(separator: ", ") + " did not answer. Check the key, endpoint and model ID."
                    )
                }
            },
        )
    }

    override func tableView(
        _: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath,
    ) -> UISwipeActionsConfiguration? {
        guard usesAPIKey, !saving, let model = dataSource.itemIdentifier(for: indexPath) else { return nil }
        let delete = UIContextualAction(
            style: .destructive,
            title: String(localized: "Delete"),
        ) { [weak self] _, _, completion in
            guard let self, !saving, let row = shown.firstIndex(of: model) else { completion(false); return }
            selected.remove(model)
            custom.remove(model)
            hidden.insert(model)
            models.removeAll { $0 == model }
            shown.remove(at: row)
            completion(true)
            updateRows()
        }
        delete.image = UIImage(systemName: "trash")
        return UISwipeActionsConfiguration(actions: [delete])
    }

    private func addCustomModel() {
        let alert = AlertInputViewController(
            title: "Add Custom Model",
            message: "Enter the model ID accepted by this provider.",
            placeholder: "Model ID",
            text: "",
            doneButtonText: "Add",
        ) { [weak self] value in
            guard let self else { return }
            let id = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, id.count <= 256, !id.contains(where: \.isWhitespace) else {
                presentNotice(
                    title: "Invalid Model ID",
                    message: String(localized: "Enter a model ID without spaces or line breaks."),
                )
                return
            }
            custom.insert(id)
            hidden.remove(id)
            models = Array(Set(models + [id])).sorted()
            selected.insert(id)
            updateSearchResults(for: search)
        }
        present(alert, animated: true)
    }

    private func save(verify: Bool = true) {
        guard !saving else { return }
        // Nothing to probe: the save goes straight through, with no task and
        // no progress sheet claiming a check that would not run.
        guard verify ? probesModels : (account.provider == .githubCopilot),
              !selected.isEmpty
        else { finishSaving(); return }
        saving = true
        navigationController?.isModalInPresentation = true
        navigationItem.leftBarButtonItem?.isEnabled = false
        navigationItem.rightBarButtonItems?.forEach { $0.isEnabled = false }
        Task { [weak self] in
            guard let self else { return }
            defer {
                saving = false
                verification = nil
                navigationController?.isModalInPresentation = false
                navigationItem.leftBarButtonItem?.isEnabled = true
                navigationItem.rightBarButtonItems?.forEach { $0.isEnabled = true }
            }
            do {
                try await ProviderProgress.run(
                    title: usesAPIKey ? "Verifying Models" : "Enabling Models",
                    message: "Waiting for a response from each selected model…",
                    from: self,
                    cancel: { [weak self] in
                        if let handle = self?.verification {
                            try? await ApelinService.app.agentSignInCancel(taskID: handle.taskID)
                        }
                    },
                ) {
                    let handle = try await ApelinService.app.agentModelActivate(
                        provider: self.account.provider,
                        models: self.selected.sorted(),
                        profileID: self.account.profileID,
                    )
                    self.verification = handle
                    if Task.isCancelled {
                        try? await ApelinService.app.agentSignInCancel(taskID: handle.taskID)
                        throw CancellationError()
                    }
                    for try await event in ApelinService.app.events(of: handle) {
                        guard event.kind == TaskEvent.stateKind,
                              let state = event.payload?["state"]?.stringValue.flatMap(TaskState.init(rawValue:)),
                              state.isTerminal
                        else { continue }
                        if state == .cancelled {
                            throw CancellationError()
                        }
                        guard state == .succeeded else {
                            throw ApelinError(
                                .unavailable,
                                event.payload?["message"]?.stringValue
                                    ?? String(localized: "Model verification failed."),
                            )
                        }
                        return
                    }
                    throw ApelinError(.unavailable, String(localized: "Model verification did not finish."))
                }
                finishSaving()
            } catch {
                if !(error is CancellationError) {
                    presentNotice(title: "Unable to Verify Models", message: error.readableMessage)
                }
            }
        }
    }

    private func finishSaving() {
        EnabledModels.save(selected, custom: custom, hidden: hidden, for: account)
        dismiss(animated: true)
    }
}
