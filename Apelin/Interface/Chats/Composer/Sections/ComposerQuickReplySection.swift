import UIKit

/// The reply buttons a finished assistant message offers: its words sent back
/// as the reader's next message, so a common answer does not have to be typed.
/// Short answers stand side by side; longer ones, such as the numbered choices
/// a question lists, go one under another across the composer, because a
/// sentence squeezed into a third of the width cannot be read.
final class ComposerQuickReplySection: ComposerSectionView {
    var onReply: ((String) -> Void)?

    private var replies: [String] = []
    private var buttons: [UIButton] = []
    var isPresentingReplies: Bool { !replies.isEmpty }

    /// A title longer than this reads as a sentence, not a chip.
    private static let longTitleLength = 16
    /// Answers beyond this many fill the composer, so they are not offered.
    private static let gap: CGFloat = 8
    private static let verticalGap: CGFloat = 6
    /// The padding inside a button, either side of its words.
    private static let textInset: CGFloat = 14
    private static let compactInset: CGFloat = 8
    private static let minimumHeight: CGFloat = 40
    /// A title is read on three lines at most.
    private static let maximumLines = 3
    /// The space between the buttons and what is under them.
    private static let bottomSpacing: CGFloat = 8

    override func initializeViews() {
        super.initializeViews()
        clipsToBounds = true
        alpha = 0
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
    }

    func show(_ replies: [String]) {
        guard self.replies != replies else { return }
        self.replies = replies
        buttons.forEach { $0.removeFromSuperview() }
        buttons = replies.map(makeButton)
        let visible = !replies.isEmpty
        alpha = visible ? 1 : 0
        isUserInteractionEnabled = visible
        accessibilityElementsHidden = !visible
        heightPublisher.send(visible ? layoutContent() : 0)
        superview?.setNeedsLayout()
    }

    private func makeButton(for reply: String) -> UIButton {
        let stacked = isStacked
        let button = UIButton(type: .system)
        var style = UIButton.Configuration.tinted()
        style.title = reply
        style.cornerStyle = .medium
        style.titleAlignment = stacked ? .leading : .center
        style.titleLineBreakMode = .byWordWrapping
        let inset = stacked ? Self.textInset : Self.compactInset
        style.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: inset, bottom: 10, trailing: inset)
        style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = Self.font
            return attributes
        }
        button.configuration = style
        button.contentHorizontalAlignment = stacked ? .leading : .center
        button.titleLabel?.numberOfLines = Self.maximumLines
        button.addAction(UIAction { [weak self] _ in self?.onReply?(reply) }, for: .touchUpInside)
        // Its words are the whole label, and the title alone may be cut.
        button.accessibilityLabel = reply
        addSubview(button)
        return button
    }

    /// Answers go one under another when any is too long to sit beside the
    /// others, or when there are more than fit across the composer.
    private var isStacked: Bool {
        replies.count > 4
            || replies.contains { $0.count > Self.longTitleLength }
    }

    private static var font: UIFont {
        UIFont.preferredFont(forTextStyle: .subheadline)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !replies.isEmpty else { return }
        heightPublisher.send(layoutContent())
    }

    /// Places the buttons at their measured heights and answers how tall the
    /// band is, spacing included.
    @discardableResult
    private func layoutContent() -> CGFloat {
        let width = max(1, bounds.width + horizontalAdjustment)
        let stacked = isStacked
        let heights = replies.map { height(of: $0, width: width, stacked: stacked) }
        var y: CGFloat = 0
        if stacked {
            for (index, button) in buttons.enumerated() {
                button.frame = CGRect(x: 0, y: y, width: width, height: heights[index])
                y += heights[index] + Self.verticalGap
            }
            y -= Self.verticalGap
        } else {
            let height = heights.max() ?? Self.minimumHeight
            let count = CGFloat(max(buttons.count, 1))
            let buttonWidth = max(1, (width - Self.gap * (count - 1)) / count)
            for (index, button) in buttons.enumerated() {
                button.frame = CGRect(
                    x: (buttonWidth + Self.gap) * CGFloat(index),
                    y: 0,
                    width: buttonWidth,
                    height: height
                )
            }
            y = height
        }
        return y + Self.bottomSpacing
    }

    /// How tall a button needs to be for its words at `width`: one line, or
    /// two when they wrap, and never less than a comfortable tap target.
    private func height(of reply: String, width: CGFloat, stacked: Bool) -> CGFloat {
        let inset = stacked ? Self.textInset : Self.compactInset
        let textWidth = max(40, width - inset * 2)
        let font = Self.font
        let measured = (reply as NSString).boundingRect(
            with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font],
            context: nil).height
        // The measurement carries the font's leading, so a one-line title
        // measures a little over one line height; rounding, not ceiling,
        // counts the lines actually used.
        let lines = min(max(1, (measured / max(font.lineHeight, 1)).rounded()), CGFloat(Self.maximumLines))
        // The configuration already pads 10 points above and below the words.
        return max(Self.minimumHeight, lines * font.lineHeight + 20)
    }
}
