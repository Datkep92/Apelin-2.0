import UIKit

/// A row of reply buttons that sends a predefined text as the reader's
/// next message, so common answers do not have to be typed. Short answers
/// stand side by side; longer ones, such as the numbered choices a question
/// lists, stack one above the other across the composer, since a sentence
/// cut to a third of the width is unreadable.
final class ComposerQuickReplySection: ComposerSectionView {
    var onReply: ((String) -> Void)?

    private var replies: [String] = []
    var isPresentingReplies: Bool { !replies.isEmpty }
    private let stack = UIStackView()

    /// A title longer than this reads as a sentence, not a chip.
    private static let longTitleLength = 16
    private static let gap: CGFloat = 8
    private static let verticalGap: CGFloat = 6
    /// The padding inside a button, along its text.
    private static let textInset: CGFloat = 14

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
        let stacked = isStacked
        stack.axis = stacked ? .vertical : .horizontal
        stack.spacing = stacked ? Self.verticalGap : Self.gap
        stack.distribution = stacked ? .fill : .fillEqually
        for reply in replies {
            let button = UIButton(type: .system)
            var style = UIButton.Configuration.tinted()
            style.title = reply
            style.cornerStyle = .medium
            style.titleAlignment = stacked ? .leading : .center
            style.titleLineBreakMode = .byTruncatingTail
            style.contentInsets = NSDirectionalEdgeInsets(
                top: 10, leading: stacked ? Self.textInset : 8,
                bottom: 10, trailing: stacked ? Self.textInset : 8,
            )
            style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = .preferredFont(forTextStyle: .subheadline)
                return attributes
            }
            button.configuration = style
            button.titleLabel?.numberOfLines = 2
            button.addAction(UIAction { [weak self] _ in self?.onReply?(reply) }, for: .touchUpInside)
            button.accessibilityLabel = reply
            stack.addArrangedSubview(button)
        }
        let visible = !replies.isEmpty
        alpha = visible ? 1 : 0
        isUserInteractionEnabled = visible
        accessibilityElementsHidden = !visible
        stack.frame = CGRect(x: 0, y: 0, width: max(1, bounds.width + horizontalAdjustment), height: stackedHeight())
        heightPublisher.send(visible ? layoutContent() : 0)
        superview?.setNeedsLayout()
    }

    /// Answers go one under another when any is too long to sit beside the
    /// others, or when there are more than fit across the composer.
    private var isStacked: Bool {
        replies.count > 3 || replies.contains { $0.count > Self.longTitleLength }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !replies.isEmpty else { return }
        heightPublisher.send(layoutContent())
    }

    @discardableResult
    private func layoutContent() -> CGFloat {
        let width = max(1, bounds.width + horizontalAdjustment)
        let height = stackedHeight()
        stack.frame = CGRect(x: 0, y: 0, width: width, height: height)
        return height + 8
    }

    /// What the stack needs at the width it was last given: the tallest
    /// button when the answers stand side by side, the sum of them when they
    /// are stacked.
    private func stackedHeight() -> CGFloat {
        guard isStacked else { return 40 }
        let width = max(1, bounds.width + horizontalAdjustment)
        let font = UIFont.preferredFont(forTextStyle: .subheadline)
        let textWidth = max(40, width - Self.textInset * 2)
        let heights = replies.map { reply -> CGFloat in
            let measured = (reply as NSString).boundingRect(
                with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font],
                context: nil,
            ).height
            return max(40, ceil(min(measured, font.lineHeight * 2) + 20))
        }
        return heights.reduce(0, +) + Self.verticalGap * CGFloat(max(0, replies.count - 1))
    }
}
