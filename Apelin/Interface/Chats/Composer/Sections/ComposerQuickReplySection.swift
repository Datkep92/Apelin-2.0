import UIKit

/// A row of reply buttons that sends a predefined text as the reader's
/// next message, so common answers do not have to be typed. Short answers
/// stand side by side; longer ones, such as the numbered choices a question
/// lists, stack one above the other across the composer, since a sentence
/// cut into a third of the width is unreadable.
final class ComposerQuickReplySection: ComposerSectionView {
    var onReply: ((String) -> Void)?

    private var replies: [String] = []
    var isPresentingReplies: Bool { !replies.isEmpty }
    private let stack = UIStackView()

    /// A button wider than this much text reads as a sentence, not a chip.
    private static let longTitleLength = 16
    private static let gap: CGFloat = 8
    private static let verticalGap: CGFloat = 6

    override func initializeViews() {
        super.initializeViews()
        stack.axis = .horizontal
        stack.spacing = Self.gap
        stack.distribution = .fillEqually
        addSubview(stack)
        alpha = 0
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
    }

    func show(_ replies: [String]) {
        guard self.replies != replies else { return }
        self.replies = replies
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for reply in replies {
            let button = UIButton(type: .system)
            var style = UIButton.Configuration.tinted()
            style.title = reply
            style.cornerStyle = .medium
            style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = .preferredFont(forTextStyle: .subheadline)
                return attributes
            }
            button.configuration = style
            button.titleLabel?.numberOfLines = 2
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.contentHorizontalAlignment = isStacked ? .leading : .center
            button.addAction(UIAction { [weak self] _ in self?.onReply?(reply) }, for: .touchUpInside)
            button.accessibilityLabel = reply
            stack.addArrangedSubview(button)
        }
        applyAxis()
        let visible = !replies.isEmpty
        alpha = visible ? 1 : 0
        isUserInteractionEnabled = visible
        accessibilityElementsHidden = !visible
        heightPublisher.send(visible ? layoutContent() : 0)
        superview?.setNeedsLayout()
    }

    /// Answers are put one under another when any of them is too long to sit
    /// beside the others, or when there are more than can fit across.
    private var isStacked: Bool {
        replies.count > 3 || replies.contains { $0.count > Self.longTitleLength }
    }

    private func applyAxis() {
        let stacked = isStacked
        stack.axis = stacked ? .vertical : .horizontal
        stack.spacing = stacked ? Self.verticalGap : Self.gap
        stack.distribution = stacked ? .fill : .fillEqually
        for case let button as UIButton in stack.arrangedSubviews {
            button.contentHorizontalAlignment = stacked ? .leading : .center
            if var style = button.configuration {
                // A stacked button fills the width it is given; its words keep
                // the padding, so the text does not touch the edge.
                style.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
                button.configuration = style
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !replies.isEmpty else { return }
        heightPublisher.send(layoutContent())
    }

    @discardableResult
    private func layoutContent() -> CGFloat {
        let width = max(1, bounds.width + horizontalAdjustment)
        let font = UIFont.preferredFont(forTextStyle: .subheadline)
        let sideInsets = isStacked ? 28 : 0
        let textWidth = max(40, width - sideInsets)
        let heights: [CGFloat] = replies.map { reply in
            let measured = (reply as NSString).boundingRect(
                with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font],
                context: nil,
            ).height
            return max(36, ceil(min(measured, font.lineHeight * 2) + 20))
        }
        let stacked = isStacked
        let stackHeight = stacked
            ? heights.reduce(0, +) + Self.verticalGap * CGFloat(max(0, replies.count - 1))
            : (heights.max() ?? 36)
        stack.frame = CGRect(x: 0, y: 0, width: width, height: stackHeight)
        if !stacked {
            // Laid out flat, each button gets the widest title's height.
            for case let button as UIButton in stack.arrangedSubviews {
                button.invalidateIntrinsicContentSize()
            }
        }
        return stackHeight + 8
    }
}
