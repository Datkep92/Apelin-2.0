import ApelinCore
import UIKit

// FORK-PERSONALISATION: tìm toàn văn trong lịch sử các phiên đã lưu (owner, 2026-12-10)
/// The words a reader types on the chat page, looked for in every session the
/// device has saved — `~/Documents/wiki.qaq.apelin/sessions/` — in every
/// project, whether or not the app still shows the session a row.
///
/// `SessionHistorySearch` reads the store off the main thread and hands one
/// result over as it finds it, so a long history does not hold the whole list
/// back to its last session, and a reading still running stops the moment the
/// reader types on. Picking a result opens its session, taking a session the
/// app has no row for in first (`ChatLinkTarget`).
final class ChatContentSearchController: UITableViewController {
    private struct Result {
        let session: SessionHistorySearch.Session
        let title: String
        let project: String?
        let line: String
    }

    private let runtime: ChatRuntime
    /// The conversation picked, for the root to put on the page and, when it
    /// belongs to another project, to switch to that project first.
    var onPick: ((ChatSummary) -> Void)?
    private var query = ""
    private var results: [Result] = []
    private var scan: Task<Void, Never>?
    /// The reading reached its cap: what the list holds is the newest of more.
    private var isCapped = false
    /// A reading is under way: the page says so rather than looking empty
    /// while the store is walked.
    private var isScanning = false
    /// A pick is being resolved: a second tap while it is must not open two.
    private var isResolving = false
    /// The app's own name for a session it holds a row for, by session id:
    /// the name the reader gave, over the log's own title.
    private var titles: [String: String] = [:]

    private lazy var searchController: UISearchController = {
        let controller = UISearchController(searchResultsController: nil)
        controller.searchResultsUpdater = self
        controller.obscuresBackgroundDuringPresentation = false
        controller.searchBar.placeholder = String(localized: "Search chats")
        return controller
    }()

    private let emptyLabel: UILabel = {
        let label = UILabel()
        label.text = String(localized: "No Results")
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        return label
    }()

    init(runtime: ChatRuntime) {
        self.runtime = runtime
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError("Use init(runtime:)") }

    deinit { scan?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Search chats")
        navigationItem.backButtonDisplayMode = .minimal
        // The field is the only way to the findings, so a scroll must not
        // tuck it away (`FileExplorerViewController` does the same).
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "hit")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 72
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        searchController.searchBar.becomeFirstResponder()
    }

    /// Reads the saved sessions, newest log first, and lets each one that holds
    /// the words join the list as it is found: waiting for all of them would
    /// hold a search back by every project's whole history. As in the sidebar,
    /// the read waits for a pause and starts at two characters.
    private func search(for text: String) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        query = words
        scan?.cancel()
        results = []
        isCapped = false
        titles = Self.titles(from: runtime)
        isScanning = words.count >= 2
        refresh()
        guard isScanning else { return }
        let root = DataFolder.app.sessions
        let cap = SessionHistorySearch.resultCap
        scan = Task { [weak self] in
            for await hit in SessionHistorySearch.stream(words, root: root, cap: cap) {
                guard let self, !Task.isCancelled, self.query == words else { return }
                self.append(hit)
            }
            guard let self, !Task.isCancelled, self.query == words else { return }
            self.isScanning = false
            self.isCapped = self.results.count >= cap
            self.refresh()
        }
    }

    private func append(_ hit: SessionHistorySearch.Hit) {
        let named = titles[hit.session.id] ?? (hit.title.isEmpty ? String(localized: "New Chat") : hit.title)
        results.append(
            Result(session: hit.session, title: named, project: hit.projectName, line: hit.line),
        )
        refresh()
    }

    private func refresh() {
        if !query.isEmpty, results.isEmpty {
            emptyLabel.text = isScanning ? String(localized: "Searching…") : String(localized: "No Results")
        }
        tableView.backgroundView = (query.isEmpty || !results.isEmpty) ? nil : emptyLabel
        tableView.reloadData()
    }

    /// The name the app shows for each session it holds a row for.
    private static func titles(from runtime: ChatRuntime) -> [String: String] {
        var map: [String: String] = [:]
        for record in runtime.records.values {
            guard let id = record.sessionID else { continue }
            map[id] = record.summary.displayTitle
        }
        return map
    }
}

extension ChatContentSearchController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        search(for: searchController.searchBar.text ?? "")
    }
}

extension ChatContentSearchController {
    override func numberOfSections(in tableView: UITableView) -> Int { 1 }

    override func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int {
        results.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "hit", for: indexPath)
        let result = results[indexPath.row]
        let when = result.session.date.formatted(date: .abbreviated, time: .shortened)
        var content = UIListContentConfiguration.subtitleCell()
        content.text = result.title
        content.textProperties.numberOfLines = 1
        content.secondaryText = ([when, result.project].compactMap { $0 }.joined(separator: " · ")
            + "\n" + result.line)
        content.secondaryTextProperties.numberOfLines = 3
        cell.contentConfiguration = content
        // The cell labels itself: the subviews must not be read one by one.
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = result.title
        cell.accessibilityValue = [when, result.project, result.line]
            .compactMap { $0 }.joined(separator: ", ")
        return cell
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection _: Int) -> String? {
        // Only when the reading stopped at its cap, so the reader knows the
        // list is the newest of more rather than all of them.
        isCapped ? String(localized: "Only the newest matches are shown.") : nil
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !isResolving else { return }
        isResolving = true
        let id = results[indexPath.row].session.id
        Task { [weak self] in
            guard let self else { return }
            defer { self.isResolving = false }
            // A session the app has no row for is taken in first, in its own
            // project; one that cannot be opened is said so and nothing moves.
            guard let destination = await ChatLinkTarget.resolve(.conversation(id), in: runtime),
                  case let .chat(summary) = destination
            else {
                ChatLinkTarget.reportUnresolved(.conversation(id))
                return
            }
            // Get out of the way first, so opening the conversation does not
            // leave this page between the reader and the chat they picked.
            navigationController?.popViewController(animated: false)
            onPick?(summary)
        }
    }
}
