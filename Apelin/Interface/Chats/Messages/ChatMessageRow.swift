import ListViewKit
import Litext
import MarkdownView
import OSLog
import UIKit

/// User messages use FlowDown's trailing, accent-tinted bubble geometry.
/// Assistant text uses MarkdownView, with received images in an album below it.
/// Laid out left to right and mirrored right to left, where the bubble
/// and its attachments sit on the left.
final class ChatMessageRow: ListRowView {
    static let horizontalPadding: CGFloat = 20
    /// The widest a row's content gets: the composer's card at its widest
    /// (750 pt less its 10 pt gap each side), so text lines up with it. The
    /// list spans the page's safe area side to side, so the margins beside
    /// the content still scroll.
    static let readableWidth: CGFloat = 730

    /// A row's insets at `width`: the padding, or more to centre the content
    /// in the readable width.
    static func insets(for width: CGFloat) -> UIEdgeInsets {
        let side = max(horizontalPadding, ((width - readableWidth) / 2).rounded(.down))
        return UIEdgeInsets(
            top: ChatMarkdownView.blockSpacing / 2,
            left: side,
            bottom: ChatMarkdownView.blockSpacing / 2,
            right: side,
        )
    }

    private static let userContentPadding: CGFloat = 20
    private static let textPadding: CGFloat = 12
    /// Between the sender line and what it is over.
    private static let senderSpacing: CGFloat = 4

    private let bubble = MessageAccentGradientView()
    /// Over a message another conversation's agent sent: which one. A
    /// label, so VoiceOver reads it before the message.
    private let senderLabel = UILabel()
    /// The message this row shows: only a change to it animates, never the
    /// row taking another message out of the pool.
    private var shownID: UUID?
    private let label = TextLabelView()
    private let markdownView = ChatMarkdownView()
    private var markdownText: String?
    /// The reply has finished, but its last text is still fading in.
    private var finishesStreamWhenStill = false
    private var revealObservation: NSKeyValueObservation?
    private let attachmentsView = MessageAttachmentsView()
    var attachmentHeightLimit: CGFloat = 0 {
        didSet {
            if attachmentHeightLimit != oldValue {
                setNeedsLayout()
            }
        }
    }

    /// The screen's, the one `height(for:…)` was given, rather than the
    /// row's own traits, which a row not yet in its window may not have:
    /// the row lays its images out at the height it was measured at.
    var displayScale: CGFloat = 0 {
        didSet {
            if displayScale != oldValue {
                setNeedsLayout()
            }
        }
    }

    private var attachments: [ComposerAttachment] = []
    private var isUser = false
    /// What a long press on a user message reports: the message's own actions,
    /// requested of the controller. Only a user message answers it: an
    /// assistant reply's text stays selectable, so a press on it selects.
    var onLongPress: ((ChatMessage) -> Void)?
    /// A double tap on a user message: its words copied, without the menu.
    /// Only a user message answers it.
    var onDoubleTap: ((ChatMessage) -> Void)?
    private let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
    private let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
    /// Lets these run beside a selectable label's own recognisers, so a press
    /// on a user message's words is the message's, not a text selection.
    private let gestures = MessageGestureDelegate()
    /// A user message's own actions, on two small buttons outside its bubble
    /// and to its left: its words copied, or sent again.
    var onCopy: ((ChatMessage) -> Void)?
    var onResend: ((ChatMessage) -> Void)?
    // FORK-PERSONALISATION: gửi ngay trên tin đang chờ (owner, 12/12/2026)
    /// A message the running turn has not taken yet: the reader may move it to
    /// a conversation of its own instead of waiting, which the controller does.
    var onSendNow: ((ChatMessage) -> Void)?
    /// The small titled button under a waiting message's bubble, naming that.
    private let sendNowButton = UIButton(type: .system)
    /// Its height, and the space its bubble leaves above it.
    private static let sendNowHeight: CGFloat = 30
    private static let sendNowSpacing: CGFloat = 4
    private let copyButton = UIButton(type: .system)
    private let resendButton = UIButton(type: .system)
    private static let actionSide: CGFloat = 24
    /// Between the two buttons, one above the other.
    private static let actionGap: CGFloat = 2
    /// Between the buttons' column and the bubble.
    private static let actionSpacing: CGFloat = 6
    /// What the two buttons take on a user message's row, before its bubble:
    /// one column, the buttons stacked.
    static let userActionWidth: CGFloat = actionSide + actionSpacing
    /// How tall that column is: both buttons and the gap between them.
    private static var actionStackHeight: CGFloat { actionSide * 2 + actionGap }
    /// The last message `show` set, while the row is on screen: the long
    /// press runs on it, who is receiving it.
    private var shownMessage: ChatMessage?
    private static let sizingMarkdown = ChatMarkdownView()
    private static let sizingLabel = TextLabelView()
    /// What a press on a message did, for `apelin_log_read` while a gesture
    /// is being checked on the device.
    static let gestureLog = Logger(subsystem: "wiki.qaq.apelin", category: "chat")
    var onAttachmentLayoutChanged: (() -> Void)?
    var onPreview: ((ComposerAttachment) -> Void)?
    var onPreviewImages: (([ComposerAttachment], UUID) -> Void)?
    var onOpenURL: ((URL) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Selection handles extend beyond a transcript row.
        clipsToBounds = false
        bubble.layer.cornerRadius = 12
        bubble.layer.cornerCurve = .continuous
        bubble.clipsToBounds = true
        bubble.isHidden = true
        addSubview(bubble)
        // On the row, not the bubble: a user message's words are not
        // selectable, so a press on them is the row's, not a text selection
        // that has to be dragged out and copied by hand.
        addGestureRecognizer(longPress)
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
        longPress.delegate = gestures
        doubleTap.delegate = gestures
        senderLabel.font = Self.senderFont
        senderLabel.adjustsFontForContentSizeCategory = true
        senderLabel.textColor = .secondaryLabel
        senderLabel.textAlignment = .right
        senderLabel.lineBreakMode = .byTruncatingTail
        senderLabel.isHidden = true
        addSubview(senderLabel)
        label.isSelectable = true
        label.delegate = self
        label.isAccessibilityElement = true
        addSubview(label)
        addSubview(copyButton)
        addSubview(resendButton)
        configureActionButton(copyButton, symbol: "doc.on.doc", label: "Copy", action: #selector(handleCopy))
        configureActionButton(resendButton, symbol: "arrow.clockwise", label: "Send Again", action: #selector(handleResend))
        // FORK-PERSONALISATION: gửi ngay trên tin đang chờ (owner, 12/12/2026)
        addSubview(sendNowButton)
        configureSendNowButton()
        addSubview(markdownView)
        markdownView.linkHandler = { [weak self] link, _, _ in
            let url: URL? = switch link {
            case let .url(value): value
            case let .string(value): URL(string: value)
            }
            guard let url else { return }
            // an apelin:// link opens its conversation in place
            if ApelinLinkRouter.open(url, in: self?.window?.windowScene) {
                return
            }
            if ["https", "http", "file"].contains(url.scheme?.lowercased() ?? "") {
                if let onOpenURL = self?.onOpenURL {
                    onOpenURL(url)
                } else {
                    UIApplication.shared.open(url)
                }
            }
        }
        attachmentsView.onPreview = { [weak self] item in self?.onPreview?(item) }
        attachmentsView.onPreviewImages = { [weak self] items, selectedID in self?.onPreviewImages?(items, selectedID) }
        attachmentsView.onSizeChange = { [weak self] in self?.onAttachmentLayoutChanged?() }
        addSubview(attachmentsView)
        revealObservation = markdownView.streamLabel.observe(\.isAnimating) { [weak self] _, _ in
            // Called while the label is still taking its animation down.
            DispatchQueue.main.async { [weak self] in
                guard let self, finishesStreamWhenStill, !markdownView.streamLabel.isAnimating else { return }
                finishStream()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init(frame:)")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        label.clearSelection()
        label.attributedText = NSAttributedString()
        label.accessibilityLabel = nil
        bubble.isHidden = true
        senderLabel.text = nil
        senderLabel.isHidden = true
        shownID = nil
        shownMessage = nil
        finishesStreamWhenStill = false
        markdownView.reset()
        markdownView.isStreaming = false
        markdownView.streamIdentity = nil
        markdownText = nil
        attachments = []
        attachmentsView.show([], trailing: false, animated: false)
        onAttachmentLayoutChanged = nil
        onCopy = nil
        onResend = nil
        // FORK-PERSONALISATION: gửi ngay trên tin đang chờ (owner, 12/12/2026)
        onSendNow = nil
        sendNowButton.isHidden = true
        onPreview = nil
        onPreviewImages = nil
        onOpenURL = nil
    }

    /// A user message's words are the row's: a press on them must reach the
    /// row's own recognisers, not the text view's selection ones under them.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if isUser, !label.isHidden, label.frame.contains(point) {
            return self
        }
        return super.hitTest(point, with: event)
    }

    /// One small round button beside a user message: its symbol, its spoken
    /// name, and the action it asks of the controller.
    private func configureActionButton(
        _ button: UIButton,
        symbol: String,
        label: String.LocalizationValue,
        action: Selector,
    ) {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .regular),
        )
        configuration.contentInsets = .zero
        button.configuration = configuration
        // Small and quiet: a faded grey rather than the label's own colour, so
        // the message's words stay what the eye lands on.
        button.tintColor = UIColor.secondaryLabel.withAlphaComponent(0.55)
        button.accessibilityLabel = String(localized: label)
        button.addTarget(self, action: action, for: .touchUpInside)
        button.isHidden = true
    }

    @objc private func handleCopy() {
        guard let message = shownMessage, message.role == .user else { return }
        onCopy?(message)
    }

    @objc private func handleResend() {
        guard let message = shownMessage, message.role == .user else { return }
        onResend?(message)
    }

    // FORK-PERSONALISATION: gửi ngay trên tin đang chờ (owner, 12/12/2026)
    /// The one control a waiting message carries: a small button with words,
    /// so the way out of the queue is named rather than a symbol beside Stop.
    private func configureSendNowButton() {
        // Outline pill, owner's pick 12/12/2026: a hairline of blue and nothing
        // filled, so the way out of the queue reads as a button without
        // competing with the bubble above it.
        var configuration = UIButton.Configuration.plain()
        configuration.title = String(localized: "Send Now")
        configuration.cornerStyle = .capsule
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12)
        configuration.baseForegroundColor = .systemBlue
        configuration.background.backgroundColor = .clear
        configuration.background.strokeColor = UIColor.systemBlue.withAlphaComponent(0.6)
        configuration.background.strokeWidth = 1
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.preferredFont(forTextStyle: .footnote)
            return out
        }
        sendNowButton.configuration = configuration
        sendNowButton.accessibilityLabel = String(localized: "Send Now in a New Chat")
        sendNowButton.addTarget(self, action: #selector(handleSendNow), for: .touchUpInside)
        sendNowButton.isHidden = true
    }

    @objc private func handleSendNow() {
        guard let message = shownMessage, message.role == .user, message.isQueued else { return }
        onSendNow?(message)
    }

    /// A long press on a user message: the controller offers its own actions.
    /// Fired on `.began`, the moment the press is recognised, rather than on
    /// `.ended`: the list's own scroll recogniser can end the press as
    /// `.cancelled`, which an `== .ended` test never saw, so the menu did not
    /// always come up. Acting once, on `.began`, also keeps the lift
    /// (`.ended`) from opening the menu a second time.
    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        ChatMessageRow.gestureLog.notice("message press: long press on \(String(describing: self.shownMessage?.role))")
        guard let message = shownMessage, message.role == .user else { return }
        onLongPress?(message)
    }

    /// A double tap on a user message: copied at once, no menu.
    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended else { return }
        ChatMessageRow.gestureLog.notice("message press: double tap on \(String(describing: self.shownMessage?.role))")
        guard let message = shownMessage, message.role == .user else { return }
        onDoubleTap?(message)
    }

    func show(_ message: ChatMessage, isStreaming: Bool = false) {
        let isSameMessage = shownID == message.id
        isUser = message.role == .user
        label.attributedText = Self.attributedText(message.text)
        // A user message's own actions are the row's: its words are not
        // selectable, and the label's own recognisers go quiet, so a press on
        // them reaches the row instead of starting a text selection.
        label.isSelectable = !isUser
        for recognizer in label.gestureRecognizers ?? [] {
            recognizer.isEnabled = !isUser
        }
        // The row's own press gestures are a user message's too. An assistant
        // reply keeps the text view's selection, so a press on its words
        // selects as it always has, and the row's gestures stand down.
        longPress.isEnabled = isUser
        doubleTap.isEnabled = isUser
        copyButton.isHidden = !isUser
        resendButton.isHidden = !isUser
        copyButton.alpha = alpha
        resendButton.alpha = alpha
        label.accessibilityLabel = message.text
        // A message the run has not taken yet waits faded, and settles in
        // place once it does.
        let waiting = isUser && message.isQueued
        let alpha: CGFloat = waiting ? 0.5 : 1
        if bubble.alpha != alpha {
            let fade = { [self] in
                bubble.alpha = alpha
                label.alpha = alpha
            }
            if isSameMessage, window != nil, !UIAccessibility.isReduceMotionEnabled {
                UIView.animate(withDuration: 0.25, animations: fade)
            } else {
                fade()
            }
        }
        shownID = message.id
        shownMessage = message
        label.accessibilityValue = waiting ? String(localized: "Waiting to Send") : nil
        // FORK-PERSONALISATION: gửi ngay trên tin đang chờ (owner, 12/12/2026)
        // Only a message the run has not taken yet offers the way out of its
        // queue; the row is taller by that button while it waits
        // (`height(for:)`).
        sendNowButton.isHidden = !waiting
        bubble.isHidden = !isUser || message.text.isEmpty
        senderLabel.text = isUser ? message.sender : nil
        senderLabel.isHidden = senderLabel.text == nil
        senderLabel.alpha = alpha
        label.isHidden = message.role != .user
        markdownView.isHidden = message.role == .user
        if message.role == .assistant {
            let firstFill = markdownView.streamIdentity != AnyHashable(message.id)
            if firstFill {
                finishesStreamWhenStill = false
            }
            markdownView.streamIdentity = message.id
            let animates = !UIAccessibility.isReduceMotionEnabled
            // The update that ends a reply often brings its last chunk too.
            // Turning streaming off now would show that chunk and the text
            // still fading at once, so it stays on until the label is still.
            if !isStreaming, animates, !firstFill, markdownView.isStreaming {
                finishesStreamWhenStill = true
            } else {
                finishesStreamWhenStill = false
                markdownView.isStreaming = isStreaming && animates
            }
            if firstFill || markdownText != message.text {
                if firstFill || !markdownView.isStreaming {
                    markdownView.setMarkdown(message.text)
                } else {
                    markdownView.setContent(MarkdownContent(markdown: message.text, theme: markdownView.theme))
                }
                markdownText = message.text
            }
            if finishesStreamWhenStill, !markdownView.streamLabel.isAnimating {
                finishStream()
            }
        }
        attachments = message.attachments
        attachmentsView.show(attachments, trailing: isUser, animated: isSameMessage)
        setNeedsLayout()
    }

    private func finishStream() {
        finishesStreamWhenStill = false
        markdownView.isStreaming = false
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let content = bounds.inset(by: Self.insets(for: bounds.width))
        let hasText = label.attributedText.length > 0
        let available = Self.textWidth(for: bounds.width, user: true)
        // The label measures itself as `height(for:)` measures it.
        let textSize = isUser && hasText ? label.sizeThatFits(CGSize(width: available, height: 0)) : nil
        let documentWidth = isUser ? Self.bubbleWidth(textSize: textSize, available: available) : 350
        let attachmentWidth = isUser ? available + Self.textPadding * 2 : content.width
        attachmentsView.documentWidthLimit = documentWidth
        attachmentsView.previewHeightLimit = attachmentHeightLimit
        attachmentsView.displayScale = displayScale
        let attachmentHeight = MessageAttachmentsView.height(
            for: attachments,
            width: attachmentWidth,
            documentWidthLimit: documentWidth,
            maximumPreviewHeight: attachmentHeightLimit,
            displayScale: displayScale,
        )
        let gap = hasText && attachmentHeight > 0 ? ChatMarkdownView.blockSpacing : 0
        if isUser {
            let textHeight = textSize.map { ceil($0.height) + Self.textPadding * 2 } ?? 0
            let width = documentWidth
            let senderHeight = senderLabel.isHidden ? 0 : Self.senderHeight
            // over the bubble, at its trailing edge
            senderLabel.textAlignment = laysOutRightToLeft ? .left : .right
            senderLabel.frame = CGRect(
                x: content.minX,
                y: content.minY,
                width: content.width,
                height: ceil(Self.senderFont.lineHeight),
            )
            let top = content.minY + senderHeight
            attachmentsView.frame = directionalFrame(CGRect(
                x: content.maxX - attachmentWidth,
                y: top,
                width: attachmentWidth,
                height: attachmentHeight,
            ))
            bubble.frame = directionalFrame(CGRect(
                x: content.maxX - width,
                y: top + attachmentHeight + gap,
                width: width,
                height: textHeight,
            ))
            label.frame = bubble.frame.insetBy(dx: Self.textPadding, dy: Self.textPadding)
            // The two buttons stand stacked in one column, outside the bubble
            // and before it, the column's bottom level with the row's, so the
            // bubble keeps its width and the row its height for a long message.
            let side = Self.actionSide
            let buttonsY = content.maxY - Self.actionStackHeight
            let buttonsX = max(
                content.minX,
                content.maxX - width - Self.actionSpacing - Self.userActionWidth,
            )
            copyButton.frame = directionalFrame(CGRect(x: buttonsX, y: buttonsY, width: side, height: side))
            resendButton.frame = directionalFrame(CGRect(
                x: buttonsX,
                y: buttonsY + side + Self.actionGap,
                width: side,
                height: side,
            ))
            // FORK-PERSONALISATION: gửi ngay trên tin đang chờ (owner, 12/12/2026)
            // Under the bubble at its trailing edge, never over its words.
            let sendSize = sendNowButton.intrinsicContentSize
            let sendWidth = min(sendSize.width, content.width)
            sendNowButton.frame = directionalFrame(CGRect(
                x: content.maxX - sendWidth,
                y: bubble.frame.maxY + Self.sendNowSpacing,
                width: sendWidth,
                height: max(Self.sendNowHeight, sendSize.height),
            ))
        } else {
            let textHeight = hasText ? max(0, content.height - attachmentHeight - gap) : 0
            markdownView.frame = CGRect(x: content.minX, y: content.minY, width: content.width, height: textHeight)
            markdownView.trackedScrollView = superview as? UIScrollView
            attachmentsView.frame = CGRect(
                x: content.minX,
                y: content.minY + textHeight + gap,
                width: content.width,
                height: attachmentHeight,
            )
        }
    }

    static func height(
        for message: ChatMessage,
        width: CGFloat,
        maximumAttachmentHeight: CGFloat,
        displayScale: CGFloat,
    ) -> CGFloat {
        let user = message.role == .user
        let available = textWidth(for: width, user: user)
        let userTextSize = user && !message.text.isEmpty ? textSize(message.text, width: available) : nil
        let textHeight: CGFloat
        if message.text.isEmpty {
            textHeight = 0
        } else if let userTextSize {
            textHeight = ceil(userTextSize.height) + textPadding * 2
        } else {
            sizingMarkdown.setMarkdown(message.text)
            textHeight = ceil(sizingMarkdown.boundingSize(for: available).height)
        }
        let insets = Self.insets(for: width)
        let contentWidth = max(1, width - insets.left - insets.right)
        let attachmentWidth = user ? available + textPadding * 2 : contentWidth
        let documentWidth = user ? bubbleWidth(textSize: userTextSize, available: available) : 350
        let attachmentHeight = MessageAttachmentsView.height(
            for: message.attachments,
            width: attachmentWidth,
            documentWidthLimit: documentWidth,
            maximumPreviewHeight: maximumAttachmentHeight,
            displayScale: displayScale,
        )
        let gap = textHeight > 0 && attachmentHeight > 0 ? ChatMarkdownView.blockSpacing : 0
        let senderHeight = user && message.sender != nil ? Self.senderHeight : 0
        // FORK-PERSONALISATION: gửi ngay trên tin đang chờ (owner, 12/12/2026)
        // A waiting message carries its Send Now button under the bubble.
        let sendNowHeight = user && message.isQueued ? Self.sendNowSpacing + Self.sendNowHeight : 0
        let body = senderHeight + textHeight + attachmentHeight + gap + insets.top + insets.bottom + sendNowHeight
        // A user message's row is never shorter than its two stacked buttons.
        return user ? max(body, insets.top + Self.actionStackHeight + insets.bottom) : body
    }

    private static var senderFont: UIFont {
        .preferredFont(forTextStyle: .footnote)
    }

    /// The sender line and the space under it.
    private static var senderHeight: CGFloat {
        ceil(senderFont.lineHeight) + senderSpacing
    }

    /// A bubble fits its text; one with no text leaves its attachments the full width.
    private static func bubbleWidth(textSize: CGSize?, available: CGFloat) -> CGFloat {
        (textSize.map { ceil($0.width) } ?? available) + textPadding * 2
    }

    private static func textWidth(for width: CGFloat, user: Bool) -> CGFloat {
        let insets = Self.insets(for: width)
        let available = width - insets.left - insets.right
        // A user message leaves room, before its bubble, for its two buttons.
        return max(user
            ? min(800, available - userContentPadding * 2 - userActionWidth) - textPadding * 2
            : available, 1)
    }

    /// Measured by Litext, which draws the text with CoreText and pins its first
    /// line to the top of the label. TextKit's `boundingRect` gives shorter
    /// lines wherever a fallback font brings a taller ascent and descent, as
    /// PingFang does for Chinese, and the text then sat low in its bubble.
    private static func textSize(_ text: String, width: CGFloat) -> CGSize {
        sizingLabel.attributedText = attributedText(text)
        return sizingLabel.sizeThatFits(CGSize(width: width, height: 0))
    }

    private static func attributedText(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.label])
    }

    private static var font: UIFont {
        .preferredFont(forTextStyle: .body)
    }
}

extension ChatMessageRow: TextLabelViewDelegate {
    func textLabelView(
        _ label: TextLabelView,
        editMenuForSelection selection: NSRange,
        suggestedActions: [UIMenuElement],
    ) -> UIMenu? {
        ChatSelectionMenu.menu(for: label, selection: selection, suggestedActions: suggestedActions)
    }
}

/// Lets a row's own recognisers run beside the ones a selectable text label
/// installed for itself (`ChatMessageRow`'s long press and double tap).
private final class MessageGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer,
    ) -> Bool {
        true
    }
}
