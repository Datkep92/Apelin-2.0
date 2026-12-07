import UIKit

/// The conversation's context as a ring: the share of the model's window its
/// last prompt took up. It is a control like the ones beside it in the model
/// bar, drawing its state where they name theirs, and tapping it opens the
/// sheet behind the figures.
///
/// No figure is drawn as none: before the model answered once, or when it
/// named no window, the ring shows an empty track rather than 0%, which would
/// be a claim the app cannot make.
final class ContextRingButton: UIControl {
    /// The side every ring is drawn at. The bar's row is taller, so the ring
    /// sits centred in it and keeps its size when the row's titles fold away.
    static let side: CGFloat = 26

    /// Drawn lines: the whole circle, then the share the conversation used.
    private let trackLayer = CAShapeLayer()
    private let barLayer = CAShapeLayer()
    private let percentLabel = UILabel()
    private let lineWidth: CGFloat = 2.6
    /// The share last drawn, so a new one grows from it rather than from the
    /// start of the circle.
    private var drawnShare: CGFloat = 0
    private var usage: ChatContextUsage?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityLabel = String(localized: "Chat Context")
        accessibilityTraits = .button
        for line in [trackLayer, barLayer] {
            line.fillColor = UIColor.clear.cgColor
            line.lineWidth = lineWidth
            line.lineCap = .round
            layer.addSublayer(line)
        }
        trackLayer.strokeColor = UIColor.separator.withAlphaComponent(0.3).cgColor
        percentLabel.font = .systemFont(ofSize: 9, weight: .bold)
        percentLabel.textAlignment = .center
        percentLabel.adjustsFontSizeToFitWidth = true
        percentLabel.minimumScaleFactor = 0.7
        percentLabel.isUserInteractionEnabled = false
        addSubview(percentLabel)
        apply(animated: false)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init(frame:)")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: Self.side, height: Self.side)
    }

    override var isHighlighted: Bool {
        didSet {
            guard !UIAccessibility.isReduceMotionEnabled else { return }
            UIView.animate(withDuration: 0.12) {
                self.alpha = self.isHighlighted ? 0.5 : 1
            }
        }
    }

    /// Takes the conversation's latest count: nil while it has none, which
    /// leaves an empty track that cannot be tapped.
    func setUsage(_ usage: ChatContextUsage?) {
        guard usage != self.usage else { return }
        self.usage = usage
        apply(animated: window != nil && !UIAccessibility.isReduceMotionEnabled)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        guard side > 0 else { return }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let radius = max(0, side / 2 - lineWidth / 2)
        for line in [trackLayer, barLayer] {
            line.frame = bounds
        }
        trackLayer.path = UIBezierPath(
            arcCenter: center, radius: radius,
            startAngle: 0, endAngle: .pi * 2, clockwise: true,
        ).cgPath
        barLayer.path = UIBezierPath(
            arcCenter: center, radius: radius,
            startAngle: -CGFloat.pi / 2, endAngle: CGFloat.pi / 2 * 3, clockwise: true,
        ).cgPath
        barLayer.strokeEnd = drawnShare
        percentLabel.frame = bounds.insetBy(dx: 3, dy: 3)
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        guard previous?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        apply(animated: false)
    }

    /// Draws what `usage` says: the share, the colour of that share, the
    /// whole percentage inside, and what VoiceOver reads instead.
    private func apply(animated: Bool) {
        let share = CGFloat(usage?.share ?? 0)
        let percent = usage?.percent
        // The share the session compacts at, as the session named it. No figure
        // named is no claim: the chat's own note and the sheet both stay silent
        // at an unnamed threshold, and a ring that invented one would warn at a
        // point nothing acts at.
        let threshold = usage?.compactThreshold.map { CGFloat($0) } ?? 0
        let color: UIColor
        if share >= 0.9 {
            color = .systemRed
        } else if threshold > 0, share >= threshold {
            color = .systemOrange
        } else {
            // A gauge, not an accent: the calm colour says "room left", so it
            // stays blue where the app's accent is black or white.
            color = .systemBlue
        }
        percentLabel.text = percent.map { "\($0)" }
        percentLabel.textColor = color
        isUserInteractionEnabled = share > 0
        // A ring with no figure cannot be tapped, and VoiceOver is told so
        // rather than being offered a button that does nothing.
        accessibilityTraits = share > 0 ? .button : [.button, .notEnabled]
        accessibilityValue = usage.flatMap {
            ContextBudget.note(
                used: $0.prompt,
                window: $0.contextWindow,
                compactThreshold: $0.compactThreshold,
                estimated: $0.windowEstimated,
            )
        } ?? String(localized: "No figures yet")

        barLayer.strokeColor = color.cgColor
        let previous = drawnShare
        drawnShare = share
        guard animated, previous != share else {
            barLayer.strokeEnd = share
            return
        }
        let grow = CABasicAnimation(keyPath: "strokeEnd")
        grow.fromValue = previous
        grow.toValue = share
        grow.duration = 0.3
        grow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        barLayer.strokeEnd = share
        barLayer.add(grow, forKey: "strokeEnd")
    }
}
