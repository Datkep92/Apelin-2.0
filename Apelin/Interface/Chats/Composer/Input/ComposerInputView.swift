// Lakr233's Inhouse Code, from FlowDown.
// I CAN DO WHAT THE FUCK I WANT.

import Combine
import UIKit

/// The composer's text band: the text view between its icons, laid out one
/// of three ways. At rest, the camera, the text and More;
/// focused and empty, the camera goes and the text takes its room; with
/// text, More gives way to Send. Right to left, the band is mirrored.
class ComposerInputView: ComposerSectionView {
    let font = UIFont.preferredFont(forTextStyle: .body)
    let textHeight: CurrentValueSubject<CGFloat, Never> = .init(0)
    let maxTextEditorHeight: CGFloat = 200

    let elementClipper = UIView()

    let cameraButton = ComposerIconButton(iconName: "ComposerCamera", label: String(localized: "Camera"))
    let textView = TextEditorView()
    let placeholderLabel = UILabel()
    let moreButton = ComposerIconButton(iconName: "ComposerMore", label: String(localized: "More"))
    let sendButton = ComposerIconButton(iconName: "ComposerSend", label: String(localized: "Send"))
    // FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)
    let undoButton = ComposerIconButton(symbolName: "arrow.uturn.backward", label: String(localized: "Undo"))
    let redoButton = ComposerIconButton(symbolName: "arrow.uturn.forward", label: String(localized: "Redo"))

    let inset: UIEdgeInsets = .init(top: 10, left: 10, bottom: 10, right: 10)
    let iconSpacing: CGFloat = 10
    let iconSize = CGSize(width: 30, height: 30)

    enum LayoutStatus {
        case standard
        case preFocusText
        case editingText
    }

    var layoutStatus: LayoutStatus = .standard {
        didSet {
            guard oldValue != layoutStatus else { return }
            setNeedsLayout()
        }
    }

    weak var delegate: Delegate?

    var hasAttachments = false {
        didSet {
            if hasAttachments != oldValue {
                switchToRequiredStatus()
            }
        }
    }

    func showPanelState(_ open: Bool) {
        moreButton.change(iconName: open ? "ComposerClose" : "ComposerMore")
        moreButton.accessibilityLabel = open ? String(localized: "Close") : String(localized: "More")
    }

    // FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)
    /// Whether there is a step to undo or redo in this conversation: the two
    /// icons show only while they can do something.
    private(set) var canUndo = false
    private(set) var canRedo = false

    /// What the conversation's timeline holds now. Redraws the band when the
    /// undo or redo icon comes or goes, and does nothing when neither did.
    func updateHistoryButtons(canUndo: Bool, canRedo: Bool) {
        guard self.canUndo != canUndo || self.canRedo != canRedo else { return }
        self.canUndo = canUndo
        self.canRedo = canRedo
        switchToRequiredStatus()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        delegate = nil
        cancellables.forEach { $0.cancel() }
        cancellables.removeAll()
    }

    override func initializeViews() {
        super.initializeViews()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(updateReturnKeyType),
            name: .composerBehaviorChanged,
            object: nil,
        )

        cameraButton.tapAction = { [weak self] in
            self?.delegate?.onComposerInputCameraButtonTapped()
        }
        addSubview(elementClipper)
        elementClipper.clipsToBounds = true
        elementClipper.addSubview(cameraButton)
        textView.font = font
        textView.delegate = self
        textView.showsVerticalScrollIndicator = false
        textView.showsHorizontalScrollIndicator = false
        textView.alwaysBounceVertical = false
        textView.alwaysBounceHorizontal = false
        textView.textColor = .label
        textView.textAlignment = .natural
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineBreakMode = .byTruncatingTail
        textView.textContainer.lineFragmentPadding = .zero
        textView.textContainer.maximumNumberOfLines = 0
        textView.clipsToBounds = false
        textView.isSelectable = true
        textView.isScrollEnabled = true
        textView.isEditable = true
        textView.onReturnKeyPressed = { [weak self] in
            guard let self else { return }
            if ComposerBehavior.useConfirmationOnSend {
                textView.insertText("\n")
            } else {
                sendButton.tapAction()
            }
        }
        textView.onCommandReturnKeyPressed = { [weak self] in
            self?.sendButton.tapAction()
        }
        textView.onImagePasted = { [weak self] image in
            self?.delegate?.onComposerInputPastingImage(image: image)
        }
        // FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)
        textView.onUndo = { [weak self] in
            self?.delegate?.onComposerInputUndoTapped()
        }
        textView.onRedo = { [weak self] in
            self?.delegate?.onComposerInputRedoTapped()
        }
        elementClipper.addSubview(textView)
        let placeholder = String(localized: "Ask anything")
        placeholderLabel.text = placeholder
        placeholderLabel.font = font
        placeholderLabel.textColor = .placeholderText
        // the text view is named by it instead; read twice otherwise
        placeholderLabel.isAccessibilityElement = false
        textView.accessibilityLabel = placeholder
        elementClipper.addSubview(placeholderLabel)
        moreButton.tapAction = { [weak self] in
            self?.delegate?.onComposerInputMoreButtonTapped()
        }
        elementClipper.addSubview(moreButton)
        sendButton.tapAction = { [weak self] in
            self?.delegate?.onComposerInputSubmitButtonTapped()
        }
        elementClipper.addSubview(sendButton)

        // FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)
        undoButton.tapAction = { [weak self] in
            self?.delegate?.onComposerInputUndoTapped()
        }
        redoButton.tapAction = { [weak self] in
            self?.delegate?.onComposerInputRedoTapped()
        }
        elementClipper.addSubview(undoButton)
        elementClipper.addSubview(redoButton)

        // the icons and the rest of the band share a height of 30;
        // the band is max(30, textHeight) plus the insets
        textHeight.removeDuplicates()
            .compactMap { [weak self] textHeight -> CGFloat? in
                guard let self else { return nil }
                return max(textLayoutHeight(textHeight), iconSize.height)
                    + inset.top + inset.bottom
            }
            .ensureMainThread()
            .sink { [weak self] height in self?.heightPublisher.send(height) }
            .store(in: &cancellables)
        updateReturnKeyType()
        updateTextHeight()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        elementClipper.frame = bounds

        switch layoutStatus {
        case .standard:
            layoutAsStandard()
        case .preFocusText:
            layoutAsPreEditingText()
        case .editingText:
            layoutAsEditingText()
        }
        // laid out left to right; right to left the camera is on the right
        // and More and Send on the left, as the placeholder reads
        elementClipper.mirrorForLayoutDirection(
            [cameraButton, textView, placeholderLabel, moreButton, sendButton, undoButton, redoButton],
        )

        updatePlaceholderAlpha()
    }

    func set(text: String) {
        textView.text = text
        updatePlaceholderAlpha()
        switchToRequiredStatus()
        updateTextHeight()
    }

    @objc func updateReturnKeyType() {
        switch ComposerBehavior.useConfirmationOnSend {
        case true:
            textView.returnKeyType = .default
        case false:
            textView.returnKeyType = .send
        }
    }
}
