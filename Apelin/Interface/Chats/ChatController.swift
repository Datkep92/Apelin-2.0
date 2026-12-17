import AlertController
import ApelinProtocol
import ListViewKit
import SnapKit
import SPIndicator
import UIKit

/// The conversation page, the detail column's root while one is picked.
/// There is one, made once: picking another conversation hands it that
/// conversation (`use(_:)`), which rolls the title on the bar to the new
/// name, replaces the message list and restores that conversation’s draft.
/// Each conversation gets a fresh list and its own scrolling state.
///
/// The messages fill the page across its safe area; the composer sits at
/// its foot, on the keyboard when it is up, no wider than 750 pt and centred
/// in the safe area, and the list scrolls clear of it. Each side keeps its
/// own inset: a vertical bar (iPhone Duo) takes one side and not the other.
final class ChatController: UIViewController {
    /// The conversation shown, nil until the first is picked.
    private(set) var chat: ChatSummary?

    var runtime: ChatRuntime!
    /// Delete Conversation… in the `…` menu: the sidebar asks and deletes,
    /// as its own Delete does.
    var onDelete: ((UUID) -> Void)?
    /// The bar's magnifier: look for words inside every conversation of every
    /// project, not just the one on screen (`ChatContentSearchController`).
    var onSearchContent: (() -> Void)?
    private let titleView = ChatTitleView()
    /// A compact gateway indicator: a tinted dot, or a spinner while updating.
    private var gatewayDot: UIImageView?
    private var gatewaySpinner: UIActivityIndicatorView?
    private var gatewayRunning = false
    private var gatewayUpdating = false
    private var messageList = ListView<ChatMessage>()
    private let composer = ComposerView()
    /// Behind the composer and down past the page's edge, so the list does
    /// not show beside or under it, with a hairline along its top.
    private let composerBackground = UIView()
    private let composerSeparator = UIView()
    private let topBlur = ChatTopBlurView()
    private let latestMessageButton = UIButton(type: .system)
    /// The plan bar, above the composer and below the conversation: the plan
    /// the agent is on, and the controls for it.
    private let planBar = ChatPlanBar()
    /// The height the plan bar is being given, so a refresh that changed
    /// nothing leaves the list alone.
    private var planHeight: CGFloat = 0
    private var planBarHeightConstraint: Constraint?
    // FORK-PERSONALISATION: thẻ "Việc còn lại" (danh sách việc của phiên) (owner, 2026-12-10)
    /// The to-do card, above the plan bar: the list of work that outlives the
    /// turn, drawn from the session's `todo` events and with no controls of
    /// its own. Separated from the plan bar, which is the bar of the run now.
    private let todoCard = ChatTodoCard()
    /// The height the to-do card is being given, so a refresh that changed
    /// nothing leaves the list alone.
    private var todoHeight: CGFloat = 0
    private var todoCardHeightConstraint: Constraint?
    // FORK-PERSONALISATION: khối web trong màn chat (owner, 10/12/2026)
    /// The web block, above the plan bar and under the to-do card: the page an
    /// agent opened in this chat, with Stop and Close. One view holding one
    /// `WKWebView`, drawn by `ChatWebBlockCard` and driven by `WebPanelMailbox`.
    private let webCard = ChatWebBlockCard()
    /// The height the web block is being given, so a refresh that changed
    /// nothing leaves the list alone.
    private var webHeight: CGFloat = 0
    private var webCardHeightConstraint: Constraint?
    private weak var tracePage: TraceController?
    /// Builds the rows again once a running turn has gone quiet.
    private let quietWatch = ChatQuietWatch()

    /// The shown conversation's rows as last applied.
    private var messages: [ChatMessage] = []
    /// The message the shown conversation's latest turn started with; a
    /// different one starts a new turn.
    private var turnMessage: UUID?
    /// The turn whose output the list follows (`TurnFollowing`): nil once
    /// a fast reply has brought its message to the top of the visible area,
    /// or the reader dragged, until the next turn.
    private var followedTurn: UUID?
    /// How fast the followed turn's reply streams.
    private var turnPace = TurnFollowing.Pace()
    /// The request the composer shows in place of the input, and the
    /// conversation its Stop stops. Each change to either lays the whole
    /// window out on the composer's spring, so the composer is told only of
    /// a change, never again on every streamed batch.
    private var shownApproval: ChatMessage?
    /// A root request whose owner check is on screen: a second tap on
    /// Approve does not ask again.
    private var checkingOwner: UUID?
    private var stoppableChat: UUID?
    /// Whether the model bar shows the Retry now, so a
    /// refresh that changes nothing does not relayout the bar.
    private var showsRetry = false
    /// The model the bar names, so a refresh that changed nothing does not
    /// rebuild its menus; a retry names another model.
    private var shownModel: ComposerModelSelection?
    /// While `use(_:)` swaps another conversation in: nothing animates, and
    /// the list's opening scroll waits for its rows.
    private var isSwitchingChat = false
    /// The keyboard waits for the page to be on screen (`beginTyping`).
    private var typesOnAppear = false
    /// Conversations whose queued messages went back to the composer, said
    /// once the reader sees them (`sayUnsent`).
    private var unsent: [UUID: (messages: Int, attachmentsLeftOut: Int)] = [:]
    private var needsInitialScroll = false
    private var htmlFileWatchTimer: Timer?
    private var lastHTMLFileModification: Date?
    private var seenToolMessageIDs: Set<UUID> = []
    private var lastAutoPreviewedPath: String?
    /// Whether the reader was at the latest message when the page last
    /// changed width — the sidebar opening or closing. The rows wrap again
    /// and the content's height changes under the list, so the list is put
    /// back at its end, and kept there as the rows above are measured again,
    /// until the reader drags it.
    private var holdsLatestMessage = false
    /// Where a reader elsewhere in the conversation was when the page last
    /// changed width: the row at the top of what they saw, under the bar,
    /// and how far into it. The rows wrap again, and a long reply grows or
    /// shrinks around the line the reader was on, so the list is put back
    /// at the same point in that row rather than at the same offset.
    private var readingPlace: (row: ChatMessage.ID, fraction: CGFloat)?
    private var lastLayoutWidth: CGFloat = 0
    private var modelLoader: Task<Void, Never>?
    private var tuningLoader: Task<Void, Never>?
    private var selectionCheck: Task<Void, Never>?
    private var attachmentImport: ComposerAttachmentImport?
    private var modelButton: UIButton {
        composer.modelBar.button
    }

    /// The configurations the composer may send with, as last listed: signed
    /// in and enabled, each with the models it offers. The key row reads
    /// them, so a switch knows the other keys of the Base URL without a
    /// second round trip.
    private var keyOptions: [AgentAccount] = []

    private var attachmentHeightLimit: CGFloat {
        (view.window?.bounds.height ?? view.bounds.height) * 0.3
    }

    /// The scale a message row measures and lays out its images at.
    private var displayScale: CGFloat {
        (view.window ?? view).traitCollection.displayScale
    }

    init() {
        super.init(nibName: nil, bundle: nil)
        navigationItem.titleView = titleView
        navigationItem.largeTitleDisplayMode = .never
        let gateway = makeGatewayButton()
        navigationItem.leftBarButtonItem = gateway
        refreshGatewayStatus()
        let more = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: nil)
        more.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self, weak more] completion in
            guard let self, let more, let chat else { completion([]); return }
            ChatActions.menu(
                for: chat,
                runtime: runtime,
                from: self,
                anchor: more,
                onPrepareDistribution: { [weak self] prompt in self?.sendPrompt(prompt) },
                onDelete: { [weak self] id in self?.onDelete?(id) },
                completion: completion,
            )
        }])
        more.accessibilityLabel = String(localized: "More")
        let search = UIBarButtonItem(
            image: UIImage(systemName: "magnifyingglass"),
            style: .plain,
            target: self,
            action: #selector(searchChatContents)
        )
        search.accessibilityLabel = String(localized: "Search chats")
        navigationItem.rightBarButtonItems = [more, search]
    }

    @objc private func searchChatContents() {
        onSearchContent?()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init()")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .pageBackground

        replaceMessageList()
        view.addSubview(topBlur)

        composerBackground.backgroundColor = .pageBackground
        composerSeparator.backgroundColor = .separator
        composerBackground.addSubview(composerSeparator)
        composerSeparator.snp.makeConstraints { make in
            make.leading.top.trailing.equalToSuperview()
            make.height.equalTo(1 / max(traitCollection.displayScale, 1))
        }
        view.addSubview(composerBackground)

        composer.delegate = self
        composer.approvalSection.onDecision = { [weak self] request, decision in
            guard let self, let chat else { return }
            Task { await self.decide(request, decision, in: chat.id) }
        }
        composer.quickReplySection.onReply = { [weak self] text in
            self?.sendPrompt(text)
        }
        composer.modelBar.onEffortChanged = { ComposerModelPreferences.effort = $0 }
        composer.modelBar.onTierChanged = { ComposerModelPreferences.tier = $0 }
        composer.modelBar.onKeyChanged = { [weak self] account in self?.switchKey(to: account) }
        composer.modelBar.onRetry = { [weak self] in
            guard let id = self?.chat?.id else { return }
            Task { await self?.runtime.retryFailedMessage(id) }
        }
        composer.modelBar.onModelsTapped = { [weak self] in self?.showModelActivation() }
        composer.modelBar.onConfigTapped = { [weak self] in self?.showModelTuning() }
        composer.modelBar.onContextTapped = { [weak self] in self?.showChatContext() }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(updateModelSelection),
            name: .composerModelSelectionChanged,
            object: nil,
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(enabledModelsChanged),
            name: .enabledModelsChanged,
            object: nil,
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(withdrawNotifications),
            name: UIApplication.didBecomeActiveNotification,
            object: nil,
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(sayUnsent),
            name: UIApplication.didBecomeActiveNotification,
            object: nil,
        )
        updateModelSelection()
        modelButton.addAction(UIAction { [weak self] _ in self?.showModelPicker() }, for: .touchUpInside)
        view.addSubview(composer)
        composer.snp.makeConstraints { make in
            if #available(iOS 17.0, *) {
                // Above a keyboard, the gap the bands keep between
                // themselves; without one, the safe area's own edge.
                view.keyboardLayoutGuide.usesBottomSafeArea = false
                make.bottom.lessThanOrEqualTo(view.keyboardLayoutGuide.snp.top).offset(-composer.spacing)
                make.bottom.lessThanOrEqualTo(view.safeAreaLayoutGuide)
                make.bottom.equalTo(view.safeAreaLayoutGuide).priority(.high)
            } else {
                make.bottom.equalTo(view.keyboardLayoutGuide.snp.top)
            }
            // Centred in the safe area, not on the page: a vertical bar
            // insets one side only, and centring on the page would take the
            // same width off the other side as well.
            make.centerX.equalTo(view.safeAreaLayoutGuide)
            make.width.lessThanOrEqualTo(750)
            make.leading.greaterThanOrEqualTo(view.safeAreaLayoutGuide)
            make.trailing.lessThanOrEqualTo(view.safeAreaLayoutGuide)
            make.width.equalTo(view.safeAreaLayoutGuide).priority(.low)
        }
        composerBackground.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            // past the bottom, for the keyboard's bounce
            make.bottom.equalToSuperview().offset(128)
            make.top.equalTo(composer.snp.top).offset(-4)
        }

        planBar.onAction = { [weak self] action in
            guard let self, let id = chat?.id else { return }
            Task { await self.runtime.applyPlan(action, to: id) }
        }
        planBar.onStepDetail = { [weak self] step, number in
            self?.showPlanStep(step, number: number)
        }
        planBar.onHeightChange = { [weak self] in
            guard let self else { return }
            setPlanBarHeight(planBar.preferredHeight)
        }
        planBar.isHidden = true
        view.addSubview(planBar)
        planBar.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            // directly on the composer's background, so its hairline is the
            // composer's upper edge and the list is inset by its height
            make.bottom.equalTo(composerBackground.snp.top)
            planBarHeightConstraint = make.height.equalTo(0).constraint
        }

        // FORK-PERSONALISATION: khối web trong màn chat (owner, 10/12/2026)
        // The web block goes in before the to-do card: that card hangs off
        // this one's top, and a constraint needs both views in the tree.
        webCard.onHeightChange = { [weak self] in
            guard let self else { return }
            setWebHeight(webCard.preferredHeight)
        }
        webCard.onClose = { WebPanelMailbox.shared.hideFromReader() }
        webCard.isHidden = true
        view.addSubview(webCard)
        webCard.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            // directly on the plan bar, under the to-do card
            make.bottom.equalTo(planBar.snp.top)
            webCardHeightConstraint = make.height.equalTo(0).constraint
        }
        WebPanelMailbox.shared.configure(runtime: runtime, card: webCard)
        WebPanelMailbox.shared.onStateChange = { [weak self] in self?.showWeb() }
        WebPanelMailbox.shared.start()

        todoCard.onHeightChange = { [weak self] in
            guard let self else { return }
            setTodoHeight(todoCard.preferredHeight)
        }
        todoCard.isHidden = true
        view.addSubview(todoCard)
        todoCard.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            // directly on the web block, so the cards stack above the composer
            make.bottom.equalTo(webCard.snp.top)
            todoCardHeightConstraint = make.height.equalTo(0).constraint
        }

        var latestConfiguration: UIButton.Configuration
        if #available(iOS 26, *) {
            latestConfiguration = .glass()
        } else {
            latestConfiguration = .plain()
            latestConfiguration.background.customView = UIVisualEffectView(
                effect: UIBlurEffect(style: .systemMaterial),
            )
        }
        latestConfiguration.image = UIImage(systemName: "chevron.down")
        latestConfiguration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            pointSize: 17,
            weight: .semibold,
        )
        latestConfiguration.baseForegroundColor = .label
        latestConfiguration.cornerStyle = .capsule
        latestMessageButton.configuration = latestConfiguration
        latestMessageButton.accessibilityLabel = String(localized: "Scroll to latest message")
        latestMessageButton.isHidden = true
        latestMessageButton.alpha = 0
        latestMessageButton.addAction(UIAction { [weak self] _ in
            self?.revealLatestMessage()
        }, for: .touchUpInside)
        view.addSubview(latestMessageButton)
        latestMessageButton.snp.makeConstraints { make in
            make.centerX.equalTo(view.safeAreaLayoutGuide)
            make.bottom.equalTo(todoCard.snp.top).offset(-8)
            make.size.equalTo(44)
        }
    }

    private func replaceMessageList() {
        let contentInset = messageList.contentInset
        let indicatorInset = messageList.verticalScrollIndicatorInsets
        messageList.delegate = nil
        messageList.layer.mask = nil
        messageList.removeFromSuperview()
        messageList = ListView<ChatMessage>()
        messageList.frame = messageListFrame
        messageList.contentInset = contentInset
        messageList.verticalScrollIndicatorInsets = indicatorInset
        messageList.backgroundColor = .clear
        messageList.keyboardDismissMode = .interactive
        messageList.delegate = self
        messageList.rows {
            ListRow(ChatActivityRow.self)
                .when { $0.role.isActivity }
                .height { message, context in ChatActivityRow.height(for: message, width: context.width) }
                .configure { [weak self] row, message, _ in
                    row.show(message)
                    row.onToggle = { [weak self] in
                        guard let self else { return }
                        if case .thinking = message.role {
                            let page = TraceController(message: message)
                            tracePage = page
                            presentPageAsFormSheet(page)
                        }
                    }
                }
            ListRow(ChatCompactionRow.self)
                .when { $0.role == .compaction }
                .height { message, context in ChatCompactionRow.height(for: message, width: context.width) }
                .configure { [weak self] row, message, _ in
                    row.show(message)
                    row.onOpen = { [weak self] in
                        self?.presentPageAsFormSheet(ChatCompactionController(summary: message.text))
                    }
                }
            ListRow(ChatMessageRow.self)
                .height { [weak self] message, context in
                    ChatMessageRow.height(
                        for: message,
                        width: context.width,
                        maximumAttachmentHeight: self?.attachmentHeightLimit ?? 0,
                        displayScale: self?.displayScale ?? 0,
                    )
                }
                .configure { [weak self] row, message, _ in
                    let chatID = self?.chat?.id
                    row.attachmentHeightLimit = self?.attachmentHeightLimit ?? 0
                    row.displayScale = self?.displayScale ?? 0
                    row.show(message, isStreaming: self?.chat?.isWorking == true)
                    row.onLongPress = { [weak self] message in self?.messageActions(message) }
                    row.onDoubleTap = { [weak self] message in self?.copyMessage(message) }
                    row.onCopy = { [weak self] message in self?.copyMessage(message) }
                    row.onResend = { [weak self] message in self?.sendAgain(message) }
                    // FORK-PERSONALISATION: gửi ngay trên tin đang chờ (owner, 12/12/2026)
                    row.onSendNow = { [weak self] message in self?.sendNowInNewChat(message) }
                    row.onAttachmentLayoutChanged = { [weak self] in
                        guard let self, chat?.id == chatID else { return }
                        messageList.reconfigureRow(with: message.id)
                        messageList.invalidateLayout(forRowWith: message.id)
                    }
                    row.onPreview = { [weak self] item in self?.onComposerPreviewAttachment(item) }
                    row.onPreviewImages = { [weak self] images, selectedID in
                        do {
                            try self?.present(
                                ComposerAttachmentPreview(attachments: images, selectedID: selectedID),
                                animated: true,
                            )
                        } catch {
                            self?.presentNotice(title: "Unable to Preview Attachment", message: error.readableMessage)
                        }
                    }
                    row.onOpenURL = { url in
                        CaptureOpener.open(url)
                    }
                }
        }
        view.insertSubview(messageList, at: 0)
        // The composer is another overlay; explicitly identify the list
        // whose scroll position drives the navigation bar's edge treatment.
        setContentScrollView(messageList, for: .top)
        if #available(iOS 26, *) {
            messageList.topEdgeEffect.isHidden = true
        }
        // Top to bottom of the page, so it scrolls under the bar and the
        // composer, but side to side only across the safe area: a row lays
        // itself out across the list's whole width, and a vertical bar's
        // strip is the bar's. The margins inside it still scroll.
        messageList.snp.makeConstraints { make in
            make.top.bottom.equalToSuperview()
            make.leading.trailing.equalTo(view.safeAreaLayoutGuide)
        }
    }

    /// Where the constraints put the list: the page, less the safe area's
    /// sides.
    private var messageListFrame: CGRect {
        let insets = view.safeAreaInsets
        return view.bounds.inset(by: UIEdgeInsets(top: 0, left: insets.left, bottom: 0, right: insets.right))
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if typesOnAppear {
            typesOnAppear = false
            composer.beginEditing()
        }
        sayUnsent()
        startHTMLFileWatch()
        refreshGatewayStatus()
    }

    @objc private func gatewayButtonTapped() {
        guard !gatewayUpdating else { return }
        gatewayUpdating = true
        let target = !gatewayRunning
        gatewayDot?.isHidden = true
        gatewaySpinner?.isHidden = false
        gatewaySpinner?.startAnimating()
        Task { [weak self] in
            guard let self else { return }
            do {
                try await ApelinService.app.gatewaySetEnabled(target)
                await self.refreshGatewayStatus()
            } catch {
                await MainActor.run {
                    let alert = UIAlertController(
                        title: String(localized: "Gateway"),
                        message: error.readableMessage,
                        preferredStyle: .alert,
                    )
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(alert, animated: true)
                }
            }
            await MainActor.run {
                self.gatewayUpdating = false
                self.updateGatewayUI()
            }
        }
    }

    private func refreshGatewayStatus() {
        Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await ApelinService.app.gatewayStatus()
                await MainActor.run {
                    // The switch controls the gateway process: a process that is
                    // there but not answering stays on so it can be turned off.
                    self.gatewayRunning = response.record.state != .khong_chay
                    self.updateGatewayUI()
                }
            } catch {
                await MainActor.run { self.updateGatewayUI() }
            }
        }
    }

    private func updateGatewayUI() {
        gatewayDot?.tintColor = gatewayRunning ? .systemGreen : .secondaryLabel
        gatewaySpinner?.isHidden = true
        gatewayDot?.isHidden = gatewayUpdating
    }

    private func makeGatewayButton() -> UIBarButtonItem {
        let imageView = UIImageView(image: UIImage(systemName: "circle.fill")?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 10, weight: .regular)) ?? UIImage(systemName: "circle.fill"))
        imageView.tintColor = .secondaryLabel
        imageView.isAccessibilityElement = false
        gatewayDot = imageView

        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.isAccessibilityElement = false
        spinner.isHidden = true
        gatewaySpinner = spinner

        let container = UIStackView(arrangedSubviews: [imageView, spinner])
        container.axis = .horizontal
        container.alignment = .center
        container.isUserInteractionEnabled = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(gatewayButtonTapped))
        container.addGestureRecognizer(tap)
        container.accessibilityLabel = "Gateway"
        container.accessibilityHint = "Tap to toggle gateway"
        return UIBarButtonItem(customView: container)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        htmlFileWatchTimer?.invalidate()
        htmlFileWatchTimer = nil
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // read before the list takes the new width
        let width = messageListFrame.width
        guard width != lastLayoutWidth else { return }
        if lastLayoutWidth > 0, !needsInitialScroll {
            if distanceFromLatestMessage <= 2 {
                holdsLatestMessage = true
            } else if !holdsLatestMessage, readingPlace == nil {
                readingPlace = currentReadingPlace()
            }
        }
        lastLayoutWidth = width
    }

    /// The row the line under the bar crosses, and the fraction of its
    /// height above that line.
    private func currentReadingPlace() -> (row: ChatMessage.ID, fraction: CGFloat)? {
        let line = messageList.contentOffset.y + messageList.adjustedContentInset.top
        for index in messageList.indicesForVisibleRows.sorted() {
            let frame = messageList.rectForRow(at: index)
            guard frame.height > 0, frame.maxY > line else { continue }
            let fraction = min(max((line - frame.minY) / frame.height, 0), 1)
            return (messageList.content[index].id, fraction)
        }
        return nil
    }

    /// Puts the reader back on the line `readingPlace` kept, now that the
    /// rows have their new width.
    private func restoreReadingPlace() {
        guard let place = readingPlace else { return }
        readingPlace = nil
        guard !messageList.isTracking, !messageList.isDecelerating else { return }
        messageList.layoutIfNeeded()
        let frame = messageList.rectForRow(with: place.row)
        guard frame.height > 0 else { return }
        let line = frame.minY + place.fraction * frame.height
        let target = min(
            max(line - messageList.adjustedContentInset.top, messageList.minimumContentOffset.y),
            messageList.maximumContentOffset.y,
        )
        guard abs(target - messageList.contentOffset.y) > 0.5 else { return }
        // inside the sidebar's animation the list rides it, as the latest
        // message does (`holdLatestMessage`)
        messageList.contentOffset = CGPoint(x: messageList.contentOffset.x, y: target)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateMessageListInsets()
        // Not while `use(_:)` is still swapping the conversation in:
        // restoring its draft lays the window out before its rows are in the
        // list, and a pass then would find the new list empty, take that for
        // its end, and leave the page where the estimated heights put the
        // end — a long chat's middle. `use(_:)` asks for the pass after.
        if needsInitialScroll, !isSwitchingChat, view.window != nil, messageList.bounds.width > 0,
           messageList.bounds.height > 0
        {
            needsInitialScroll = false
            // The list measures newly visible rows during layout. Settle
            // those measurements at the end too, before the page is revealed.
            // Each advancing pass measures another row. A clamp or an
            // asynchronous attachment must not keep the main thread here;
            // leave the request pending for its next real layout instead.
            for _ in 0 ... messageList.content.count {
                let previousOffset = messageList.contentOffset.y
                let previousEnd = messageList.maximumContentOffset.y
                messageList.scrollToBottom(animated: false)
                messageList.layoutIfNeeded()
                if abs(messageList.contentOffset.y - messageList.maximumContentOffset.y) <= 0.5 {
                    break
                }
                if abs(messageList.contentOffset.y - previousOffset) <= 0.5,
                   abs(messageList.maximumContentOffset.y - previousEnd) <= 0.5
                {
                    break
                }
            }
            needsInitialScroll = abs(messageList.contentOffset.y - messageList.maximumContentOffset.y) > 0.5
        }
        if holdsLatestMessage {
            messageList.layoutIfNeeded()
            holdLatestMessage()
        } else {
            restoreReadingPlace()
        }
        updateLatestMessageButton()
        topBlur.frame = CGRect(
            x: 0,
            y: 0,
            width: view.bounds.width,
            height: min(view.bounds.height, view.safeAreaInsets.top + 20),
        )
    }

    /// Shows `chat`. The same conversation again only takes its new name;
    /// another one also swaps the messages and the draft.
    func use(_ chat: ChatSummary) {
        loadViewIfNeeded()
        let previous = self.chat
        self.chat = chat
        if let stored = runtime.modelSelection(for: chat.id) {
            ComposerModelSelection.current = stored
        }
        ConversationNotices.shared.withdraw(session: runtime.records[chat.id]?.sessionID)
        updateModelSelection()
        ensureModelSelection()
        title = chat.displayTitle
        // rolled only on screen; a page coming back shows its name at once
        titleView.setTitle(chat.displayTitle, animated: previous != nil && view.window != nil)
        guard previous?.id != chat.id else { return }
        isSwitchingChat = true
        needsInitialScroll = true
        holdsLatestMessage = false
        readingPlace = nil
        replaceMessageList()

        if let previous {
            runtime.saveDraft(composer.draft, for: previous.id)
        }
        let draft = runtime.records[chat.id]?.draft ?? ComposerDraft()
        composer.restore(draft: draft)
        runtime.loadEventsSyncIfNeeded(chat.id)
        runtime.refreshTodo(for: chat.id)
        messages = runtime.transcript(chat.id).messages
        // A turn still running is followed again, its pace measured afresh.
        turnMessage = TurnFollowing.turnMessage(in: messages)
        followedTurn = runtime.records[chat.id]?.summary.isWorking == true ? turnMessage : nil
        turnPace = TurnFollowing.Pace()
        showTranscript(messages)
        refreshRuntime()
        messageList.scrollToBottom(animated: false)
        updateLatestMessageButton()
        // the opening pass, now that the rows are in (`viewDidLayoutSubviews`)
        isSwitchingChat = false
        view.setNeedsLayout()
        sayUnsent()
    }

    /// Back in front with this conversation on screen: its banners have
    /// said what they had to.
    @objc private func withdrawNotifications() {
        guard let chat, view.window != nil else { return }
        ConversationNotices.shared.withdraw(session: runtime.records[chat.id]?.sessionID)
    }

    func refreshRuntime() {
        guard let chat else { return }
        runtime.loadEventsSyncIfNeeded(chat.id)
        if let summary = runtime.records[chat.id]?.summary {
            self.chat = summary
            if title != summary.displayTitle {
                // a rename, or the agent's title: the back button's too
                title = summary.displayTitle
            }
            titleView.setTitle(summary.displayTitle, animated: view.window != nil)
            showPlan()
            showTodo()
            showWeb()
            let transcript = runtime.transcript(chat.id)
            updateMessages(transcript.messages)
            composer.modelBar.setContext(transcript.contextUsage)
            quietWatch.wake(at: transcript.quietDeadline) { [weak self] in self?.refreshRuntime() }
            if summary.isWorking != chat.isWorking {
                // the session stopped (or came back) with no event that redraws the request
                showApproval(summary.isWorking ? messages.first { $0.role.needsApproval } : nil)
            }
            let stoppable = summary.isWorking ? chat.id : nil
            if stoppable != stoppableChat {
                stoppableChat = stoppable
                composer.modelBar.setOutputCancellation(summary.isWorking ? { [weak self] in
                    guard let self else { return }
                    Task {
                        do { try await self.runtime.stop(chat.id) }
                        catch { self.presentNotice(title: "Unable to Stop", message: error.readableMessage) }
                    }
                } : nil)
            }
            // A retry runs the conversation on the next candidate, and the
            // bar names the one it runs on now.
            if barSelection != shownModel {
                updateModelSelection()
            }
            // a candidate is left to answer the last message's failure again,
            // and nothing is running that a second prompt would join,
            // and no message of the reader's is on its way
            let retryable = !summary.isWorking
                && (runtime.records[chat.id]?.sending ?? []).isEmpty
                && runtime.canRetryFailedMessage(chat.id)
            if retryable != showsRetry {
                showsRetry = retryable
                composer.modelBar.setRetry(retryable)
            }
        }
    }

    /// Sends the reader's decision. Approving a command as root first asks
    /// for Face ID, Touch ID or the passcode (`DeviceOwnerCheck`); when that
    /// does not pass, nothing is sent and the request goes on waiting.
    private func decide(_ request: ChatMessage, _ decision: ApprovalDecision, in chatID: UUID) async {
        var ownerVerified: Bool?
        if decision == .approve, request.runsAsRoot {
            guard checkingOwner == nil else { return }
            checkingOwner = request.id
            let confirmed = await DeviceOwnerCheck.confirm(
                reason: String(localized: "Approve a command that runs as root on this device."),
            )
            checkingOwner = nil
            guard confirmed else {
                SPIndicator.present(
                    title: String(localized: "Not Approved"),
                    message: String(localized: "The request is still waiting."),
                    preset: .error,
                    haptic: .error,
                )
                return
            }
            ownerVerified = true
        }
        do {
            try await runtime.approve(request.id, in: chatID, decision: decision, ownerVerified: ownerVerified)
        } catch {
            presentNotice(title: "Unable to Send Decision", message: error.readableMessage)
        }
    }

    private func showApproval(_ request: ChatMessage?) {
        guard request != shownApproval else { return }
        shownApproval = request
        composer.showApproval(request)
    }

    /// A new user message starts a turn, whose output the list then follows
    /// (`followTurn`), timing its reply as it streams.
    private func updateMessages(_ items: [ChatMessage]) {
        guard messages != items else { return }
        // A compaction's row comes between turns, with none to follow: a
        // reader at the latest message is shown it.
        let revealsCompaction = followedTurn == nil && distanceFromLatestMessage <= 2
            && items.last?.role == .compaction && items.last?.id != messages.last?.id
        messages = items
        autoPreviewCreatedFiles(in: items)
        let message = TurnFollowing.turnMessage(in: items)
        if message != turnMessage {
            turnMessage = message
            followedTurn = message
            turnPace = TurnFollowing.Pace()
        }
        if let followedTurn {
            turnPace.observe(tokens: TurnFollowing.replyTokens(in: items, after: followedTurn), at: CACurrentMediaTime())
        }
        // Quick reply buttons for a question the assistant just asked, or for
        // options the assistant lists in a [[replies: A, B, C]] marker.
        var displayItems = items
        let isWorking = chat?.isWorking ?? false
        let hasApproval = items.contains { $0.role.needsApproval }
        // A message the reader just sent has not been taken up yet, so the
        // previous question's reply buttons must not come back for it.
        let isSending = chat.map { !(runtime.records[$0.id]?.sending ?? []).isEmpty } ?? false
        // Only the assistant message that is still the last word gets reply buttons.
        let lastMeaningfulIsAssistant = items.last(where: { !$0.role.isApproval })?.role == .assistant
        var replies: [String] = []
        if !isWorking && !hasApproval && !isSending && lastMeaningfulIsAssistant,
           let index = items.lastIndex(where: { $0.role == .assistant }) {
            let parsed = QuickReplies.parse(items[index].text)
            displayItems[index].text = parsed.text
            replies = parsed.replies
        }
        showTranscript(displayItems)
        followTurn()
        if revealsCompaction {
            revealLatestMessage()
        }
        updateLatestMessageButton()
        composer.showQuickReplies(replies)
    }

    /// Moves the list with the followed turn's output: to its end while the
    /// reply streams no faster than a reader keeps up with. A faster one is
    /// followed until the turn's message reaches the top of the visible
    /// area, under the bar's blur, and the list then holds still for the
    /// rest of the turn.
    private func followTurn() {
        guard let followed = followedTurn, !messageList.isTracking, !messageList.isDecelerating else { return }
        let animated = !isSwitchingChat && !needsInitialScroll && !UIAccessibility.isReduceMotionEnabled
        let move = TurnFollowing.move(
            pace: turnPace,
            offset: messageList.contentOffset.y,
            latest: messageList.maximumContentOffset.y,
            messageTop: messageList.rectForRow(with: followed).minY,
            topInset: max(messageList.adjustedContentInset.top, topBlur.frame.maxY),
        )
        switch move {
        case .latest:
            messageList.scrollToBottom(animated: animated)
        case let .stop(offset):
            followedTurn = nil
            messageList.setContentOffset(CGPoint(x: messageList.contentOffset.x, y: offset), animated: animated)
        }
    }

    /// Shows the newest content, once: the turn is not followed again.
    private func revealLatestMessage() {
        messageList.scrollToBottom(animated: !UIAccessibility.isReduceMotionEnabled)
        updateLatestMessageButton()
    }

    private func showTranscript(_ items: [ChatMessage]) {
        if let page = tracePage, let message = items.first(where: { $0.id == page.messageID }) {
            page.show(message)
        }
        let visible = items.filter { !$0.role.isApproval }
        messageList.apply(visible, animated: !isSwitchingChat && !UIAccessibility.isReduceMotionEnabled)
        // a request its stopped session left can no longer be answered
        showApproval(chat?.isWorking == true ? items.first { $0.role.needsApproval } : nil)
    }

    @objc private func updateModelSelection() {
        let selection = barSelection
        shownModel = selection
        composer.modelBar.setModelName(selection?.model)
        let keys = keyChoices(for: selection)
        composer.modelBar.setKeys(keys.keys, selected: keys.current)
        showFamily(of: selection)
        composer.modelBar.setEfforts(
            selection?.supportedEfforts ?? [],
            selected: selection?.effort,
            offersDefault: selection?.effortsAssumed ?? false,
        )
        composer.modelBar.setTiers(selection?.supportedTiers ?? [], selected: selection?.tier)
    }

    // FORK-PERSONALISATION: model-families — đổi nhanh model cùng họ
    /// Offers the family control where the model shown has company: another
    /// enabled model of its family.
    private func showFamily(of selection: ComposerModelSelection?) {
        guard let selection else {
            composer.modelBar.setFamily(nil, menu: nil)
            return
        }
        let family = ModelFamily.name(of: selection.model)
        let others = ModelFamily.choices(of: family, in: keyOptions).contains { $0.model != selection.model }
        guard family != ModelFamily.other, others else {
            composer.modelBar.setFamily(nil, menu: nil)
            return
        }
        composer.modelBar.setFamily(family) { [weak self] in
            self?.familyMenu(family) ?? []
        }
    }

    /// The family's models, the working ones first, each sent with the key
    /// that last answered with it, and a test of them all.
    private func familyMenu(_ family: String) -> [UIMenuElement] {
        let selection = barSelection
        let accounts = keyOptions
        func state(_ model: String, _ account: AgentAccount) -> ModelProbeState {
            ModelHealth.shared.state(for: ModelProbe.retryKey(account: account, model: model))
        }
        let rows = ModelFamily.choices(of: family, in: accounts).compactMap { choice -> (model: String, account: AgentAccount, state: ModelProbeState)? in
            guard let index = ModelChoice.preferred(among: choice.servers, accounts: accounts, current: selection, state: { account in
                state(choice.model, account)
            }) else { return nil }
            let account = accounts[index]
            return (choice.model, account, state(choice.model, account))
        }
        let shown = rows.filter { row in
            !ModelPickerPreferences.onlyWorking || row.state != .unhealthy || row.model == selection?.model
        }
        // Stable by name within one rank, the order `choices` gave.
        let ordered = shown.enumerated().sorted { left, right in
            let ranks = (ModelChoice.rank(left.element.state), ModelChoice.rank(right.element.state))
            return ranks.0 == ranks.1 ? left.offset < right.offset : ranks.0 < ranks.1
        }.map(\.element)
        var elements: [UIMenuElement] = ordered.map { row in
            let mark: (image: String, words: String)? = switch row.state {
            case .healthy: ("checkmark.circle", String(localized: "Works"))
            case .unhealthy: ("xmark.circle", String(localized: "Not Working"))
            case .probing: ("clock", String(localized: "Testing"))
            case .idle: nil
            }
            let action = UIAction(
                title: row.model,
                image: mark.flatMap { UIImage(systemName: $0.image) },
                state: row.model == selection?.model ? .on : .off,
            ) { [weak self] _ in
                self?.switchModel(to: row.model, of: row.account)
            }
            action.subtitle = mark?.words
            return action
        }
        let targets = ModelFamily.choices(of: family, in: accounts).flatMap { choice in
            choice.servers.map { ModelTestTarget(account: accounts[$0], model: choice.model) }
        }
        elements.append(UIMenu(options: .displayInline, children: [UIAction(
            title: String(localized: "Test These Models (\(targets.count))"),
            image: UIImage(systemName: "bolt"),
            attributes: ModelHealthRun.isRunning ? .disabled : [],
        ) { [weak self] _ in
            guard let self else { return }
            ModelHealthRun.report(targets, from: self)
        }]))
        return elements
    }

    /// The keys that can send `selection`'s model, and the one that sends it
    /// now: the enabled configurations on the same Base URL that offer that
    /// model, in `ModelKeys`' own order — the same keys, in the same order,
    /// that `ModelCandidates.fallbackList` steps through and the picker's key
    /// page lists, so a switch and a fallback never disagree. The order is
    /// the listing's, so a switch never moves a key. A key that does not serve
    /// the model is not offered at all.
    private func keyChoices(for selection: ComposerModelSelection?) -> (keys: [AgentAccount], current: AgentAccount?) {
        guard let selection,
              let current = keyOptions.first(where: {
                  $0.provider == selection.provider && $0.profileID == selection.profileID
              })
        else { return ([], nil) }
        let keys = ModelKeys.serving(selection.model, at: current.endpoint, from: keyOptions)
        return (keys, current)
    }

    /// The same model, sent with another key that serves it: the
    /// conversation, its history and its context stay where they are, and so
    /// does the model — the one change to the send that costs the reader
    /// nothing.
    private func switchKey(to account: AgentAccount) {
        guard let model = barSelection?.model else { return }
        switchModel(to: model, of: account)
    }

    /// The conversation goes on with this model and key.
    private func switchModel(to model: String, of account: AgentAccount) {
        let selection = Self.selection(of: model, in: account)
        if let id = chat?.id {
            runtime.setModelSelection(selection, for: id)
        }
        ComposerModelSelection.current = selection
        updateModelSelection()
    }

    /// The model this composer sends with: the conversation's own, which a
    /// retry changes, or the reader's current one for a conversation that has
    /// none yet.
    private var barSelection: ComposerModelSelection? {
        chat.flatMap { runtime.modelSelection(for: $0.id) } ?? ComposerModelSelection.current
    }

    /// A model disabled in Settings stops being the one the next message uses.
    @objc private func enabledModelsChanged() {
        ensureModelSelection()
    }

    /// Draws the plan the conversation is on, above the composer: nothing
    /// when it has none, its line alone while it is closed, and its steps
    /// while the reader opened it. The room it asks for moves the list with
    /// it, as the composer's own height changes do.
    private func showPlan() {
        guard let chat else {
            planBar.show(nil)
            setPlanBarHeight(0)
            return
        }
        planBar.show(runtime.plan(for: chat.id))
        setPlanBarHeight(planBar.preferredHeight)
    }

    /// Draws the session's to-do list above the plan bar: nothing when the
    /// conversation has none, its line alone while it is closed, and its items
    /// while the reader opened it. The room it asks for moves the list with it.
    private func showTodo() {
        guard let chat else {
            todoCard.show(nil)
            setTodoHeight(0)
            return
        }
        todoCard.show(runtime.todo(for: chat.id))
        setTodoHeight(todoCard.preferredHeight)
    }

    // FORK-PERSONALISATION: khối web trong màn chat (owner, 10/12/2026)
    /// Draws the chat's web block under the to-do card and above the plan bar:
    /// nothing while this chat has none or its block is hidden, otherwise the
    /// page the agent opened in it. The block is never rebuilt here, so the
    /// page under the reader stays.
    private func showWeb() {
        WebPanelMailbox.shared.shownChat = chat?.id
        guard let chat else {
            webCard.show(nil)
            setWebHeight(0)
            return
        }
        webCard.show(runtime.webPanel(for: chat.id))
        setWebHeight(webCard.preferredHeight)
    }

    /// The whole of one step: its title, where it stands, and what the
    /// session recorded for it — which the bar's line has to trim.
    private func showPlanStep(_ step: AgentPlanStep, number: Int) {
        var lines = [step.title, ChatPlan.name(step.status)]
        if let evidence = step.evidence, !evidence.isEmpty {
            lines.append(evidence)
        }
        let alert = UIAlertController(
            title: String(localized: "Step \(number)"),
            message: lines.joined(separator: "\n\n"),
            preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "Close"), style: .default))
        present(alert, animated: true)
    }

    private func setPlanBarHeight(_ height: CGFloat) {
        let shouldHide = height == 0 && !planBar.isCompact
        let heightChanged = height != planHeight
        planHeight = height
        if planBar.isHidden != shouldHide { planBar.isHidden = shouldHide }
        planBarHeightConstraint?.update(offset: height)
        // the bar takes its room from the list, which keeps the message the
        // reader was on where it was
        updateMessageListInsets()
        if heightChanged {
            UIView.animate(withDuration: 0.24, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
                self.view.layoutIfNeeded()
            }
        }
    }

    /// The room the to-do card is given, above the plan bar. It has no compact
    /// badge of its own, so it is simply hidden at no height.
    private func setTodoHeight(_ height: CGFloat) {
        let shouldHide = height == 0
        let heightChanged = height != todoHeight
        todoHeight = height
        if todoCard.isHidden != shouldHide { todoCard.isHidden = shouldHide }
        todoCardHeightConstraint?.update(offset: height)
        // the card takes its room from the list, which keeps the message the
        // reader was on where it was
        updateMessageListInsets()
        if heightChanged {
            UIView.animate(withDuration: 0.24, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
                self.view.layoutIfNeeded()
            }
        }
    }

    // FORK-PERSONALISATION: khối web trong màn chat (owner, 10/12/2026)
    /// The room the web block is given, above the plan bar. Like the to-do
    /// card it has no compact badge, so it is simply hidden at no height.
    private func setWebHeight(_ height: CGFloat) {
        let shouldHide = height == 0
        let heightChanged = height != webHeight
        webHeight = height
        if webCard.isHidden != shouldHide { webCard.isHidden = shouldHide }
        webCardHeightConstraint?.update(offset: height)
        // the block takes its room from the list, which keeps the message the
        // reader was on where it was
        updateMessageListInsets()
        if heightChanged {
            UIView.animate(withDuration: 0.24, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
                self.view.layoutIfNeeded()
            }
        }
    }

    /// The list scrolls clear of the composer, and of the keyboard under it.
    private func updateMessageListInsets() {
        // the plan bar sits on the composer, the web block on the plan bar and
        // the to-do card on the web block, so what covers the list is all three
        let covered = max(view.bounds.height - composerBackground.frame.minY + planHeight + todoHeight + webHeight, 0)
        let bottom = max(covered - view.safeAreaInsets.bottom, 0)
        if messageList.contentInset.bottom != bottom + 16 {
            // a reader at the latest message, or following a turn, stays there
            let keepsLatest = followedTurn != nil || distanceFromLatestMessage <= 2
            messageList.contentInset.bottom = bottom + 16
            if keepsLatest, !messageList.isTracking, !messageList.isDecelerating {
                if UIView.inheritedAnimationDuration > 0 {
                    // The composer is springing to a new height: the list
                    // rides the same animation. `scrollToBottom(animated:
                    // false)` would jump there ahead of it, since ListView
                    // keeps its own placements out of a caller's animation;
                    // the public setter is the one it leaves to the host.
                    messageList.contentOffset = messageList.maximumContentOffset
                } else {
                    // Opening and keyboard layout place the list immediately;
                    // only a new transcript update animates following output.
                    messageList.scrollToBottom(animated: false)
                }
            }
        }
        if messageList.verticalScrollIndicatorInsets.bottom != bottom {
            messageList.verticalScrollIndicatorInsets.bottom = bottom
        }
    }

    /// The picker re-reads enabled accounts each time it opens, including
    /// after setup. The list is a sheet now, as only a sheet can hold the
    /// field its search needs.
    private func showModelPicker() {
        guard chat != nil, presentedViewController == nil else { return }
        modelLoader?.cancel()
        modelLoader = Task { [weak self] in
            guard let self else { return }
            do {
                let listed = try await ApelinService.app.agentAccountList().accounts
                let accounts = EnabledModels.accounts(from: listed)
                guard !Task.isCancelled, presentedViewController == nil else { return }
                keyOptions = accounts
                // A configuration the reader has not switched a model on for
                // is still listed by the picker's Providers tab, where its own
                // page offers the whole catalogue; only having nothing signed
                // in at all sends the reader to Settings instead.
                guard !accounts.isEmpty || listed.contains(where: \.signedIn) else {
                    presentPageAsFormSheet(ModelProvidersController())
                    return
                }
                let page = ChatModelPickerController(accounts: accounts, allAccounts: listed, selected: chat.flatMap { runtime.modelSelection(for: $0.id) } ?? ComposerModelSelection.current, onPickModel: { [weak self] selection in
                    guard let self, let id = self.chat?.id else { return }
                    self.runtime.setModelSelection(selection, for: id)
                    self.updateModelSelection()
                })
                presentPageAsFormSheet(page)
            } catch {
                guard !Task.isCancelled, presentedViewController == nil else { return }
                presentNotice(title: "Models Unavailable", message: error.readableMessage)
            }
        }
    }

    /// Opens Quick Setup for this conversation's models: every configuration
    /// with the models it offers and the ones it enables, the test run that
    /// marks which of them work, and the switch that hides the rest — all
    /// reached without going into Settings, and a model picked on a
    /// configuration's page lands in this conversation.
    private func showModelActivation() {
        guard presentedViewController == nil else { return }
        modelLoader?.cancel()
        modelLoader = Task { [weak self] in
            guard let self else { return }
            do {
                let accounts = try await ApelinService.app.agentAccountList().accounts.filter(\.signedIn)
                guard !Task.isCancelled, presentedViewController == nil else { return }
                guard !accounts.isEmpty else {
                    presentPageAsFormSheet(ModelProvidersController())
                    return
                }
                let page = ChatModelQuickSetupController(accounts: accounts)
                page.onPickModel = { [weak self] selection in
                    guard let self, let id = self.chat?.id else { return }
                    self.runtime.setModelSelection(selection, for: id)
                    self.updateModelSelection()
                }
                presentPageAsFormSheet(page)
            } catch {
                guard !Task.isCancelled, presentedViewController == nil else { return }
                presentNotice(title: "Accounts Unavailable", message: error.readableMessage)
            }
        }
    }

    /// Opens `ModelTuningController` for the model the composer sends with:
    /// its context window, the endpoints its words and pictures go to, and
    /// its image model — set without leaving the conversation, and kept to
    /// that model. What the saved configuration says is read first so each
    /// field can show it without the reader typing anything.
    private func showModelTuning() {
        guard presentedViewController == nil else { return }
        guard let selection = barSelection else {
            presentNotice(
                title: "Model Settings",
                message: "Choose a model first, then open its settings.",
            )
            return
        }
        // What the app already knows about this model, so the sheet shows it
        // instead of four empty boxes: the figure the last answer was counted
        // against, and the name of the configuration these settings belong to.
        let usage = chat.flatMap { runtime.transcript($0.id).contextUsage }
        let account = keyOptions.first {
            $0.provider == selection.provider && $0.profileID == selection.profileID
        }
        tuningLoader?.cancel()
        tuningLoader = Task { [weak self] in
            guard let self else { return }
            let configuration = try? await ApelinService.app.agentAPIConfiguration(
                provider: selection.provider,
                profileID: selection.profileID,
            )
            guard !Task.isCancelled, presentedViewController == nil else { return }
            let tuning = ModelTuningStore.tuning(for: selection)
            // A window the reader set is the one being used, so the last
            // answer's figure is not what an empty row would fall back to.
            let detected = tuning?.contextWindow == nil && usage?.windowEstimated == false
                ? usage?.contextWindow
                : nil
            let page = ModelTuningController(
                selection: selection,
                tuning: tuning,
                configuration: configuration?.values ?? [:],
                configurationName: account?.name,
                detectedWindow: detected,
            )
            page.onSave = { tuned in
                ModelTuningStore.set(tuned, for: selection)
            }
            page.onReset = {
                ModelTuningStore.set(AgentModelTuning(), for: selection)
            }
            presentPageAsFormSheet(page)
        }
    }

    /// The figures behind the composer's context ring: what the last request
    /// counted and the room its model left, with the compaction the chat's
    /// menu also offers. A conversation no model has answered yet has no
    /// figures, and the ring is not tappable then.
    private func showChatContext() {
        guard presentedViewController == nil, let id = chat?.id else { return }
        let page = ChatContextController(
            usage: runtime.transcript(id).contextUsage,
            canCompact: runtime.canCompact(id),
        ) { [weak self] in
            guard let self else { return }
            ChatActions.compactContext(id, runtime: self.runtime, from: self)
        }
        presentPageAsFormSheet(page)
    }
}

extension ChatController {
    /// `model` of `account` with what the catalog says it offers.
    static func selection(of model: String, in account: AgentAccount) -> ComposerModelSelection {
        ModelCandidate(account: account, model: model).selection
    }

    /// With no model picked, or one no longer enabled, the first enabled
    /// model is picked; with none enabled the bar keeps asking. A model
    /// still enabled takes the catalog's efforts and tiers again. A
    /// signed-in account whose sign-in did not read this time lists no
    /// models; its model is kept rather than swapped for another's.
    func ensureModelSelection() {
        selectionCheck?.cancel()
        selectionCheck = Task {
            guard let listed = try? await ApelinService.app.agentAccountList().accounts,
                  !Task.isCancelled
            else { return }
            let accounts = EnabledModels.accounts(from: listed)
            keyOptions = accounts
            let chatID = chat?.id
            let hasChatOverride = chatID.flatMap { runtime.modelSelection(for: $0) } != nil
            let current = (chatID.flatMap { runtime.modelSelection(for: $0) }) ?? ComposerModelSelection.current
            if let current {
                if let account = accounts.first(where: { account in
                    account.provider == current.provider && account.profileID == current.profileID
                        && (account.models ?? []).contains(current.model)
                }) {
                    let refreshed = Self.selection(of: current.model, in: account)
                    if refreshed != current {
                        if hasChatOverride, let chatID {
                            runtime.setModelSelection(refreshed, for: chatID)
                        }
                        ComposerModelSelection.current = refreshed
                    } else if hasChatOverride, let chatID {
                        // keep the chat override on the refreshed value too, in case
                        // global and override drifted
                        runtime.setModelSelection(current, for: chatID)
                    }
                    updateModelSelection()
                    return
                }
                if listed.contains(where: {
                    $0.provider == current.provider && $0.profileID == current.profileID
                        && $0.signedIn && $0.models == nil
                }) {
                    return
                }
            }
            guard let account = accounts.first, let model = account.models?.first else { return }
            let selection = Self.selection(of: model, in: account)
            ComposerModelSelection.current = selection
            if let chatID {
                runtime.setModelSelection(selection, for: chatID)
            }
            updateModelSelection()
        }
    }

    /// The runtime put `id`'s draft back, or emptied it: a message its run
    /// never took, a send that failed, or a returned one the host had taken.
    func restoreDraft(for id: UUID) {
        guard chat?.id == id, let draft = runtime.records[id]?.draft else { return }
        composer.restore(draft: draft)
    }

    /// A stopped run's queued messages went back to `id`'s composer: the
    /// reader is told when they next see the conversation, now if they do.
    func unsentReturned(_ returned: DroppedMessages.Returned, to id: UUID) {
        let earlier = unsent[id] ?? (0, 0)
        unsent[id] = (earlier.messages + returned.messages, earlier.attachmentsLeftOut + returned.attachmentsLeftOut)
        sayUnsent()
    }

    /// A reader's own message's actions: its words go to the clipboard, or back
    /// out as a new message with the files it carried, or back in the box to be
    /// run again from there, with the files that turn changed put back too; or
    /// it can be copied and deleted as before. Only a reader's message reaches
    /// here: an assistant reply keeps its text selectable, so a press on it
    /// selects rather than opening this menu.
    private func messageActions(_ message: ChatMessage) {
        guard message.role == .user else { return }
        let sheet = UIAlertController(title: String(localized: "Message Actions"), message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: String(localized: "Copy"), style: .default) { [weak self] _ in
            self?.copyMessage(message)
        })
        sheet.addAction(UIAlertAction(title: String(localized: "Send Again"), style: .default) { [weak self] _ in
            self?.sendAgain(message)
        })
        sheet.addAction(UIAlertAction(title: String(localized: "Edit and Run Again"), style: .default) { [weak self] _ in
            self?.editAndRun(message)
        })
        sheet.addAction(UIAlertAction(title: String(localized: "Copy and Delete"), style: .destructive) { [weak self] _ in
            self?.confirmAndDelete(message)
        })
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        present(sheet, animated: true)
    }

    /// The message's words on the clipboard, shown and spoken: nothing of the
    /// conversation changes.
    private func copyMessage(_ message: ChatMessage) {
        UIPasteboard.general.string = message.text
        let said = String(localized: "Copied")
        SPIndicator.present(title: said, preset: .done, haptic: .success)
        UIAccessibility.post(notification: .announcement, argument: said)
    }

    /// The message sent again as a new one, with the files it carried: nothing
    /// of the conversation is cut, and a running turn takes it at its next
    /// step, as a message typed in the box would.
    private func sendAgain(_ message: ChatMessage) {
        guard let chat else { return }
        var draft = ComposerDraft(text: message.text)
        draft.attachments = message.attachments
        let sending = runtime.submit(draft, to: chat.id)
        if let row = messages.last, row.id == draft.id, row.isQueued {
            revealLatestMessage()
        }
        Task { @MainActor in
            do {
                try await sending.value
            } catch {
                presentNotice(title: "Unable to Send Message", message: error.readableMessage)
            }
        }
    }

    // FORK-PERSONALISATION: gửi ngay trên tin đang chờ (owner, 12/12/2026)
    /// A message still waiting for the running turn, sent to a conversation of
    /// its own instead: a new chat in this project starts on it at once, and
    /// this one's turn runs on untouched. The order is the safe one — the new
    /// chat takes the message first, and only once it has it is the message
    /// taken out of this turn's queue — so a send that fails leaves the words
    /// here rather than nowhere. The row goes when the session says the queue
    /// let it go; a turn that had already taken it keeps it, and says so.
    private func sendNowInNewChat(_ message: ChatMessage) {
        guard let chat, message.isQueued else { return }
        let chatID = chat.id
        var draft = ComposerDraft(text: message.text)
        draft.attachments = message.attachments
        guard let sent = runtime.sendNow(draft, from: chatID) else { return }
        let newChat = sent.summary
        // The new conversation has no name yet, so the notice says what went
        // there: its first line, cut, or the count of what could not be typed.
        let firstLine = message.text
            .split(whereSeparator: \.isNewline)
            .first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        let said = firstLine.isEmpty
            ? String(localized: "Attachments")
            : String(firstLine.prefix(60))
        Task { @MainActor in
            do {
                try await sent.sending.value
            } catch {
                presentNotice(title: "Unable to Send Message", message: error.readableMessage)
                return
            }
            let withdrew: Bool
            do {
                withdrew = try await runtime.withdrawQueued(message.id, in: chatID)
            } catch {
                presentNotice(title: "Unable to Send Message", message: error.readableMessage)
                return
            }
            ConversationNotices.shared.requestAuthorizationIfNeeded()
            let sessionID = runtime.sessionID(of: newChat.id)
            if withdrew {
                presentSentNotice(title: "Sent to a New Chat", message: said, sessionID: sessionID)
            } else {
                // The turn had already started on it: it stays here, and the
                // new conversation runs a copy. Said plainly, never silently.
                presentSentNotice(
                    title: "Sent to the New Chat Too",
                    message: String(localized: "This turn had already taken the message, so it stays here as well."),
                    sessionID: sessionID,
                )
            }
        }
    }

    /// Says where a message went, with the way to open the conversation it
    /// went to: the reader stays here, where the turn runs. It is the link,
    /// not a notification: nothing is sent while the app is open.
    private func presentSentNotice(title: String.LocalizationValue, message: String, sessionID: String?) {
        let alert = AlertViewController(title: title, message: String.LocalizationValue(message)) { context in
            context.addAction(title: "Dismiss") {
                context.dispose()
            }
            guard let sessionID, let url = URL(string: "apelin://conversation/\(sessionID)") else { return }
            context.addAction(title: "Open", attribute: .accent) { [weak self] in
                context.dispose { [weak self] in
                    ApelinLinkRouter.open(url, in: self?.view.window?.windowScene)
                }
            }
        }
        present(alert, animated: true)
    }

    private func editAndRun(_ message: ChatMessage) {
        guard let chat else { return }
        Task { @MainActor in
            do {
                let restored = try await runtime.rewind(chat.id, to: message.id)
                var draft = ComposerDraft()
                draft.text = message.text
                runtime.saveDraft(draft, for: chat.id)
                runtime.onDraftRestored?(chat.id)
                if restored > 0 {
                    presentNotice(
                        title: "Back to This Message",
                        message: "Edit the message, then send it again. The files that turn changed were put back.",
                        dismissTitle: "Done",
                    )
                }
            } catch {
                presentNotice(title: "Unable to Run Again", message: error.readableMessage)
            }
        }
    }

    /// A user message's copy and its removal: the destructive confirmation
    /// holds both, so a single tap names the message's own end. It is the
    /// only message the controller can take, which the runtime marks
    /// (`ChatMessageRow`'s `bubble`).
    private func confirmAndDelete(_ message: ChatMessage) {
        guard let chat = chat else { return }
        presentConfirmation(
            title: "Copy and delete message?",
            message: "Copy the message to the clipboard, then delete it?",
            confirmTitle: "Copy and delete",
            destructive: true,
        ) { [weak self] in
            UIPasteboard.general.string = message.text
            self?.runtime.deleteMessage(message.id, in: chat.id)
        }
    }

    /// Says what went back to the composer of the conversation on screen,
    /// spoken too: nothing else marks it.
    @objc private func sayUnsent() {
        guard let chat, view.window != nil, UIApplication.shared.applicationState == .active,
              let returned = unsent.removeValue(forKey: chat.id)
        else { return }
        let title = String(localized: "\(returned.messages) Messages Not Sent")
        let message = returned.attachmentsLeftOut > 0
            ? String(localized: "\(returned.attachmentsLeftOut) attachments could not be put back")
            : String(localized: "Back in the input box")
        SPIndicator.present(title: title, message: message, preset: .error, haptic: .warning)
        UIAccessibility.post(notification: .announcement, argument: [title, message].joined(separator: ", "))
    }

    /// The keyboard up in the composer, now if the page is on screen, else
    /// once it is: a link's prompt waits there for the reader's Send.
    func beginTyping() {
        guard view.window != nil else {
            typesOnAppear = true
            return
        }
        composer.beginEditing()
    }

    /// `text` as the reader's next message, as if typed and sent; during a
    /// reply, the run takes it at its next step.
    func sendPrompt(_ text: String) {
        guard chat != nil else { return }
        onComposerSubmit(draft: ComposerDraft(text: text)) {}
    }
}

extension ChatController: ComposerView.Delegate {
    func onComposerSubmit(draft: ComposerDraft, completion: @escaping @MainActor () -> Void) {
        guard let chat else {
            completion()
            return
        }
        ConversationNotices.shared.requestAuthorizationIfNeeded()
        var draft = draft
        // Expand slash command if present.
        if let (expanded, _) = ChatCommandStore.shared.expand(draft.text) {
            draft.text = expanded
        }
        // shown at once; the runtime puts the draft back if the send fails
        let sending = runtime.submit(draft, to: chat.id)
        // One a running turn takes later starts no turn yet: shown once.
        if let row = messages.last, row.id == draft.id, row.isQueued {
            revealLatestMessage()
        }
        Task {
            defer { completion() }
            do {
                try await sending.value
            } catch {
                presentNotice(title: "Unable to Send Message", message: error.readableMessage)
            }
        }
    }

    func onComposerBeginEditing() {
        ensureModelSelection()
    }

    func onComposerUpdateDraft(_ draft: ComposerDraft) {
        guard let chat else { return }
        runtime.saveDraft(draft, for: chat.id)
    }

    func onComposerCameraTapped() {
        importer()?.camera()
    }

    func onComposerPhotoTapped() {
        importer()?.photos()
    }

    func onComposerFileTapped() {
        importer()?.files()
    }

    func onComposerWebTapped() {
        importer()?.web()
    }

    private func startHTMLFileWatch() {
        // Baseline the existing shared HTML file so a leftover from a
        // previous session does not auto-open the playground on launch.
        if let attributes = try? FileManager.default.attributesOfItem(atPath: HTMLPlaygroundController.sharedFilePath),
           let modified = attributes[.modificationDate] as? Date {
            lastHTMLFileModification = modified
        }
        htmlFileWatchTimer?.invalidate()
        htmlFileWatchTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkSharedHTMLFile()
        }
    }

    private func checkSharedHTMLFile() {
        let path = HTMLPlaygroundController.sharedFilePath
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let modified = attributes[.modificationDate] as? Date else { return }
        guard modified != lastHTMLFileModification else { return }
        lastHTMLFileModification = modified
        // Auto-open preview when AI writes HTML, unless it is already open.
        if !(navigationController?.topViewController is HTMLPlaygroundController) {
            onComposerHTMLTapped()
        }
    }

    private func autoPreviewCreatedFiles(in items: [ChatMessage]) {
        for message in items where message.role == .tool {
            guard !seenToolMessageIDs.contains(message.id) else { continue }
            seenToolMessageIDs.insert(message.id)
            let text = message.text + "\n" + message.detail
            for candidate in Self.extractPreviewCandidates(from: text) {
                guard candidate != lastAutoPreviewedPath else { continue }
                let url: URL?
                if candidate.hasPrefix("http://") || candidate.hasPrefix("https://") {
                    url = URL(string: candidate)
                } else if candidate.hasPrefix("/") {
                    guard FileManager.default.fileExists(atPath: candidate) else { continue }
                    guard Self.isPreviewablePath(candidate) else { continue }
                    url = URL(fileURLWithPath: candidate)
                } else {
                    continue
                }
                guard let url else { continue }
                lastAutoPreviewedPath = candidate
                CaptureOpener.open(url)
                return
            }
        }
    }

    private static func isPreviewablePath(_ path: String) -> Bool {
        if path.contains("/Documents/") { return true }
        let ext = (path as NSString).pathExtension.lowercased()
        return ["html", "htm", "md", "txt", "json", "csv", "png", "jpg", "jpeg", "pdf", "swift", "m", "h"].contains(ext)
    }

    private static func extractPreviewCandidates(from text: String) -> [String] {
        // Absolute local paths or http(s) URLs; trim trailing punctuation.
        let pattern = #"(https?://[^\s"'<>]+|/[^\s"'<>]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard let r = Range(match.range, in: text) else { return nil }
            var value = String(text[r])
            while let last = value.last, ".,;:!?)]}".contains(last) {
                value.removeLast()
            }
            return value.isEmpty ? nil : value
        }
    }

    func onComposerHTMLTapped() {
        guard let chat else { return }
        let controller = HTMLPlaygroundController(chatID: chat.id)
        navigationController?.pushViewController(controller, animated: true)
    }

    func onComposerPasteAsAttachmentTapped() {
        importer()?.paste()
    }

    func onComposerPastedLongText(_ text: String) {
        importer()?.importText(text)
    }

    func onComposerPastedImage(_ image: UIImage) {
        importer()?.importImage(image)
    }

    func onComposerDropped(_ providers: [NSItemProvider]) {
        importer()?.drop(providers)
    }

    func onComposerPreviewAttachment(_ attachment: ComposerAttachment) {
        do { try present(ComposerAttachmentPreview(attachment: attachment), animated: true) }
        catch { presentNotice(title: "Unable to Preview Attachment", message: error.readableMessage) }
    }

    private func importer() -> ComposerAttachmentImport? {
        guard let chat, presentedViewController == nil else { return nil }
        let draftID = composer.draft.id
        let importer = ComposerAttachmentImport(presenter: self) { [weak self] item in
            guard let self else { return }
            if self.chat?.id == chat.id, composer.draft.id == draftID {
                composer.insertAttachment(item)
            } else if var draft = runtime.records[chat.id]?.draft, draft.id == draftID {
                draft.attachments.append(item)
                runtime.saveDraft(draft, for: chat.id)
            }
        }
        attachmentImport = importer
        return importer
    }
}

extension ChatController: UIScrollViewDelegate {
    func scrollViewWillBeginDragging(_: UIScrollView) {
        holdsLatestMessage = false
        readingPlace = nil
        // The reader has the list: only the next turn is followed again.
        followedTurn = nil
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if !scrollView.isTracking, !scrollView.isDecelerating {
            holdLatestMessage()
        }
        updateLatestMessageButton()
    }

    private func holdLatestMessage() {
        guard holdsLatestMessage, !messageList.isTracking, !messageList.isDecelerating,
              distanceFromLatestMessage > 0.5 else { return }
        if UIView.inheritedAnimationDuration > 0 {
            // inside the sidebar's animation, which ListView leaves to the
            // host when the offset is set directly
            messageList.contentOffset = messageList.maximumContentOffset
        } else {
            messageList.scrollToBottom(animated: false)
        }
    }

    private var distanceFromLatestMessage: CGFloat {
        max(0, messageList.maximumContentOffset.y - messageList.contentOffset.y)
    }

    private func updateLatestMessageButton() {
        let alpha: CGFloat = followedTurn == nil && distanceFromLatestMessage > 2 ? 1 : 0
        guard latestMessageButton.alpha != alpha else { return }
        if alpha > 0 {
            latestMessageButton.isHidden = false
        }
        UIView.animate(
            withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.18,
            delay: 0,
            options: [.beginFromCurrentState, .allowUserInteraction],
        ) {
            self.latestMessageButton.alpha = alpha
        } completion: { _ in
            self.latestMessageButton.isHidden = self.latestMessageButton.alpha == 0
        }
    }
}
