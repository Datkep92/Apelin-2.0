import ApelinCore
import ApelinProtocol
import CryptoKit
import UIKit

// FORK-PERSONALISATION: the IDE's diagnostics list (C2b) — run the project's
// check, list what it found, and open the file at the line a tapped item
// names. An item whose file has changed since the check ran is marked stale
// and is not pinned onto the newer content (owner, 2026-12-14).
final class DiagnosticsViewController: UIViewController {
    private let projectName: String
    private var items: [DiagnosticItem] = []
    /// The rows whose position was found stale when tapped.
    private var staleRows: Set<Int> = []
    private var loadTask: Task<Void, Never>?

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let emptyLabel = UILabel()

    init(projectName: String) {
        self.projectName = projectName
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Diagnostics")
        navigationItem.backButtonDisplayMode = .minimal
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .refresh,
            target: self,
            action: #selector(reload),
        )

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "diagnostic")
        view.addSubview(tableView)

        emptyLabel.textColor = .secondaryLabel
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            emptyLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
        ])

        load()
    }

    @objc private func reload() {
        load()
    }

    // MARK: - Load

    /// Resolves the project's identifier and runs its check. A workspace with
    /// no description has no diagnostics to give; the host answers what it can.
    private func load() {
        loadTask?.cancel()
        items = []
        staleRows = []
        tableView.reloadData()
        emptyLabel.text = String(localized: "Checking…")
        emptyLabel.isHidden = false
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let summaries = try await ProjectSummary.load()
                guard !Task.isCancelled else { return }
                guard let projectID = summaries.first(where: { $0.name == self.projectName })?.projectID else {
                    self.finishLoad(failure: String(localized: "This project has no identifier yet."))
                    return
                }
                let response = try await ApelinService.app.projectCheck(projectID: projectID)
                guard !Task.isCancelled else { return }
                self.items = DiagnosticItem.list(response.diagnostics)
                self.finishLoad()
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.finishLoad(failure: error.readableMessage)
            }
        }
    }

    private func finishLoad(failure: String? = nil) {
        tableView.reloadData()
        if let failure {
            emptyLabel.text = failure
            emptyLabel.isHidden = false
        } else if items.isEmpty {
            emptyLabel.text = String(localized: "No diagnostics.")
            emptyLabel.isHidden = false
        } else {
            emptyLabel.isHidden = true
        }
    }

    // MARK: - Opening

    private func projectRoot() -> String? {
        guard let folder = DataFolder.app.project(named: projectName),
              let path = CanonicalPath.resolve(folder.path)
        else { return nil }
        return path
    }

    /// The content hash of a project file now, in `sha256:<hex>` as the host
    /// writes it; nil when the file cannot be read.
    private func currentRevision(of relativePath: String) -> String? {
        guard let root = projectRoot() else { return nil }
        let url = URL(fileURLWithPath: root).appendingPathComponent(relativePath)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func open(_ item: DiagnosticItem, at row: Int) {
        guard let relative = item.projectRelativePath, let root = projectRoot() else {
            presentNotice(
                title: "No File for This Diagnostic",
                message: "The diagnostic names a location outside the project, so its file cannot be opened here.",
            )
            return
        }
        if item.staleness(currentRevision: currentRevision(of: relative)) == .stale {
            staleRows.insert(row)
            tableView.reloadRows(at: [IndexPath(row: row, section: 0)], with: .none)
        }
        navigationController?.pushViewController(
            FileViewerViewController(
                projectName: projectName,
                relativePath: relative,
                path: root + "/" + relative,
                initialLine: item.line,
                expectedRevision: item.revision,
            ),
            animated: true,
        )
    }

    private func icon(for severity: DiagnosticSeverity) -> UIImage? {
        switch severity {
        case .error: UIImage(systemName: "xmark.octagon")
        case .warning: UIImage(systemName: "exclamationmark.triangle")
        case .note: UIImage(systemName: "info.circle")
        }
    }

    private func color(for severity: DiagnosticSeverity) -> UIColor {
        switch severity {
        case .error: .systemRed
        case .warning: .systemOrange
        case .note: .secondaryLabel
        }
    }
}

extension DiagnosticsViewController: UITableViewDataSource, UITableViewDelegate {
    func numberOfSections(in tableView: UITableView) -> Int {
        items.isEmpty ? 0 : 1
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "diagnostic", for: indexPath)
        let item = items[indexPath.row]
        var content = cell.defaultContentConfiguration()
        content.text = item.message
        var lines: [String] = []
        if let file = item.file {
            var location = file
            if let line = item.line { location += ":\(line)" }
            if let column = item.column { location += ":\(column)" }
            lines.append(location)
        }
        if staleRows.contains(indexPath.row) {
            lines.append(String(localized: "Stale — the file changed since this check"))
        }
        lines.append(item.code)
        content.secondaryText = lines.joined(separator: "\n")
        content.secondaryTextProperties.numberOfLines = 0
        content.secondaryTextProperties.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        content.image = icon(for: item.severity)
        content.imageProperties.tintColor = color(for: item.severity)
        cell.contentConfiguration = content
        cell.accessoryType = item.canOpen ? .disclosureIndicator : .none
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        open(items[indexPath.row], at: indexPath.row)
    }
}
