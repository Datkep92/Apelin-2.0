import UIKit

/// The conversations the computer keeps, newest first.
///
/// FORK-PERSONALISATION: every computer CLI from the phone (owner, 2026-12-18)
final class ComputerSessionsController: TableController {
    private var sessions: [ComputerCli.Session] = []
    private var status: String = String(localized: "Loading…")
    private let current: String?
    private let pick: (ComputerCli.Session) -> Void
    private let forgot: (String) -> Void

    init(current: String?, pick: @escaping (ComputerCli.Session) -> Void, forgot: @escaping (String) -> Void) {
        self.current = current
        self.pick = pick
        self.forgot = forgot
        super.init(style: .insetGrouped)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Conversations")
        load()
    }

    private func load() {
        Task { @MainActor in
            do {
                sessions = try await ComputerCli.sessions()
                status = sessions.isEmpty ? String(localized: "No conversations yet.") : ""
            } catch {
                status = error.readableMessage
            }
            tableView.reloadData()
        }
    }

    override func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { sessions.count }

    override func tableView(_: UITableView, titleForFooterInSection _: Int) -> String? {
        status.isEmpty ? nil : status
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "session")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "session")
        let session = sessions[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        content.text = session.title
        content.textProperties.numberOfLines = 2
        content.secondaryText = [session.cli, session.model, String(localized: "\(session.turns) turns")]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        content.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = content
        cell.accessoryType = session.id == current ? .checkmark : .none
        cell.accessibilityTraits = session.id == current ? [.button, .selected] : .button
        return cell
    }

    override func tableView(_: UITableView, didSelectRowAt indexPath: IndexPath) {
        pick(sessions[indexPath.row])
        navigationController?.popViewController(animated: true)
    }

    override func tableView(
        _: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath,
    ) -> UISwipeActionsConfiguration? {
        let session = sessions[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: String(localized: "Delete")) { [weak self] _, _, done in
            done(false)
            self?.confirmDelete(session)
        }
        return UISwipeActionsConfiguration(actions: [delete])
    }

    private func confirmDelete(_ session: ComputerCli.Session) {
        presentConfirmation(
            title: "Delete Conversation",
            message: "Changes not yet applied to the project are lost with it.",
            confirmTitle: "Delete",
            destructive: true,
        ) { [weak self] in
            guard let self else { return }
            Task { @MainActor in
                do {
                    try await ComputerCli.forget(session.id)
                    self.forgot(session.id)
                } catch {
                    self.presentNotice(title: "Delete Conversation", message: error.readableMessage)
                }
                self.load()
            }
        }
    }
}

/// One CLI's models, grouped by family, with what is known about each.
///
/// FORK-PERSONALISATION: every computer CLI from the phone (owner, 2026-12-18)
final class ComputerModelsController: TableController, UISearchResultsUpdating {
    private let tool: ComputerCli.Tool
    private let current: String
    private let pick: (String, _ paid: Bool) -> Void

    private var all: [ComputerCli.Model] = []
    private var sections: [(family: String, items: [ComputerCli.Model])] = []
    private var status: String = String(localized: "Loading…")
    private var onlyFree: Bool
    private var query = ""
    private var probing: Set<String> = []

    init(tool: ComputerCli.Tool, current: String, pick: @escaping (String, Bool) -> Void) {
        self.tool = tool
        self.current = current
        self.pick = pick
        onlyFree = tool.free
        super.init(style: .insetGrouped)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = tool.name
        let search = UISearchController(searchResultsController: nil)
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = String(localized: "Search Models")
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        updateBar()
        load()
    }

    private func updateBar() {
        var items = [UIBarButtonItem(
            image: UIImage(systemName: "keyboard"),
            style: .plain,
            target: self,
            action: #selector(typeName),
        )]
        items[0].accessibilityLabel = String(localized: "Type a Model Name")
        if tool.free {
            let filter = UIBarButtonItem(
                title: onlyFree ? String(localized: "Show All") : String(localized: "Free Only"),
                style: .plain,
                target: self,
                action: #selector(toggleFree),
            )
            items.append(filter)
        }
        navigationItem.rightBarButtonItems = items
    }

    private func load() {
        Task { @MainActor in
            do {
                all = try await ComputerCli.models(of: tool.name)
                status = ""
            } catch {
                status = error.readableMessage
            }
            rebuild()
        }
    }

    private func rebuild() {
        let shown = all.filter { model in
            (!onlyFree || model.free) && (query.isEmpty || model.id.localizedCaseInsensitiveContains(query))
        }
        sections = ModelFamily.grouped(shown) { $0.id }
        updateBar()
        tableView.reloadData()
    }

    @objc private func toggleFree() {
        onlyFree.toggle()
        rebuild()
    }

    @objc private func typeName() {
        presentTextInput(
            title: "Type a Model Name",
            message: "The name exactly as the CLI takes it.",
            placeholder: "provider/model",
            doneTitle: "Use",
        ) { [weak self] value in
            let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return }
            self?.choose(name, paid: !(self?.all.contains { $0.id == name && $0.free } ?? false))
        }
    }

    func updateSearchResults(for searchController: UISearchController) {
        query = searchController.searchBar.text ?? ""
        rebuild()
    }

    /// The first section is the CLI's own choice: the best free model, or its default.
    override func numberOfSections(in _: UITableView) -> Int { sections.count + 1 }

    override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : sections[section - 1].items.count
    }

    override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? nil : sections[section - 1].family
    }

    override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 && !status.isEmpty ? status : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "model")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "model")
        var content = UIListContentConfiguration.subtitleCell()
        var id = ""
        if indexPath.section == 0 {
            content.text = tool.free ? String(localized: "Automatic (free)") : String(localized: "CLI Default")
        } else {
            let model = sections[indexPath.section - 1].items[indexPath.row]
            id = model.id
            content.text = model.id
            var detail: [String] = []
            if tool.free { detail.append(model.free ? String(localized: "Free") : String(localized: "Paid")) }
            if probing.contains(model.id) {
                detail.append(String(localized: "Testing…"))
            } else if model.health == "ok" {
                detail.append("✓ " + String(localized: "Answers"))
            } else if model.health == "fail" {
                detail.append("✗ " + String(localized: "No answer"))
            }
            content.secondaryText = detail.joined(separator: " · ")
            content.secondaryTextProperties.color = .secondaryLabel
        }
        cell.contentConfiguration = content
        cell.accessoryType = id == current ? .checkmark : .none
        cell.accessibilityTraits = id == current ? [.button, .selected] : .button
        return cell
    }

    override func tableView(_: UITableView, didSelectRowAt indexPath: IndexPath) {
        if indexPath.section == 0 {
            choose("", paid: tool.paid)
        } else {
            let model = sections[indexPath.section - 1].items[indexPath.row]
            choose(model.id, paid: tool.paid || !model.free)
        }
    }

    override func tableView(
        _: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath,
    ) -> UISwipeActionsConfiguration? {
        guard indexPath.section > 0 else { return nil }
        let model = sections[indexPath.section - 1].items[indexPath.row]
        guard model.free else { return nil }
        let test = UIContextualAction(style: .normal, title: String(localized: "Test")) { [weak self] _, _, done in
            done(true)
            self?.probe(model.id)
        }
        return UISwipeActionsConfiguration(actions: [test])
    }

    private func probe(_ model: String) {
        guard probing.insert(model).inserted else { return }
        tableView.reloadData()
        Task { @MainActor in
            do {
                try await ComputerCli.probe(model, of: tool.name)
                all = try await ComputerCli.models(of: tool.name)
            } catch {
                presentNotice(title: "Test", message: error.readableMessage)
            }
            probing.remove(model)
            rebuild()
        }
    }

    /// A model that spends the account is chosen only on the reader's word.
    private func choose(_ model: String, paid: Bool) {
        let done = { [weak self] in
            guard let self else { return }
            pick(model, paid)
            navigationItem.searchController?.isActive = false
            navigationController?.popViewController(animated: true)
        }
        guard paid else { return done() }
        presentConfirmation(
            title: "Use a Paid Model",
            message: "Work sent with it is billed to the account signed in on the computer.",
            confirmTitle: "Use",
        ) { done() }
    }
}
