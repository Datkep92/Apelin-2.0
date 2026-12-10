// Lakr233's Inhouse Code, from FlowDown.
// I CAN DO WHAT THE FUCK I WANT.

import Combine
import UIKit

/// The composer at the foot of a conversation: its bands stacked top to
/// bottom on one rounded ground, the whole as tall as they want. Attachments
/// sit above the text band; FlowDown's import panel expands below it. Files
/// dropped on the ground are attached (`ComposerView+Drop`).
class ComposerView: ComposerSectionView {
    required init() {
        super.init()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init()")
    }

    let inputEditor = ComposerInputView()
    let approvalSection = ComposerApprovalSection()
    let quickReplySection = ComposerQuickReplySection()
    let commandSuggestionsTable = UITableView()
    private var commandSuggestions: [ChatCommand] = []
    let attachmentsBar = ComposerAttachmentsBar()
    let controlPanel = ComposerControlPanel()
    let modelBar = ComposerModelBar()
    private var currentDraft = ComposerDraft()
    // FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)
    /// The box's undo and redo, one timeline per conversation.
    private let history = ComposerHistory()

    let shadowContainer = UIView()
    private var glassEffectView: UIVisualEffectView?
    /// Over the ground and everything on it, taking only drags; its colour
    /// shows while one is over it.
    let dropContainer = ComposerDropView()
    let dropColorView = UIView()

    lazy var sectionSubviews: [ComposerSectionView] = [
        approvalSection,
        quickReplySection,
        attachmentsBar,
        inputEditor,
        modelBar,
        controlPanel,
    ]

    let spacing: CGFloat = 10

    weak var delegate: Delegate?
    private var submissionID: UUID?
    var fittingHeightConstraint: NSLayoutConstraint = .init()

    private let handlerColor: UIColor = .init {
        switch $0.userInterfaceStyle {
        case .light:
            .white
        default:
            .gray.withAlphaComponent(0.1)
        }
    }

    override func initializeViews() {
        super.initializeViews()
        clipsToBounds = false

        shadowContainer.layer.cornerRadius = 16
        shadowContainer.layer.cornerCurve = .continuous
        shadowContainer.clipsToBounds = false
        addSubview(shadowContainer)

        if #available(iOS 26, *) {
            let glass = UIGlassEffect()
            glass.isInteractive = true
            let effectView = UIVisualEffectView(effect: glass)
            effectView.layer.cornerRadius = shadowContainer.layer.cornerRadius
            effectView.layer.cornerCurve = .continuous
            effectView.clipsToBounds = true
            addSubview(effectView)
            glassEffectView = effectView
        }

        applyShadowStyle()
        approvalSection.horizontalAdjustment = -ChatMarkdownView.blockSpacing

        dropContainer.clipsToBounds = true
        dropContainer.layer.cornerRadius = shadowContainer.layer.cornerRadius
        dropContainer.layer.cornerCurve = .continuous
        addSubview(dropContainer)
        dropColorView.alpha = 0
        dropColorView.backgroundColor = tintColor.withAlphaComponent(0.05)
        dropContainer.addSubview(dropColorView)
        dropContainer.addInteraction(UIDropInteraction(delegate: self))
        defer { bringSubviewToFront(dropContainer) }

        for subview in sectionSubviews {
            addSubview(subview)
        }

        inputEditor.delegate = self
        commandSuggestionsTable.delegate = self
        commandSuggestionsTable.dataSource = self
        commandSuggestionsTable.register(UITableViewCell.self, forCellReuseIdentifier: "cmd")
        commandSuggestionsTable.isHidden = true
        commandSuggestionsTable.layer.cornerRadius = 8
        commandSuggestionsTable.layer.cornerCurve = .continuous
        commandSuggestionsTable.clipsToBounds = true
        commandSuggestionsTable.backgroundColor = .secondarySystemBackground
        addSubview(commandSuggestionsTable)
        bringSubviewToFront(commandSuggestionsTable)
        controlPanel.cameraButton.actionBlock = { [weak self] in self?.delegate?.onComposerCameraTapped() }
        controlPanel.photoButton.actionBlock = { [weak self] in self?.delegate?.onComposerPhotoTapped() }
        controlPanel.fileButton.actionBlock = { [weak self] in self?.delegate?.onComposerFileTapped() }
        controlPanel.isPanelOpen.removeDuplicates().sink { [weak self] open in
            self?.inputEditor.showPanelState(open)
            self?.updateModelBarVisibility()
        }.store(in: &cancellables)
        attachmentsBar.onRemove = { [weak self] id in
            guard let self else { return }
            currentDraft.attachments.removeAll { $0.id == id }
            attachmentsBar.show(currentDraft.attachments)
            publishNewEditorStatus()
            recordHistory()
        }
        attachmentsBar.onPreview = { [weak self] item in self?.delegate?.onComposerPreviewAttachment(item) }

        heightPublisher
            .removeDuplicates()
            .ensureMainThread()
            .sink { [weak self] output in
                self?.updateHeightConstraint(output)
            }
            .store(in: &cancellables)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let presentingRequest = approvalSection.isPresentingRequest
        // A pending request covers these. They keep their own heights while
        // they fade, so nothing inside them is squeezed as the card changes.
        for band in [attachmentsBar, inputEditor, controlPanel] {
            band.alpha = presentingRequest ? 0 : 1
            band.isUserInteractionEnabled = !presentingRequest
            band.accessibilityElementsHidden = presentingRequest
        }

        let inputTop = place(attachmentsBar, at: spacing)
        place(inputEditor, at: inputTop)
        // the attachments bar, once it is here, shares the input's ground
        let inputFrame = attachmentsBar.heightPublisher.value > 0
            ? attachmentsBar.frame.union(inputEditor.frame) : inputEditor.frame

        // One card morphs between the input and the request: the request's
        // band is cut off at the card's edge, shown or fading, never
        // collapsed to nothing.
        place(
            approvalSection,
            at: spacing,
            height: presentingRequest ? approvalSection.heightPublisher.value : inputFrame.height,
        )
        shadowContainer.frame = presentingRequest
            ? approvalSection.frame.insetBy(dx: approvalSection.horizontalAdjustment, dy: 0)
            : inputFrame
        updateShadowGeometry()
        dropContainer.frame = shadowContainer.frame
        dropColorView.frame = dropContainer.bounds

        var finalHeight = shadowContainer.frame.maxY
        var y = finalHeight + spacing
        y = place(quickReplySection, at: y)
        if quickReplySection.heightPublisher.value > 0 {
            finalHeight = quickReplySection.frame.maxY
        }
        for band in [modelBar, controlPanel] {
            y = place(band, at: y)
            if band.heightPublisher.value > 0 {
                finalHeight = band.frame.maxY
            }
        }

        if !commandSuggestionsTable.isHidden {
            let rowHeight: CGFloat = 44
            let h = min(CGFloat(commandSuggestions.count) * rowHeight, 220)
            commandSuggestionsTable.frame = CGRect(x: spacing, y: -h - 4, width: bounds.width - spacing * 2, height: h)
        }
        heightPublisher.send(finalHeight)
    }

    /// Lays `band` out across the composer at `y`, as tall as it asks unless
    /// told otherwise, and answers where the next band starts.
    @discardableResult
    private func place(_ band: ComposerSectionView, at y: CGFloat, height: CGFloat? = nil) -> CGFloat {
        let height = height ?? band.heightPublisher.value
        let horizontalAdjustment = band.horizontalAdjustment
        band.frame = CGRect(
            x: spacing - horizontalAdjustment,
            y: y,
            width: bounds.width - spacing * 2 + horizontalAdjustment * 2,
            height: height,
        )
        return height > 0 ? band.frame.maxY + spacing : y
    }

    func updateHeightConstraint(_ height: CGFloat) {
        guard fittingHeightConstraint.constant != height else { return }
        fittingHeightConstraint.isActive = false
        fittingHeightConstraint = heightAnchor.constraint(equalToConstant: height)
        fittingHeightConstraint.priority = .defaultHigh
        fittingHeightConstraint.isActive = true
        hostingViewController?.view.layoutIfNeeded()
        setNeedsLayout()
    }

    /// The controller whose view holds the composer, which lays out again
    /// as the composer's height changes. Not SwifterSwift's
    /// `parentViewController`: importing SwifterSwift anywhere makes its
    /// `UIScrollView.scrollToBottom(animated:)` ambiguous with ListView's
    /// across the whole target, and Litext keeps an internal one by that
    /// name too.
    private var hostingViewController: UIViewController? {
        var responder = next
        while let current = responder {
            if let controller = current as? UIViewController {
                return controller
            }
            responder = current.next
        }
        return nil
    }

    func showApproval(_ message: ChatMessage?) {
        if message != nil {
            inputEditor.endEditing(true)
            controlPanel.close()
        }
        approvalSection.show(message)
        updateModelBarVisibility()
    }

    func showQuickReplies(_ replies: [String]) {
        quickReplySection.show(replies)
        updateModelBarVisibility()
    }

    private func updateModelBarVisibility() {
        modelBar.setVisible(!approvalSection.isPresentingRequest && !quickReplySection.isPresentingReplies && !controlPanel.isPanelOpen.value)
    }

    /// What is typed, trimmed.
    var text: String {
        (inputEditor.textView.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What is typed, as typed: the draft a conversation keeps.
    var draft: ComposerDraft {
        var draft = currentDraft
        draft.text = inputEditor.textView.text ?? ""
        return draft
    }

    /// The drop's tint, faint: the accent at 5%, the window's once the
    /// composer is in it.
    override func tintColorDidChange() {
        super.tintColorDidChange()
        dropColorView.backgroundColor = tintColor.withAlphaComponent(0.05)
    }

    /// The ground under the composer's bands: glass on iOS 26, a white card
    /// with a soft shadow before it.
    private func applyShadowStyle() {
        if let glassEffectView {
            shadowContainer.backgroundColor = .clear
            shadowContainer.layer.shadowOpacity = 0
            glassEffectView.isHidden = false
        } else {
            shadowContainer.backgroundColor = handlerColor
            shadowContainer.layer.shadowColor = UIColor.black.cgColor
            shadowContainer.layer.shadowOpacity = 0.08
            shadowContainer.layer.shadowRadius = 8
            shadowContainer.layer.shadowOffset = .zero
        }
    }

    private func updateShadowGeometry() {
        if let glassEffectView {
            shadowContainer.layer.shadowPath = nil
            glassEffectView.frame = shadowContainer.frame
        } else {
            shadowContainer.layer.shadowPath = UIBezierPath(
                roundedRect: CGRect(origin: .zero, size: shadowContainer.frame.size),
                cornerRadius: shadowContainer.layer.cornerRadius,
            ).cgPath
        }
    }

    /// Back to empty and at rest.
    func resetValues() {
        currentDraft = ComposerDraft()
        attachmentsBar.show([])
        controlPanel.close()
        inputEditor.set(text: "")
        inputEditor.endEditing(true)
        setNeedsLayout()
        publishNewEditorStatus()
        history.enter(currentDraft.id, state: historySnapshot())
        refreshHistoryButtons()
    }

    /// Shows another conversation's draft. The delegate is not told: the
    /// text is that conversation's already.
    func restore(draft: ComposerDraft) {
        // A reply to the previous conversation must not hold this one's Send.
        submissionID = nil
        currentDraft = draft
        attachmentsBar.show(draft.attachments)
        inputEditor.hasAttachments = !draft.attachments.isEmpty
        controlPanel.close()
        inputEditor.set(text: draft.text)
        // The conversation's own timeline: what it can undo now, and nothing
        // of the conversation just left.
        history.enter(draft.id, state: historySnapshot())
        refreshHistoryButtons()
    }

    /// The keyboard up on the text, as a tap on it would bring it; not
    /// while an approval covers the input.
    func beginEditing() {
        guard !approvalSection.isPresentingRequest else { return }
        inputEditor.textView.becomeFirstResponder()
    }

    func insertAttachment(_ attachment: ComposerAttachment) {
        currentDraft.attachments.append(attachment)
        attachmentsBar.show(currentDraft.attachments)
        inputEditor.hasAttachments = true
        publishNewEditorStatus()
        recordHistory()
    }

    // FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)

    /// The box now, as the undo timeline records it.
    private func historySnapshot() -> ComposerHistory.Snapshot {
        ComposerHistory.Snapshot(text: inputEditor.textView.text ?? "", attachments: currentDraft.attachments)
    }

    /// This change, on the conversation's timeline. Text and attachments
    /// both: a keystroke, a paste, a removed file.
    private func recordHistory() {
        history.record(currentDraft.id, state: historySnapshot())
        refreshHistoryButtons()
    }

    private func refreshHistoryButtons() {
        inputEditor.updateHistoryButtons(canUndo: history.canUndo, canRedo: history.canRedo)
    }

    /// One step back: the text and the attachments as they stood. From the
    /// icon on the band, and from ⌘Z.
    func performUndo() {
        guard let state = history.undo() else { return }
        applyHistory(state)
    }

    /// One step forward again, after an undo. From the icon, and from ⇧⌘Z.
    func performRedo() {
        guard let state = history.redo() else { return }
        applyHistory(state)
    }

    /// Puts the box back to a step of the timeline — text and attachments
    /// together — and lets the conversation save it as the new draft.
    private func applyHistory(_ state: ComposerHistory.Snapshot) {
        currentDraft.attachments = state.attachments
        attachmentsBar.show(state.attachments)
        inputEditor.hasAttachments = !state.attachments.isEmpty
        inputEditor.set(text: state.text)
        // placeholder, slash suggestions and the saved draft keep up
        onComposerInputTextChanged(text: state.text)
        refreshHistoryButtons()
    }

    func submitValues() {
        var draft = draft
        draft.text = text
        guard !draft.text.isEmpty || !draft.attachments.isEmpty, submissionID == nil, let delegate else { return }
        if draft.text.isEmpty {
            draft.text = String(localized: "Added \(draft.attachments.count) attachments")
        }
        let id = UUID()
        submissionID = id
        // The message shows in the conversation at once, so the composer
        // empties now; another Send waits until this one is answered.
        delegate.onComposerSubmit(draft: draft) { [weak self] in
            guard let self, submissionID == id else { return }
            submissionID = nil
        }
        // A delegate that answered at once sent nothing: the text stays.
        if submissionID == id {
            resetValues()
        }
    }

    func publishNewEditorStatus() {
        assert(Thread.isMainThread)
        inputEditor.hasAttachments = !currentDraft.attachments.isEmpty
        delegate?.onComposerUpdateDraft(draft)
    }
}

extension ComposerView: ComposerInputView.Delegate {
    func onComposerInputCameraButtonTapped() {
        delegate?.onComposerCameraTapped()
    }

    func onComposerInputMoreButtonTapped() {
        endEditing(true)
        controlPanel.toggle()
    }

    func onComposerInputBeginEditing() {
        controlPanel.close()
        delegate?.onComposerBeginEditing()
    }

    func onComposerInputPasteAsAttachmentTapped() {
        delegate?.onComposerPasteAsAttachmentTapped()
    }

    func onComposerInputSubmitButtonTapped() {
        submitValues()
    }

    func onComposerInputEndEditing() {
        publishNewEditorStatus()
    }

    func onComposerInputPastingLargeTextAsDocument(content: String) {
        delegate?.onComposerPastedLongText(content)
    }

    func onComposerInputPastingImage(image: UIImage) {
        delegate?.onComposerPastedImage(image)
    }

    func onComposerInputTextChanged(text: String) {
        dropColorView.alpha = 0
        publishNewEditorStatus()
        updateCommandSuggestions(for: text)
        if text.isEmpty {
            controlPanel.close()
        }
        recordHistory()
    }

    // FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)
    func onComposerInputUndoTapped() {
        performUndo()
    }

    func onComposerInputRedoTapped() {
        performRedo()
    }

    private func updateCommandSuggestions(for text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only suggest when text starts with "/" and command name not yet completed with space+content? 
        // Show suggestions when typing command name (no space yet) OR when only "/" .
        guard trimmed.hasPrefix("/") else {
            hideCommandSuggestions()
            return
        }
        let afterSlash = String(trimmed.dropFirst())
        // If there's a space, command name is complete; hide.
        if afterSlash.contains(" ") {
            hideCommandSuggestions()
            return
        }
        let prefix = afterSlash.lowercased()
        let all = ChatCommandStore.shared.all()
        let filtered = prefix.isEmpty ? all : all.filter { $0.name.hasPrefix(prefix) }
        if filtered.isEmpty {
            hideCommandSuggestions()
            return
        }
        commandSuggestions = filtered
        commandSuggestionsTable.reloadData()
        commandSuggestionsTable.isHidden = false
        setNeedsLayout()
    }

}

extension ComposerView {
    /// The command suggestions table is laid out above the composer, outside
    /// its bounds, so UIKit's default hit-testing never reaches it. Route
    /// touches there explicitly so a row can be tapped.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if super.point(inside: point, with: event) { return true }
        let tablePoint = convert(point, to: commandSuggestionsTable)
        return commandSuggestionsTable.point(inside: tablePoint, with: event)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let tablePoint = convert(point, to: commandSuggestionsTable)
        if let hit = commandSuggestionsTable.hitTest(tablePoint, with: event) {
            return hit
        }
        return super.hitTest(point, with: event)
    }
}

extension ComposerView: UITableViewDataSource, UITableViewDelegate {
    func hideCommandSuggestions() {
        commandSuggestionsTable.isHidden = true
        setNeedsLayout()
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        commandSuggestions.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cmd", for: indexPath)
        let cmd = commandSuggestions[indexPath.row]
        var config = cell.defaultContentConfiguration()
        config.text = "/\(cmd.name)"
        config.secondaryText = cmd.description
        cell.contentConfiguration = config
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let cmd = commandSuggestions[indexPath.row]
        inputEditor.textView.text = "/\(cmd.name) "
        hideCommandSuggestions()
        inputEditor.textView.becomeFirstResponder()
        // move cursor to end
        let pos = inputEditor.textView.endOfDocument
        inputEditor.textView.selectedTextRange = inputEditor.textView.textRange(from: pos, to: pos)
        publishNewEditorStatus()
        // FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)
        // A command put in from the list is undoable too.
        recordHistory()
    }
}
