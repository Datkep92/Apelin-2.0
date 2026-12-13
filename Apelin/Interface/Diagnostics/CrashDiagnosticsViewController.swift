import ApelinCore
import ApelinProtocol
import UIKit

// FORK-PERSONALISATION: the IDE's crash reports (C2b) — a report is
// symbolicated against the project's builds' dSYMs, by image UUID: a frame
// that names a file inside the project opens the editor at its line, and a
// report or frame with no matching symbol says so instead of inventing a name
// or a position (owner, 2026-12-14).

/// The crash reports the device keeps, newest first as the host lists them.
final class CrashDiagnosticsViewController: UIViewController {
    private let projectName: String
    private var reports: [CrashReportSummary] = []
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
        title = String(localized: "Crash Reports")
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
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "report")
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

    private func load() {
        loadTask?.cancel()
        reports = []
        tableView.reloadData()
        emptyLabel.text = String(localized: "Checking…")
        emptyLabel.isHidden = false
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await ApelinService.app.crashList()
                guard !Task.isCancelled else { return }
                self.reports = response.reports
                self.finishLoad(failure: nil)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.finishLoad(failure: error.readableMessage)
            }
        }
    }

    private func finishLoad(failure: String?) {
        tableView.reloadData()
        if let failure {
            emptyLabel.text = failure
            emptyLabel.isHidden = false
        } else if reports.isEmpty {
            emptyLabel.text = String(localized: "No crash reports.")
            emptyLabel.isHidden = false
        } else {
            emptyLabel.isHidden = true
        }
    }
}

extension CrashDiagnosticsViewController: UITableViewDataSource, UITableViewDelegate {
    func numberOfSections(in tableView: UITableView) -> Int {
        reports.isEmpty ? 0 : 1
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        reports.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "report", for: indexPath)
        let report = reports[indexPath.row]
        var content = cell.defaultContentConfiguration()
        content.text = report.exceptionType.map { "\(report.process) — \($0)" } ?? report.process
        content.secondaryText = Self.dateFormatter.string(from: report.date)
        content.image = UIImage(systemName: "exclamationmark.triangle")
        content.imageProperties.tintColor = .systemRed
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        navigationController?.pushViewController(
            CrashReportViewController(projectName: projectName, reportID: reports[indexPath.row].id),
            animated: true,
        )
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .medium
        return formatter
    }()
}

/// One report's symbolicated frames.
final class CrashReportViewController: UIViewController {
    private let projectName: String
    private let reportID: String
    private var status: String?
    private var frames: [Row] = []
    private var loadTask: Task<Void, Never>?

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let emptyLabel = UILabel()

    private struct Row {
        let title: String
        let detail: String
        let relativePath: String?
        let line: Int?
    }

    init(projectName: String, reportID: String) {
        self.projectName = projectName
        self.reportID = reportID
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Crash Report")
        navigationItem.backButtonDisplayMode = .minimal
        view.backgroundColor = .systemBackground

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "frame")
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

    private func load() {
        emptyLabel.text = String(localized: "Checking…")
        emptyLabel.isHidden = false
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let summaries = try await ProjectSummary.load()
                guard !Task.isCancelled else { return }
                let projectID = summaries.first(where: { $0.name == self.projectName })?.projectID
                let response = try await ApelinService.app.crashSymbolicate(id: self.reportID, projectID: projectID)
                guard !Task.isCancelled else { return }
                self.apply(response)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.emptyLabel.text = error.readableMessage
                self.emptyLabel.isHidden = false
            }
        }
    }

    private func apply(_ response: CrashSymbolicateResponse) {
        if response.matchedImageUUIDs.isEmpty {
            status = String(localized: "No symbol for this image (no matching dSYM/UUID).")
        } else if response.suspects.isEmpty {
            status = String(localized: "No symbols were matched for this report.")
        } else {
            status = response.suspects.joined(separator: ", ")
        }
        let root = projectRoot()
        frames = response.crashedThread.map { frame in
            var detail = "\(frame.image) \(frame.address)"
            if let file = frame.file {
                detail += "\n" + file + (frame.line.map { ":\($0)" } ?? "")
            }
            let relative = root.flatMap { projectRelativePath(for: frame.file ?? "", root: $0) }
            return Row(
                title: frame.symbol ?? frame.image,
                detail: detail,
                relativePath: relative,
                line: frame.line,
            )
        }
        tableView.reloadData()
        emptyLabel.isHidden = true
    }

    private func projectRoot() -> String? {
        guard let folder = DataFolder.app.project(named: projectName),
              let path = CanonicalPath.resolve(folder.path)
        else { return nil }
        return path
    }

    /// The project file a frame's path names, when it can be reached: a path
    /// already inside the project root, or a build machine's path that ends
    /// with a file the project actually has. A path that matches no existing
    /// project file is left alone, never guessed at.
    private func projectRelativePath(for file: String, root: String) -> String? {
        guard !file.isEmpty, !file.split(separator: "/").contains("..") else { return nil }
        if file.hasPrefix(root + "/") {
            return String(file.dropFirst(root.count + 1))
        }
        let components = file.split(separator: "/").map(String.init)
        for start in components.indices {
            let candidate = components[start...].joined(separator: "/")
            if FileManager.default.fileExists(atPath: root + "/" + candidate) { return candidate }
        }
        return nil
    }

    private func open(_ row: Row) {
        guard let relative = row.relativePath, let root = projectRoot() else {
            presentNotice(
                title: "Frame Outside the Project",
                message: "This frame names a location outside the project, so its file cannot be opened here.",
            )
            return
        }
        navigationController?.pushViewController(
            FileViewerViewController(
                projectName: projectName,
                relativePath: relative,
                path: root + "/" + relative,
                jump: row.line.map { .location(line: $0) },
            ),
            animated: true,
        )
    }
}

extension CrashReportViewController: UITableViewDataSource, UITableViewDelegate {
    func numberOfSections(in tableView: UITableView) -> Int {
        status == nil ? 0 : (frames.isEmpty ? 1 : 2)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : frames.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 1 ? String(localized: "Backtrace") : nil
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "frame", for: indexPath)
        var content = cell.defaultContentConfiguration()
        if indexPath.section == 0 {
            content.text = status
            content.textProperties.font = .preferredFont(forTextStyle: .footnote)
            cell.accessoryType = .none
        } else {
            let row = frames[indexPath.row]
            content.text = row.title
            content.secondaryText = row.detail
            content.secondaryTextProperties.numberOfLines = 2
            content.secondaryTextProperties.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            cell.accessoryType = row.relativePath == nil ? .none : .disclosureIndicator
        }
        cell.contentConfiguration = content
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1 else { return }
        open(frames[indexPath.row])
    }
}
