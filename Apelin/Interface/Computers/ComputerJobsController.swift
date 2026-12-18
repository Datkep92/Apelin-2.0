import UIKit

/// The computer's CLI jobs: what runs, what it is doing, and what it answered.
///
/// FORK-PERSONALISATION: computer jobs in the sidebar (owner, 2026-12-18)
final class ComputerJobsController: TableController {
    private let store = ComputerJobs.shared

    init() {
        super.init(style: .insetGrouped)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Computer Jobs")
        navigationItem.backButtonDisplayMode = .minimal
        let reload = UIBarButtonItem(
            image: UIImage(systemName: "arrow.clockwise"),
            style: .plain,
            target: self,
            action: #selector(refresh),
        )
        reload.accessibilityLabel = String(localized: "Refresh Status")
        let agent = UIBarButtonItem(
            image: UIImage(systemName: "square.and.pencil"),
            style: .plain,
            target: self,
            action: #selector(openAgent),
        )
        agent.accessibilityLabel = String(localized: "Computer Agent")
        navigationItem.rightBarButtonItems = [reload, agent]
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(changed),
            name: .computerJobsDidChange,
            object: nil,
        )
        refresh()
    }

    @objc private func refresh() {
        Task { @MainActor in await store.refresh() }
    }

    @objc private func openAgent() {
        navigationController?.pushViewController(ComputerAgentController(), animated: true)
    }

    @objc private func changed() {
        tableView.reloadData()
    }

    override func numberOfSections(in _: UITableView) -> Int { 1 }

    override func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { store.jobs.count }

    override func tableView(_: UITableView, titleForFooterInSection _: Int) -> String? {
        switch store.problem {
        case .offline: String(localized: "The computer is not connected. Open the companion on it.")
        case .unreadable: String(localized: "Could not read the jobs. Update the job script on the computer.")
        case nil: store.jobs.isEmpty ? String(localized: "No jobs yet.") : nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "job")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "job")
        let job = store.jobs[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        content.text = job.title
        content.textProperties.numberOfLines = 2
        var detail = [job.stateName, job.cli, job.model].filter { !$0.isEmpty }.joined(separator: " · ")
        if !job.activity.isEmpty { detail += "\n" + job.activity }
        content.secondaryText = detail
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 3
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        navigationController?.pushViewController(
            ComputerJobController(id: store.jobs[indexPath.row].id),
            animated: true,
        )
    }
}

/// One job: its task, where it stands, and the CLI's answer.
final class ComputerJobController: UIViewController {
    private let store = ComputerJobs.shared
    private let id: String
    private let output = UITextView()

    init(id: String) {
        self.id = id
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init(id:)")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        output.isEditable = false
        output.font = .preferredFont(forTextStyle: .body)
        output.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        output.alwaysBounceVertical = true
        output.frame = view.bounds
        output.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(output)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(changed),
            name: .computerJobsDidChange,
            object: nil,
        )
        changed()
    }

    @objc private func changed() {
        guard let job = store.jobs.first(where: { $0.id == id }) else {
            navigationItem.rightBarButtonItem = nil
            return
        }
        title = job.stateName
        let parts = [
            job.title,
            [job.cli, job.model, job.id].filter { !$0.isEmpty }.joined(separator: " · "),
            job.activity,
            job.error,
            job.answer,
        ]
        let text = parts.filter { !$0.isEmpty }.joined(separator: "\n\n")
        if output.text != text { output.text = text }
        navigationItem.rightBarButtonItem = job.isActive
            ? UIBarButtonItem(title: String(localized: "Stop"), style: .plain, target: self, action: #selector(stopJob))
            : nil
    }

    @objc private func stopJob() {
        navigationItem.rightBarButtonItem?.isEnabled = false
        Task { @MainActor in await store.stopJob(id) }
    }
}
