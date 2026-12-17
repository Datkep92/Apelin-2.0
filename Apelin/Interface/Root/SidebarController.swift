import ApelinProtocol
import SnapKit
import SPIndicator
import Then
import UIKit

/// The sidebar: beside the detail column when the window is wide, a
/// drawer under it when narrow (`RootInterfaceController`). Its bar: the open project's name as a plain title,
/// a folder menu that switches projects or opens the picker, and
/// a plus whose menu starts a conversation or makes a new project,
/// with a search field under it that a
/// pull on the list brings out; the button that hides the sidebar is on
/// the detail column's bar. With no project open the title is Apelin's,
/// with no menu, and a new conversation is a temporary one, kept apart from
/// every project's. Below it the project's conversations, a plain inset
/// grouped table: the pinned ones, then the rest under the day the reader
/// last started or wrote in each (`SidebarOrder`). At the bottom a new
/// conversation on the left, and Projects beside Settings on the right:
/// glass on iOS 26, the toolbar's blur before it.
final class SidebarController: UIViewController {
    private enum Section: Hashable {
        // Active conversations in projects other than the one shown. Collapses
        // to nothing when there are none, so the main list stays untouched.
        case active
        case pinned
        case day(Date)
    }

    /// The conversation to show, as it is picked, made or deleted: nil when
    /// none is left picked. `picked` when the reader chose it, by its row or
    /// New Chat, which puts a drawer away; a conversation that follows a
    /// project switch, a deletion or the launch changes behind it.
    var onSelect: ((ChatSummary?, _ picked: Bool) -> Void)?
    var onProjectsLoaded: (() -> Void)?
    /// A message to send in the conversation just picked, as if typed.
    var onSendPrompt: ((String) -> Void)?
    private(set) var hasLoadedProjects = false
    var runtime: ChatRuntime!
    /// Set by the root: narrow, this sidebar is a drawer under the page, so a
    /// swipe puts it away and a pan from the leading edge opens Settings.
    var isInDrawer = false
    /// Puts the drawer away, as a swipe left across the sidebar does.
    var onCloseDrawer: (() -> Void)?

    func select(_ summary: ChatSummary) {
        if project?.name != summary.projectName {
            project = summary.projectName.map { name in
                projects.first { $0.name == name } ?? ProjectSummary(name: name, kind: .workspace)
            }
        }
        UserDefaults.standard.set(summary.projectName, forKey: "chat.selectedProject")
        selectedID = summary.id
        applySnapshot()
        onSelect?(summary, false)
    }

    /// The project the list under the bar is about, for a project list drawn
    /// out beside the page to tick.
    var openProjectName: String? {
        project?.name
    }

    /// Opens `project` as this sidebar's, as picking it in its own list does.
    func open(_ project: ProjectSummary) {
        switchProject(to: project)
    }

    /// Wires a project list drawn out beside the page
    /// (`RootInterfaceController`): it picks, makes and deletes the same
    /// projects the folder menu and this sidebar's own list do.
    func connect(_ picker: ProjectPickerController) {
        picker.onPick = { [weak self] project in self?.switchProject(to: project) }
        picker.onCreate = { [weak self] project, firstPrompt in
            self?.openCreatedProject(project, firstPrompt: firstPrompt)
        }
        picker.onDelete = { [weak self] project in
            guard let self else { return }
            try await runtime.deleteProject(project.name)
            projects.removeAll { $0.name == project.name }
            if self.project?.name == project.name {
                switchProject(to: nil)
            }
            showProject()
            NotificationCenter.default.post(name: .apelinProjectsChanged, object: nil)
        }
    }

    func refresh() {
        let previous = Dictionary(uniqueKeysWithValues: chats.map { ($0.id, $0) })
        chats = runtime.summaries.filter { $0.projectName == project?.name }
        let pinChanged = chats.contains { chat in
            previous[chat.id].map { $0.isPinned != chat.isPinned } ?? false
        }
        let changedRows = chats.compactMap { chat -> UUID? in
            guard let old = previous[chat.id],
                  old.title != chat.title || old.isWorking != chat.isWorking || old.isCompleted != chat.isCompleted
                  || old.parentID != chat.parentID
            else { return nil }
            return chat.id
        }
        if isViewLoaded {
            applySnapshot(changedRows: changedRows, restoreSelection: false, animateMove: pinChanged)
        }
    }

    /// The projects in `Projects/`, once the host lists them; none until then.
    private var projects: [ProjectSummary] = []
    private let projectMonitor = ProjectCatalogMonitor()
    private let pacing = ListPacing()

    /// The open project's conversations; what is picked among them is
    /// `switchProject(to:)`'s, or the launch's to restore.
    private var project: ProjectSummary? {
        didSet {
            UserDefaults.standard.set(project?.name, forKey: "chat.selectedProject")
            showProject()
            guard oldValue?.name != project?.name else { return }
            // another project's list replaces this one; it is not a change
            pacing.begin()
            refresh()
        }
    }

    /// Opens `candidate` on its most recent conversation, or none when it
    /// has none yet.
    private func switchProject(to candidate: ProjectSummary?) {
        guard candidate?.name != project?.name else {
            project = candidate
            return
        }
        project = candidate
        selectedID = SidebarOrder.newestRoot(chats)?.id
        // A search reads every project, so switching the open one does not
        // change what the words matched — only the list under the bar does.
        applySnapshot()
        onSelect?(selectedID.flatMap(chat), false)
    }

    /// The open project's conversations, as the runtime lists them.
    private var chats: [ChatSummary] = []
    /// The rows the last snapshot showed, so a child row knows whether its
    /// admin chat is on screen to be indented under.
    private var shownIDs: Set<UUID> = []

    /// What the search field holds. The list shows the conversations of every
    /// project whose title has it and, beside them, the ones that said it
    /// (`scanContents(for:)`). Case and accents are set aside, as they always
    /// were for titles.
    private var query = ""

    /// Where each conversation, in any project, holds the words, read once
    /// per search: what a row that does not name the words is in the list for.
    private var matches: [UUID: ChatContentSearch.Hit] = [:]

    /// The reading of the conversations the last search started.
    private var scan: Task<Void, Never>?

    private lazy var searchController = UISearchController(searchResultsController: nil).then {
        $0.searchResultsUpdater = self
        $0.obscuresBackgroundDuringPresentation = false
        $0.searchBar.placeholder = String(localized: "Search chats")
    }

    /// The picked conversation, kept across a change to the list, which
    /// moves rows between sections and would drop the table's selection.
    private var selectedID: UUID?

    /// "Today" and "Yesterday" in the reader's language, capitalised as a
    /// heading starts: French, Italian and Spanish write them in lower case
    /// mid-sentence.
    private static let relativeDayFormatter = DateFormatter().then {
        $0.dateStyle = .medium
        $0.timeStyle = .none
        $0.doesRelativeDateFormatting = true
        $0.formattingContext = .beginningOfSentence
    }

    /// The other days' headings, capitalised the same way ("Lundi").
    private static let dayHeading = Date.FormatStyle(capitalizationContext: .beginningOfSentence)

    private lazy var projectMenuButton: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "folder"),
            menu: UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
                completion(self?.projectMenu().children ?? [])
            }]),
        )
        item.preferredMenuElementOrder = .fixed
        item.accessibilityLabel = String(localized: "Projects")
        return item
    }()

    private lazy var settingsBarButton: UIBarButtonItem = {
        UIBarButtonItem(
            image: UIImage(systemName: "gearshape"),
            primaryAction: UIKit.UIAction { [weak self] _ in self?.presentSettings() },
        ).then {
            $0.accessibilityLabel = String(localized: "Settings")
        }
    }()

    private let tableView = FirstFillTableView(frame: .zero, style: .insetGrouped).then {
        $0.backgroundColor = .panelBackground
        $0.register(UITableViewCell.self, forCellReuseIdentifier: "chat")
        // The first conversation is picked at launch, and after that a tap
        // picks: in a primary column the selection would otherwise follow
        // a keyboard's focus.
        $0.selectionFollowsFocus = false
        // the symbol alone; the words are for VoiceOver
        $0.backgroundView = EmptyStateView(
            symbolName: "bubble.left.and.bubble.right.fill",
            text: String(localized: "No chats yet. Tap “New Chat” to start one."),
            showsText: false,
        )
    }

/// Conversation IDs currently rendered under the `.active` section
    /// (pinned-out conversations that are still working). Kept in sync in
    /// `applySnapshot`, so the cell factory can tell the active section apart
    /// without reading `self.dataSource` while it is still being built.
    private var activeConversationIDs: Set<UUID> = []
    private static let selectionColor = UIColor(
        light: UIColor.black.withAlphaComponent(0.1),
        dark: UIColor.white.withAlphaComponent(0.1),
    )

    /// The rows are conversation IDs.
    private lazy var dataSource = SwipeableTableDataSource<Section, UUID>(
        tableView: tableView,
    ) { [unowned self] tableView, indexPath, id in
        let cell = tableView.dequeueReusableCell(withIdentifier: "chat", for: indexPath)
        let summary = chat(id)
        var content = UIListContentConfiguration.cell()
        content.text = summary?.displayTitle
        content.textProperties.numberOfLines = 1
        let activeSection = self.activeConversationIDs.contains(id)
        if activeSection {
            content.secondaryText = summary?.projectName
            content.secondaryTextProperties.color = .secondaryLabel
        } else if !self.query.isEmpty {
            // A row from another project names it, so the reader knows where
            // tapping will take them; a content match adds why it is here.
            let otherName = summary?.projectName != self.project?.name ? summary?.projectName : nil
            if let hit = self.matches[id] {
                content.secondaryText = otherName.map { "\($0) · \(hit.line)" } ?? hit.line
                content.secondaryTextProperties.numberOfLines = 2
            } else {
                content.secondaryText = otherName
            }
            content.secondaryTextProperties.color = .secondaryLabel
        }
        // A chat an agent opened is indented under the admin chat that opened
        // it, one step per level, and only while those rows are on screen: a
        // search that leaves a parent out shows its child as a top row.
        let depth = activeSection ? 0 : (summary.map {
            SidebarOrder.depth(of: $0, in: self.runtime.summaries, shown: self.shownIDs)
        } ?? 0)
        if depth > 0, self.query.isEmpty, let parentID = summary?.parentID, let parent = self.chat(parentID) {
            // A child row says which admin chat opened it, so a project with
            // several admins still reads as a tree.
            content.secondaryText = parent.displayTitle
            content.secondaryTextProperties.color = .secondaryLabel
        }
        if depth > 0 {
            content.image = UIImage(systemName: "arrow.turn.down.right")
            content.imageProperties.tintColor = .tertiaryLabel
            // Past the third level the indent stops growing, so the title keeps
            // room to be read in a long chain of sessions.
            content.directionalLayoutMargins.leading = CGFloat(32 + 16 * min(depth - 1, 2))
        }
        cell.contentConfiguration = content
        let isWorking = summary?.isWorking == true
        let isCompleted = summary?.showsCompleted == true
        if isWorking {
            let indicator = cell.accessoryView as? UIActivityIndicatorView ?? UIActivityIndicatorView(style: .medium)
            indicator.isAccessibilityElement = false
            indicator.startAnimating()
            cell.accessoryView = indicator
        } else if isCompleted {
            let dot = (cell.accessoryView as? UIImageView) ?? UIImageView()
            dot.image = UIImage(systemName: "circle.fill")?
                .withConfiguration(UIImage.SymbolConfiguration(pointSize: 10, weight: .regular))
                .withTintColor(.systemGreen, renderingMode: .alwaysOriginal)
            dot.contentMode = .scaleAspectFit
            dot.frame = CGRect(x: 0, y: 0, width: 12, height: 12)
            dot.isAccessibilityElement = false
            cell.accessoryView = dot
        } else {
            (cell.accessoryView as? UIActivityIndicatorView)?.stopAnimating()
            cell.accessoryView = nil
        }
        cell.isAccessibilityElement = true
        cell.accessibilityValue = isWorking ? String(localized: "Working")
            : (isCompleted ? String(localized: "Completed") : nil)
        cell.configurationUpdateHandler = { cell, state in
            var background = UIBackgroundConfiguration.listGroupedCell().updated(for: state)
            if state.isSelected || state.isHighlighted {
                background.backgroundColor = Self.selectionColor
            }
            cell.backgroundConfiguration = background
        }
        return cell
    }.then {
        $0.sectionTitle = { Self.title(for: $0) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        projectMonitor.start()
        view.backgroundColor = .panelBackground

    // MARK: - Navigation bar

    // Header, left to right: Settings, the current project title, New Chat.
    // The title is the project name; the project list stays in the footer.
    navigationItem.style = .editor
    navigationItem.leftBarButtonItems = [settingsBarButton]
    navigationItem.hidesBackButton = true
    navigationItem.preferredSearchBarPlacement = .stacked
    navigationItem.hidesSearchBarWhenScrolling = true
    navigationItem.rightBarButtonItems = [newChatButton]
    updateComputerButton()
    NotificationCenter.default.addObserver(
        self,
        selector: #selector(updateComputerButton),
        name: .computerJobsDidChange,
        object: nil,
    )
    showProject()
        refresh()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(projectsChanged),
            name: .apelinProjectsChanged,
            object: nil,
        )
        Task { await refreshProjects() }
        toolbarItems = nil

        tableView.delegate = self
        // a row that arrives fades in where it belongs, rather than sliding
        dataSource.defaultRowAnimation = UITableView.RowAnimation.fade
        view.addSubview(tableView)
        tableView.snp.makeConstraints { x in
            x.edges.equalToSuperview()
        }
        // the list the bar watches, for the pull that brings out the search;
        // an empty or short one still gives way to the pull
        setContentScrollView(tableView)
        tableView.alwaysBounceVertical = true
        // A left swipe on empty sidebar space (or the project name at the
        // bottom) opens the project list, without disturbing the row swipes
        // (pin/delete) on conversation rows.
        let sidebarBackground = UIView()
        sidebarBackground.backgroundColor = .clear
        let openProjectsSwipe = UISwipeGestureRecognizer(
            target: self,
            action: #selector(openProjectPickerBySwipe),
        )
        openProjectsSwipe.direction = .left
        sidebarBackground.addGestureRecognizer(openProjectsSwipe)
        tableView.backgroundView = sidebarBackground

        // As a drawer, a pan from the leading edge opens Settings, as the
        // gear in the bar does. A swipe closed over the page or the empty
        // space puts the sidebar away; the rows keep their own swipes.
        let openSettingsEdge = UIScreenEdgePanGestureRecognizer(
            target: self,
            action: #selector(openSettingsByEdgePan),
        )
        openSettingsEdge.edges = .left
        openSettingsEdge.delegate = self
        view.addGestureRecognizer(openSettingsEdge)

        applySnapshot()
    }

        // MARK: - Model Health Check

    /// Sidebar header button that runs the model health check.
    private lazy var modelHealthButton: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "heart.circle"),
            primaryAction: UIKit.UIAction { [weak self] _ in
                self?.runHealthCheck()
            },
        )
        item.accessibilityLabel = String(localized: "Model Health Check")
        item.accessibilityHint = String(localized: "Probe all models to mark inactive ones")
        return item
    }()

    /// Sidebar header button for the paired computer's CLI jobs; green while
    /// one runs.
    /// FORK-PERSONALISATION: computer jobs in the sidebar (owner, 2026-12-18)
    private lazy var computerButton: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "desktopcomputer"),
            primaryAction: UIKit.UIAction { [weak self] _ in
                self?.presentPageAsFormSheet(ComputerJobsController())
            },
        )
        item.accessibilityLabel = String(localized: "Computer Jobs")
        return item
    }()

    /// Shown only once a computer is paired.
    @objc private func updateComputerButton() {
        let items = ComputerLink.shared.saved.isEmpty ? [newChatButton] : [newChatButton, computerButton]
        if navigationItem.rightBarButtonItems?.count != items.count {
            navigationItem.rightBarButtonItems = items
        }
        let running = ComputerJobs.shared.activeCount
        computerButton.tintColor = running > 0 ? .systemGreen : nil
        computerButton.accessibilityValue = running > 0 ? String(localized: "\(running) running") : nil
    }

    /// Sidebar header button that starts a new conversation.
    private lazy var newChatButton: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "square.and.pencil"),
            primaryAction: UIKit.UIAction { [weak self] _ in
                self?.startNewChat()
            },
        )
        item.accessibilityLabel = String(localized: "New Chat")
        return item
    }()

    /// Whether a health check is currently running.
    private var isHealthChecking = false {
        didSet {
            updateHealthButtonState()
        }
    }

    private var healthCheckTask: Task<Void, Never>?

    private func updateHealthButtonState() {
        if isHealthChecking {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            modelHealthButton.customView = spinner
        } else {
            modelHealthButton.customView = nil
            modelHealthButton.image = UIImage(systemName: "heart.circle")
        }
    }

    private func runHealthCheck() {
        guard !isHealthChecking else { return }
        isHealthChecking = true

        Task {
            do {
                let list = try await ApelinService.app.agentAccountList()
                let accounts = list.accounts
                let candidates = buildHealthCandidates(from: accounts)
                let total = candidates.count

                for (index, candidate) in candidates.enumerated() {
                    guard isHealthChecking else { break }
                    let retryKey = ModelHealth.makeRetryKey(
                        provider: candidate.account.provider,
                        profileID: candidate.account.profileID,
                        model: candidate.model,
                    )

                    await MainActor.run {
                        modelHealthButton.image = UIImage(systemName: "heart.circle.fill")
                    }

                    let (healthy, error) = await probeModel(
                        account: candidate.account,
                        model: candidate.model,
                    )

                    await MainActor.run {
                        ModelHealth.shared.mark(healthy: healthy, retryKey: retryKey, error: error)
                        NotificationCenter.default.post(
                            name: .modelHealthDidUpdate,
                            object: nil,
                            userInfo: ["retryKey": retryKey, "healthy": healthy],
                        )
                    }
                }
            } catch {
                await MainActor.run {
                    presentNotice(
                        title: "Health Check Failed",
                        message: error.readableMessage,
                    )
                }
            }

            await MainActor.run {
                isHealthChecking = false
                presentNotice(
                    title: "Health Check Complete",
                    message: "All models have been probed.",
                )
            }
        }
    }

    private struct HealthCandidate {
        let account: AgentAccount
        let model: String
    }

    private func buildHealthCandidates(from accounts: [AgentAccount]) -> [HealthCandidate] {
        let enabled = EnabledModels.accounts(from: accounts)
        return enabled.flatMap { account in
            (account.models ?? []).map { model in HealthCandidate(account: account, model: model) }
        }
    }

    private func probeModel(account: AgentAccount, model: String) async -> (Bool, String?) {
        do {
            let reply = try await ApelinService.app.agentModelProbe(
                provider: account.provider,
                model: model,
                profileID: account.profileID,
            )
            return (reply.healthy, reply.healthy ? nil : "The provider did not accept this model")
        } catch {
            return (false, error.readableMessage)
        }
    }


    /// A search controller given before the bar is first shown is shown
    /// with it, whatever `hidesSearchBarWhenScrolling` says; given after,
    /// it starts tucked away.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if navigationItem.searchController == nil {
            navigationItem.searchController = searchController
        }
        ComputerJobs.shared.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        ComputerJobs.shared.stop()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(true, animated: animated)
        updateComputerButton()
    }

    // MARK: - The list

    private func chat(_ id: UUID) -> ChatSummary? {
        runtime.summaries.first { $0.id == id } ?? chats.first { $0.id == id }
    }

    /// Reads every conversation the runtime knows — in any project — for the
    /// words and lets each one that holds them join the list as it is found:
    /// waiting for all of them would hold a search back by every project's
    /// history.
    ///
    /// Names are matched as the reader types; the words are read only after a
    /// pause, and from two characters up, because a single letter is in every
    /// conversation and a reading is not free.
    private func scanContents(for text: String) {
        scan?.cancel()
        matches = [:]
        guard text.count >= 2 else { return }
        let ids = runtime.summaries.map(\.id)
        scan = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            for id in ids {
                guard let self, !Task.isCancelled, self.query == text else { return }
                guard let hit = await self.runtime.contentHit(text, in: id) else { continue }
                guard !Task.isCancelled, self.query == text else { return }
                self.matches[id] = hit
                self.applySnapshot(changedRows: [id])
            }
        }
    }

    private func applySnapshot(changedRows: [UUID] = [], restoreSelection: Bool = true, animateMove: Bool = false) {
        var snapshot = NSDiffableDataSourceSnapshot<Section, UUID>()
        // A search covers every project, not just the open one: the runtime
        // holds all their conversations, so findings from another project
        // join this list too. Without a query the open project's list stands.
        let shown = query.isEmpty ? chats : runtime.summaries.filter {
            TextSearch.holds($0.displayTitle, query) || matches[$0.id] != nil
        }
        shownIDs = Set(shown.map(\.id))
        let order = SidebarOrder.sections(of: shown)
        // Active conversations of another project are listed apart only while
        // there is no search: during one they already join `shown` by name or
        // by the words in them, and a row must not sit in two sections.
        let activeOthers = query.isEmpty ? runtime.summaries.filter {
            ($0.isWorking || $0.showsCompleted) &&
            $0.projectName != nil &&
            $0.projectName != project?.name
        } : []
        if !activeOthers.isEmpty {
            activeConversationIDs = Set(activeOthers.map(\.id))
            snapshot.appendSections([.active])
            snapshot.appendItems(activeOthers.sorted { $0.lastInteraction > $1.lastInteraction }.map(\.id))
} else {
            activeConversationIDs = []
        }
        // Pinning moves a row between...
        // its section in the same diff turns that move into a section fade.
        snapshot.appendSections([.pinned])
        snapshot.appendItems(order.pinned)
        for day in order.days {
            snapshot.appendSections([.day(day.start)])
            snapshot.appendItems(day.chats)
        }
        let current = dataSource.snapshot()
        let old = Set(current.itemIdentifiers)
        let reconfigured = changedRows.filter { old.contains($0) && snapshot.indexOfItem($0) != nil }
        snapshot.reconfigureItems(reconfigured)
        let hasChanges = !reconfigured.isEmpty || current.sectionIdentifiers != snapshot.sectionIdentifiers
            || current.itemIdentifiers != snapshot.itemIdentifiers
            || snapshot.itemIdentifiers.contains { current.sectionIdentifier(containingItem: $0) != snapshot.sectionIdentifier(containingItem: $0) }
        // Streamed text changes nothing here, and an unchanged row is never
        // rebuilt: its open swipe actions would close.
        tableView.backgroundView?.isHidden = !shown.isEmpty
        guard tableView.isFilled else {
            pacing.begin()
            dataSource.applyFirst(snapshot, to: tableView) { [weak self] in self?.selectPicked() }
            return
        }
        if hasChanges {
            let pacedAnimation = pacing.animatesChange(in: tableView)
            let animated = animateMove
                ? tableView.window != nil && !UIAccessibility.isReduceMotionEnabled
                : pacedAnimation
            dataSource.applyChange(snapshot, to: tableView, animated: animated) { [weak self] in
                self?.selectPicked()
            }
        }
        if !hasChanges, restoreSelection {
            selectPicked()
        }
    }

    private func selectPicked() {
        if let selectedID, let indexPath = dataSource.indexPath(for: selectedID) {
            tableView.selectRow(at: indexPath, animated: false, scrollPosition: .none)
        }
    }

    /// An empty conversation at the top of today, picked and shown: the
    /// project's untouched one if it has one, so empty rows never pile up.
    func startNewChat(picked: Bool = true) {
        let chat = runtime.newChat(project: project?.name, preferring: selectedID)
        refresh()
        selectedID = chat.id
        applySnapshot()
        onSelect?(chat, picked)
        // only when it is out of sight: scrolling the list moves the bar's
        // hidden search field too, and left it half drawn
        if let indexPath = dataSource.indexPath(for: chat.id),
           tableView.indexPathsForVisibleRows?.contains(indexPath) != true
        {
            tableView.scrollToRow(at: indexPath, at: .none, animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }

    private func forkChat(_ id: UUID) {
        let sourceSelected = selectedID == id
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard self.runtime.canCompact(id) else {
                self.presentNotice(title: "Nothing to Compact", message: String(localized: "This conversation has nothing to compact yet."))
                return
            }
            // this runs in the background: the UI is never blocked while
            // compacting; only this row's own action waits
            do {
                let result = try await self.runtime.compact(id)
                switch result.outcome {
                case .compacted, .tooShort:
                    let chat = self.runtime.newChat(project: self.project?.name, preferring: id)
                    if sourceSelected || self.selectedID == id {
                        self.selectedID = chat.id
                        self.applySnapshot()
                        self.onSelect?(chat, true)
                    } else {
                        self.refresh()
                        self.applySnapshot()
                    }
                    SPIndicator.present(title: String(localized: "Forked"), preset: .done, haptic: .success)
                case .cancelled, .failed:
                    self.presentNotice(title: "Unable to Compact Chat", message: result.message ?? "Compact failed.")
                }
            } catch {
                self.presentNotice(title: "Unable to Compact Chat", message: error.readableMessage)
            }
        }
    }

    private func togglePin(_ id: UUID) {
        runtime.togglePin(id)
        refresh()
    }

    private func stop(_ id: UUID) {
        Task {
            do { try await runtime.stop(id) }
            catch { presentNotice(title: "Unable to Stop", message: error.readableMessage) }
        }
    }

    /// Deletes a conversation, from its row or the chat's More menu
    /// (`origin`), asking first as `ChatDeletion` says; `presenter` asks,
    /// the sidebar when it is nil. One still working is stopped first.
    func delete(_ id: UUID, from origin: ChatDeletion.Origin, presenter: UIViewController? = nil) {
        guard let chat = runtime.records[id]?.summary else { return }
        // An admin chat takes every chat its agents opened with it, so Delete
        // asks wherever it was chosen.
        let children = runtime.records.values.filter { $0.summary.parentID == id }.count
        guard let confirmation = ChatDeletion.confirmation(for: chat, children: children, from: origin) else {
            delete(id)
            return
        }
        let onConfirm: () -> Void = { [weak self] in self?.delete(id) }
        let presenter = presenter ?? self
        let name = chat.displayTitle
        switch confirmation {
        case .delete:
            presenter.presentConfirmation(
                title: "Delete Conversation?",
                message: children > 0
                    ? String.LocalizationValue("“\(name)” and the chats it opened will be deleted, with their messages. This cannot be undone.")
                    : String.LocalizationValue("“\(name)” and its messages will be deleted. This cannot be undone."),
                confirmTitle: "Delete",
                destructive: true,
                onConfirm: onConfirm,
            )
        case .stopAndDelete:
            presenter.presentConfirmation(
                title: "Delete Conversation?",
                message: children > 0
                    ? String.LocalizationValue("“\(name)” is still working. It will be stopped, then deleted with the chats it opened and their messages. This cannot be undone.")
                    : String.LocalizationValue("“\(name)” is still working. It will be stopped, then deleted with its messages. This cannot be undone."),
                confirmTitle: "Stop and Delete",
                destructive: true,
                onConfirm: onConfirm,
            )
        }
    }

    /// Stops it if it is working by then, as Stop does, closes its session,
    /// removes its history and leaves the page to what is picked next. A
    /// stop that fails leaves the run to the close, which ends it too.
    private func delete(_ id: UUID) {
        Task {
            if runtime.records[id]?.summary.isWorking == true {
                try? await runtime.stop(id)
            }
            do {
                try await runtime.delete(id)
                if selectedID == id {
                    selectedID = nil; onSelect?(nil, false)
                }
                refresh()
            } catch { presentNotice(title: "Unable to Delete Chat", message: error.readableMessage) }
        }
    }

    /// Pinned, then Today, Yesterday, the weekday within the week, then the date.
    private static func title(for section: Section) -> String {
        switch section {
        case .active: return String(localized: "Active in other projects")
        case .pinned: return String(localized: "Pinned")
        case .day: break
        }
        let now = Date()
        guard case let .day(day) = section else { return String(localized: "Pinned") }
        let calendar = Calendar.current
        if calendar.isDateInToday(day) || calendar.isDateInYesterday(day) {
            return relativeDayFormatter.string(from: day)
        }
        let age = calendar.dateComponents([.day], from: day, to: calendar.startOfDay(for: now)).day ?? .max
        if age < 7 {
            return day.formatted(dayHeading.weekday(.wide))
        }
        if calendar.isDate(day, equalTo: now, toGranularity: .year) {
            return day.formatted(dayHeading.month(.abbreviated).day())
        }
        return day.formatted(dayHeading.year().month(.abbreviated).day())
    }

    // MARK: - The project

    private func showProject() {
        title = project?.displayTitle ?? String(localized: "Apelin")
        projectMenuButton.image = project.flatMap { ProjectIcon.menuImage(for: $0) } ?? UIImage(systemName: "folder")
        projectMenuButton.accessibilityValue = project?.displayTitle ?? String(localized: "General Chat")
    }

    private func projectActiveChatTitle(for projectName: String?) -> String? {
        runtime.summaries.first(where: { $0.projectName == projectName })?.title
    }

    /// The projects to switch to, the open one ticked: the newest at the
    /// top and the rest under More Projects (`ProjectMenuOrder`), then
    /// the picker, which also makes a new one.
    private func projectMenu() -> UIMenu {
        let open = project?.name
        let byName = Dictionary(projects.map { ($0.name, $0) }) { first, _ in first }
        let order = ProjectMenuOrder.split(
            projects.map(\.name),
            created: byName.compactMapValues(\.created),
            chats: runtime.summaries,
            open: open,
        )
        let switchAction = { (name: String) -> UIKit.UIAction? in
            guard let candidate = byName[name] else { return nil }
            return UIKit.UIAction(
                title: candidate.displayTitle,
                subtitle: self.projectActiveChatTitle(for: name),
                state: name == open ? .on : .off,
            ) { [weak self] _ in
                self?.switchProject(to: candidate)
            }
        }
        var switches: [UIMenuElement] = order.top.compactMap(switchAction)
        if !order.more.isEmpty {
            switches.append(UIMenu(
                title: String(localized: "More Projects"),
                children: order.more.compactMap(switchAction),
            ))
        }
        let general = UIKit.UIAction(
            title: String(localized: "General Chat"),
            subtitle: self.projectActiveChatTitle(for: nil),
            state: project == nil ? .on : .off,
        ) { [weak self] _ in self?.switchProject(to: nil) }
        let allProjects = UIKit.UIAction(title: String(localized: "All Projects…")) { [weak self] _ in
            self?.openProjectPicker()
        }
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: [general]),
            UIMenu(options: .displayInline, children: switches),
            UIMenu(options: .displayInline, children: [allProjects]),
        ])
    }

    @objc private func projectsChanged() {
        Task { await refreshProjects() }
    }

    private func refreshProjects() async {
        do {
            projects = try await ProjectSummary.load()
            // A project whose folder went takes its conversations, and the
            // sidebar leaves it for General Chat, as Delete in All Projects does.
            let deleted = await runtime.forgetDeletedProjects()
            if let name = project?.name, deleted.contains(name) {
                switchProject(to: nil)
            } else if let name = project?.name, let resolved = projects.first(where: { $0.name == name }),
                      resolved != project
            {
                project = resolved
            } else if let name = UserDefaults.standard.string(forKey: "chat.selectedProject"),
                      let saved = projects.first(where: { $0.name == name }), project == nil
            {
                project = saved
            }
            showProject()
            if !hasLoadedProjects {
                hasLoadedProjects = true
                onProjectsLoaded?()
            }
        } catch { presentNotice(title: "Projects Unavailable", message: error.readableMessage) }
    }

    private func openNewProject() {
        let page = NewProjectController()
        page.onCreate = { [weak self] project, firstPrompt in
            self?.openCreatedProject(project, firstPrompt: firstPrompt)
        }
        presentPageAsFormSheet(page)
    }

    /// Opens a project just made on a new conversation, which sends
    /// `firstPrompt` when there is one.
    func openCreatedProject(_ project: ProjectSummary, firstPrompt: String? = nil) {
        projects.removeAll { $0.name == project.name }
        projects.append(project)
        self.project = project
        startNewChat()
        if let firstPrompt {
            onSendPrompt?(firstPrompt)
        }
    }

    /// A swipe left on empty space or the project name: as a drawer it puts
    /// the sidebar away, beside the page it opens the project list as before.
    @objc private func openProjectPickerBySwipe() {
        if isInDrawer {
            onCloseDrawer?()
            return
        }
        openProjectPicker()
    }

    @objc private func openSettingsByEdgePan(_ pan: UIScreenEdgePanGestureRecognizer) {
        guard pan.state == .ended, view.window != nil else { return }
        let travel = pan.translation(in: view).x
        guard travel > 40 || pan.velocity(in: view).x > 300 else { return }
        presentSettings()
    }

    private func presentSettings() {
        guard presentedViewController == nil, view.window != nil else { return }
        presentPageAsFormSheet(SettingsViewController())
    }

    private func openProjectPicker() {
        let picker = ProjectPickerController(projects: projects, current: project?.name)
        connect(picker)
        if let nav = navigationController {
            nav.pushViewController(picker, animated: true)
        } else {
            presentPageAsFormSheet(picker)
        }
    }
}

extension SidebarController: UIGestureRecognizerDelegate {
    /// The leading-edge pan is the drawer's, and does nothing beside a page.
    func gestureRecognizerShouldBegin(_: UIGestureRecognizer) -> Bool {
        isInDrawer
    }
}

extension SidebarController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        let text = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespaces)
        guard text != query else { return }
        query = text
        pacing.begin()
        scanContents(for: text)
        applySnapshot()
    }
}

extension SidebarController: UITableViewDelegate {
    /// Keep empty groups available as move destinations without showing a
    /// heading or leaving a gap in the list.
    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        tableView.numberOfRows(inSection: section) == 0 ? .leastNormalMagnitude : UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        tableView.numberOfRows(inSection: section) == 0 ? .leastNormalMagnitude : UITableView.automaticDimension
    }

    /// Again on the row already picked, which puts a drawer away.
    func tableView(_: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard let id = dataSource.itemIdentifier(for: indexPath), let summary = chat(id) else { return }
        selectedID = id
        let otherProject = projects.first { $0.name == summary.projectName }
        if let otherProject, otherProject.name != project?.name {
            project = otherProject
        }
        applySnapshot()
        onSelect?(summary, true)
    }

    // MARK: Pin, stop and delete

    func tableView(
        _: UITableView,
        leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath,
    ) -> UISwipeActionsConfiguration? {
        guard let id = dataSource.itemIdentifier(for: indexPath), let chat = chat(id) else { return nil }
        let actions = ChatRowAction.leadingSwipe(for: chat).map { swipeAction($0, for: id) }
        // no action at all, rather than an empty configuration, which would
        // still reserve the swipe for a row that offers nothing
        return actions.isEmpty ? nil : UISwipeActionsConfiguration(actions: actions)
    }

    /// Never nil, which would put UIKit's default Delete on the row, one
    /// that does nothing here.
    func tableView(
        _: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath,
    ) -> UISwipeActionsConfiguration? {
        guard let id = dataSource.itemIdentifier(for: indexPath), let chat = chat(id) else {
            return UISwipeActionsConfiguration(actions: [])
        }
        let rowActions = chat.isWorking
            ? [ChatRowAction.delete, .stop]
            : ([ChatRowAction.delete] + (runtime.canCompact(id) ? [.fork] : []))
        let actions = UISwipeActionsConfiguration(
            actions: rowActions.map { swipeAction($0, for: id) },
        )
        // a full swipe deletes one at rest; one that works keeps Stop beside Delete
        actions.performsFirstActionWithFullSwipe = !chat.isWorking
        return actions
    }

    private func swipeAction(_ action: ChatRowAction, for id: UUID) -> UIContextualAction {
        switch action {
        case .pin, .unpin:
            let pin = UIContextualAction(
                style: .normal,
                title: action == .unpin ? String(localized: "Unpin") : String(localized: "Pin"),
            ) { [weak self] _, _, completion in
                // the swipe's own transaction has to end for the row to settle
                completion(true)
                DispatchQueue.main.async { [weak self] in self?.togglePin(id) }
            }
            pin.image = UIImage(systemName: action == .unpin ? "pin.slash.fill" : "pin.fill")
            pin.backgroundColor = .systemOrange
            return pin
        case .stop:
            let stop = UIContextualAction(
                style: .normal,
                title: String(localized: "Stop"),
            ) { [weak self] _, _, completion in
                completion(true)
                self?.stop(id)
            }
            stop.image = UIImage(systemName: "stop.fill")
            stop.backgroundColor = .darkGray
            return stop
        case .fork:
            let forked = UIContextualAction(
                style: .normal,
                title: String(localized: "Fork"),
            ) { [weak self] _, _, completion in
                completion(true)
                self?.forkChat(id)
            }
            forked.image = UIImage(systemName: "arrow.turn.right.up")
            forked.backgroundColor = .systemIndigo
            return forked
        case .delete:
            let delete = UIContextualAction(
                style: .destructive,
                title: String(localized: "Delete"),
            ) { [weak self] _, _, completion in
                // The snapshot removes the row only after deletion succeeds.
                completion(false)
                self?.delete(id, from: .sidebarRow)
            }
            delete.image = UIImage(systemName: "trash.fill")
            return delete
        }
    }

    /// A swipe that ends after the list changed under it, as deleting the
    /// picked conversation does, leaves no row highlighted.
    func tableView(_: UITableView, didEndEditingRowAt _: IndexPath?) {
        applySnapshot()
    }

    /// The swipes' actions, for a long press and a pointer.
    func tableView(
        _: UITableView,
        contextMenuConfigurationForRowAt indexPath: IndexPath,
        point _: CGPoint,
    ) -> UIContextMenuConfiguration? {
        guard let id = dataSource.itemIdentifier(for: indexPath), let chat = chat(id) else { return nil }
        let runtime = self.runtime!
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: (
                chat.isWorking ? [ChatRowAction.stop] : (chat.isPinned ? [ChatRowAction.unpin] : [ChatRowAction.pin])
            + (runtime.canCompact(id) ? [ChatRowAction.fork] : [])
            + [ChatRowAction.delete]
            ).compactMap { self?.menuAction($0, for: id) })
        }
    }

    private func menuAction(_ action: ChatRowAction, for id: UUID) -> UIKit.UIAction {
        switch action {
        case .pin, .unpin:
            UIKit.UIAction(
                title: action == .unpin ? String(localized: "Unpin") : String(localized: "Pin"),
                image: UIImage(systemName: action == .unpin ? "pin.slash" : "pin"),
            ) { [weak self] _ in self?.togglePin(id) }
        case .stop:
            UIKit.UIAction(
                title: String(localized: "Stop"),
                image: UIImage(systemName: "stop.fill"),
            ) { [weak self] _ in self?.stop(id) }
        case .fork:
            UIKit.UIAction(
                title: String(localized: "Fork"),
                image: UIImage(systemName: "arrow.turn.right.up"),
            ) { [weak self] _ in self?.forkChat(id) }
        case .delete:
            UIKit.UIAction(
                title: String(localized: "Delete"),
                image: UIImage(systemName: "trash"),
                attributes: .destructive,
            ) { [weak self] _ in self?.delete(id, from: .sidebarRow) }
        }
    }
}

/// A diffable table data source whose rows can be swiped: UIKit offers a
/// row's swipe actions only when its data source calls it editable, and a
/// diffable one says no unless it is told otherwise. Xrash's, with each
/// section's header title from `sectionTitle`.
final class SwipeableTableDataSource<Section: Hashable, Item: Hashable>:
    UITableViewDiffableDataSource<Section, Item>
{
    var sectionTitle: ((Section) -> String?)?

    override func tableView(_: UITableView, canEditRowAt _: IndexPath) -> Bool {
        true
    }

    override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
        sectionIdentifier(for: section).flatMap { sectionTitle?($0) }
    }
}
