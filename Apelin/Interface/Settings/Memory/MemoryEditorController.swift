import ApelinCore
import UIKit

// FORK-PERSONALISATION: IDE C3 — one memory's files and their state, and a
// source the user can take away: removing it saves the record again with that
// file left out, so a later read never brings it back (owner, 2026-12-14).
// Saving from this screen keeps the sources the record already had.

final class MemoryEditorController: TableController, UITextViewDelegate {
    private enum Row: Hashable { case title, body, source(String), delete }
    private final class DataSource: UITableViewDiffableDataSource<Int, Row> {
        override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
            switch section {
            case 0: String(localized: "Title")
            case 1: String(localized: "Memory")
            case 2: String(localized: "Sources")
            default: nil
            }
        }

        override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
            guard section == 2 else { return nil }
            return String(
                localized: "A source is a file this memory was written against, pinned to its content at that moment. Changed or missing means the memory may no longer be true. Swipe a source to remove it; the memory stays.",
            )
        }
    }

    private let store: MemoryStore
    private let record: MemoryRecord?
    private var revision: String
    /// The files this memory rests on, as the record holds them now. A source
    /// the user removes is saved away at once, so it does not come back.
    private var sources: [MemorySource]
    private var sourceStates: [MemorySourceState] = []
    private var statesLoaded = false
    private let titleField = UITextField()
    private let bodyField = UITextView()
    private let bodyPlaceholder = UILabel()
    private var dataSource: DataSource!
    private var saving = false
    private lazy var saveItem = UIBarButtonItem(
        title: String(localized: "Save"),
        primaryAction: UIAction { [weak self] _ in self?.save() },
    )

    init(store: MemoryStore, record: MemoryRecord?, revision: String) {
        self.store = store
        self.record = record
        self.revision = revision
        sources = record?.sources ?? []
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init(store:record:revision:)")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = record == nil ? String(localized: "Add Memory") : String(localized: "Edit Memory")
        navigationItem.rightBarButtonItem = saveItem
        tableView.keyboardDismissMode = .interactive
        titleField.text = record?.title
        titleField.placeholder = String(localized: "A short title")
        titleField.accessibilityLabel = String(localized: "Title")
        titleField.font = .preferredFont(forTextStyle: .body)
        titleField.adjustsFontForContentSizeCategory = true
        titleField.clearButtonMode = .whileEditing
        titleField.addAction(UIAction { [weak self] _ in self?.updateSave() }, for: .editingChanged)
        bodyField.text = record?.body
        bodyField.accessibilityLabel = String(localized: "Memory")
        bodyField.font = .preferredFont(forTextStyle: .body)
        bodyField.adjustsFontForContentSizeCategory = true
        bodyField.backgroundColor = .clear
        bodyField.isScrollEnabled = false
        bodyField.textContainerInset = .zero
        bodyField.textContainer.lineFragmentPadding = 0
        bodyField.delegate = self
        bodyPlaceholder.text = String(localized: "What should the agent remember?")
        bodyPlaceholder.font = .preferredFont(forTextStyle: .body)
        bodyPlaceholder.adjustsFontForContentSizeCategory = true
        bodyPlaceholder.textColor = .placeholderText
        bodyPlaceholder.numberOfLines = 0
        bodyPlaceholder.isAccessibilityElement = false
        bodyPlaceholder.isUserInteractionEnabled = false
        bodyPlaceholder.translatesAutoresizingMaskIntoConstraints = false
        bodyField.addSubview(bodyPlaceholder)
        NSLayoutConstraint.activate([
            bodyPlaceholder.leadingAnchor.constraint(equalTo: bodyField.frameLayoutGuide.leadingAnchor),
            bodyPlaceholder.trailingAnchor.constraint(equalTo: bodyField.frameLayoutGuide.trailingAnchor),
            bodyPlaceholder.topAnchor.constraint(equalTo: bodyField.frameLayoutGuide.topAnchor),
        ])
        let titleCell = fieldCell(titleField)
        let bodyCell = fieldCell(bodyField, minimumHeight: 180)
        dataSource = DataSource(tableView: tableView) { [weak self] _, _, row in
            switch row {
            case .title: return titleCell
            case .body: return bodyCell
            case let .source(path): return self?.sourceCell(path)
            case .delete:
                let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
                var content = cell.defaultContentConfiguration()
                content.text = String(localized: "Delete Memory")
                content.textProperties.color = .systemRed
                cell.contentConfiguration = content
                cell.accessibilityTraits = .button
                return cell
            }
        }
        applySnapshot()
        updateSave()
        loadSourceStates()
    }

    private func fieldCell(_ field: UIView, minimumHeight: CGFloat? = nil) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.selectionStyle = .none
        cell.isAccessibilityElement = false
        field.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(field)
        let margins = cell.contentView.layoutMarginsGuide
        var constraints = [
            field.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            field.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            field.topAnchor.constraint(equalTo: margins.topAnchor),
            field.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
        ]
        if let minimumHeight {
            constraints.append(field.heightAnchor.constraint(greaterThanOrEqualToConstant: minimumHeight))
        }
        NSLayoutConstraint.activate(constraints)
        return cell
    }

    /// One file the memory rests on: its path, and what its fingerprint says
    /// now — still current, changed, missing, not pinned, or unable to be
    /// checked — in words, never by colour alone.
    private func sourceCell(_ path: String) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.selectionStyle = .none
        guard let index = sources.firstIndex(where: { $0.path == path }) else { return cell }
        let source = sources[index]
        var content = cell.defaultContentConfiguration()
        content.text = source.line.map { "\(source.path):\($0)" } ?? source.path
        content.textProperties.font = .preferredFont(forTextStyle: .body)
        content.textProperties.adjustsFontForContentSizeCategory = true
        content.textProperties.numberOfLines = 2
        content.textProperties.lineBreakMode = .byTruncatingMiddle
        if statesLoaded, sourceStates.indices.contains(index) {
            let state = sourceStates[index]
            content.secondaryText = state.settingsName
            content.secondaryTextProperties.color = Self.color(of: state)
        } else {
            content.secondaryText = String(localized: "Checking…")
        }
        cell.contentConfiguration = content
        cell.accessibilityHint = String(localized: "Swipe to remove this source.")
        return cell
    }

    private static func color(of state: MemorySourceState) -> UIColor {
        switch state {
        case .current, .unpinned: .secondaryLabel
        case .stale: .systemOrange
        case .gone: .systemRed
        case .unknown: .secondaryLabel
        }
    }

    private func applySnapshot() {
        let previous = dataSource.snapshot()
        var snapshot = NSDiffableDataSourceSnapshot<Int, Row>()
        snapshot.appendSections([0, 1])
        snapshot.appendItems([.title], toSection: 0)
        snapshot.appendItems([.body], toSection: 1)
        if !sources.isEmpty {
            snapshot.appendSections([2])
            snapshot.appendItems(sources.map { .source($0.path) }, toSection: 2)
        }
        if record != nil {
            snapshot.appendSections([3])
            snapshot.appendItems([.delete], toSection: 3)
        }
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter {
            guard case .source = $0 else { return false }
            return previous.indexOfItem($0) != nil
        })
        if previous.sectionIdentifiers.isEmpty {
            dataSource.applyFirst(snapshot, to: tableView)
        } else {
            dataSource.applyChange(snapshot, to: tableView, animated: false)
        }
    }

    /// Whether each source still holds the content the memory was pinned to,
    /// judged in the folder of the project the record belongs to. Read off the
    /// main thread: a fingerprint is a whole file's bytes.
    private func loadSourceStates() {
        guard !sources.isEmpty else {
            statesLoaded = true
            sourceStates = []
            return
        }
        let sources = sources
        let projectID = record?.projectID
        Task { [weak self] in
            let projects = await (try? ProjectSummary.load()) ?? []
            let roots = await MemorySourceStates.projectRoots(projects)
            let states = await Task.detached {
                MemorySourceStates.states(of: sources, projectID: projectID, roots: roots)
            }.value
            guard let self, !Task.isCancelled, self.sources == sources else { return }
            sourceStates = states
            statesLoaded = true
            applySnapshot()
        }
    }

    func textViewDidChange(_: UITextView) {
        updateSave()
    }

    private func updateSave() {
        let title = (titleField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let body = (bodyField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        saveItem.isEnabled = !saving && !title.isEmpty && !body.isEmpty
        bodyPlaceholder.isHidden = !(bodyField.text ?? "").isEmpty
        bodyField.accessibilityHint = bodyPlaceholder.isHidden ? nil : bodyPlaceholder.text
    }

    private func save() {
        guard saveItem.isEnabled else { return }
        let value = MemoryRecord(
            id: record?.id ?? UUID().uuidString.lowercased(),
            title: titleField.text ?? "",
            body: bodyField.text ?? "",
            projectID: record?.projectID,
            kind: record?.kind,
            status: record?.status,
            affectedFiles: record?.affectedFiles,
            commit: record?.commit,
            nextSteps: record?.nextSteps,
            sources: sources.isEmpty ? nil : sources,
        )
        perform { [store, record, revision] in try store.save(value, replacing: record?.id, revision: revision) }
    }

    private func perform(_ change: @escaping @Sendable () throws -> MemorySnapshot) {
        guard !saving else { return }
        saving = true
        updateSave()
        view.endEditing(true)
        Task { [weak self] in
            do {
                _ = try await Task.detached(operation: change).value
                self?.navigationController?.popViewController(animated: true)
            } catch {
                guard let self else { return }
                saving = false
                updateSave()
                presentMemoryError(error)
            }
        }
    }

    /// Removes one source and keeps the memory: the record is saved again with
    /// the file left out, so the next read of it does not bring the source back.
    private func removeSource(_ path: String) {
        guard !saving, let record, let index = sources.firstIndex(where: { $0.path == path }) else { return }
        var remaining = sources
        remaining.remove(at: index)
        let value = MemoryRecord(
            id: record.id,
            title: record.title,
            body: record.body,
            projectID: record.projectID,
            kind: record.kind,
            status: record.status,
            affectedFiles: record.affectedFiles,
            commit: record.commit,
            nextSteps: record.nextSteps,
            sources: remaining.isEmpty ? nil : remaining,
        )
        let currentRevision = revision
        saving = true
        updateSave()
        Task { [weak self, store] in
            do {
                let snapshot = try await Task.detached {
                    try store.save(value, replacing: record.id, revision: currentRevision)
                }.value
                guard let self else { return }
                revision = snapshot.revision
                sources = remaining
                sourceStates = []
                statesLoaded = false
                saving = false
                updateSave()
                applySnapshot()
                loadSourceStates()
            } catch {
                guard let self else { return }
                saving = false
                updateSave()
                presentMemoryError(error)
            }
        }
    }

    override func tableView(
        _: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath,
    ) -> UISwipeActionsConfiguration? {
        guard case let .source(path)? = dataSource.itemIdentifier(for: indexPath) else { return nil }
        let action = UIContextualAction(
            style: .destructive,
            title: String(localized: "Remove Source"),
        ) { [weak self] _, _, complete in
            guard let self else { complete(false); return }
            presentConfirmation(
                title: "Remove Source?",
                message: "The memory stays and no longer rests on this file.",
                confirmTitle: "Remove",
                destructive: true,
            ) { [weak self] in self?.removeSource(path) }
            complete(true)
        }
        return UISwipeActionsConfiguration(actions: [action])
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard dataSource.itemIdentifier(for: indexPath) == .delete, let record, !saving else { return }
        presentConfirmation(
            title: "Delete Memory?",
            message: "This memory will no longer be used in future replies.",
            confirmTitle: "Delete",
            destructive: true,
        ) { [weak self] in
            guard let self else { return }
            perform { [store, revision] in try store.delete(id: record.id, revision: revision) }
        }
    }
}