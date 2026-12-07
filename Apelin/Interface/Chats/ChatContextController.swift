import UIKit

/// The figures behind the composer's context ring, as a sheet: what the last
/// request counted, the window it was read against, and the share at which
/// the session compacts the conversation — with the compaction a tap away.
///
/// A model that named no window has no share to show, so the sheet says what
/// it does know and marks a window the app only guessed with `~`.
final class ChatContextController: UIViewController {
    private let usage: ChatContextUsage?
    private let canCompact: Bool
    private let onCompact: () -> Void

    /// `usage` is nil for a conversation no model has answered yet;
    /// `onCompact` runs after the sheet has gone.
    init(usage: ChatContextUsage?, canCompact: Bool, onCompact: @escaping () -> Void) {
        self.usage = usage
        self.canCompact = canCompact
        self.onCompact = onCompact
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init(usage:canCompact:onCompact:)")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = String(localized: "Chat Context")
        navigationItem.largeTitleDisplayMode = .never

        let subtitle = UILabel()
        subtitle.font = .preferredFont(forTextStyle: .subheadline)
        subtitle.adjustsFontForContentSizeCategory = true
        subtitle.textColor = .secondaryLabel
        subtitle.numberOfLines = 0
        subtitle.text = usage.flatMap {
            ContextBudget.note(
                used: $0.prompt,
                window: $0.contextWindow,
                compactThreshold: $0.compactThreshold,
                estimated: $0.windowEstimated,
            )
        } ?? String(localized: "No figures yet")

        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 0
        for (name, value) in figures() {
            rows.addArrangedSubview(row(name: name, value: value))
        }

        let compact = UIButton(configuration: .filled())
        compact.configuration?.title = String(localized: "Compact Context")
        compact.configuration?.image = UIImage(systemName: "doc.text")
        compact.isEnabled = canCompact
        compact.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let action = self.onCompact
            self.dismiss(animated: true, completion: action)
        }, for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [subtitle, rows, compact])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            compact.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    /// The sheet's lines, in the order it reads them: what the request
    /// counted, then the room it was read against. A conversation with no
    /// answer yet has nothing to list.
    private func figures() -> [(String, String)] {
        guard let usage else { return [] }
        var rows: [(String, String)] = [
            (String(localized: "Prompt Tokens"), Self.number(usage.prompt)),
        ]
        if usage.cacheRead > 0, usage.prompt > 0 {
            let share = "\(usage.cacheRead * 100 / usage.prompt)%"
            rows.append((String(localized: "Cache Read"), "\(Self.number(usage.cacheRead)) · \(share)"))
        }
        if usage.cacheWrite > 0, usage.prompt > 0 {
            let share = "\(usage.cacheWrite * 100 / usage.prompt)%"
            rows.append((String(localized: "Cache Write"), "\(Self.number(usage.cacheWrite)) · \(share)"))
        }
        if usage.output > 0 {
            rows.append((String(localized: "Output Tokens"), Self.number(usage.output)))
        }
        if let window = usage.contextWindow {
            rows.append((
                String(localized: "Context Window"),
                (usage.windowEstimated ? "~" : "") + ContextBudget.short(window),
            ))
        }
        if let threshold = usage.compactThreshold, threshold > 0 {
            let percent = Int((threshold * 100).rounded())
            var line = "\(percent)%"
            if let window = usage.contextWindow {
                line += " · \(ContextBudget.short(Int(Double(window) * threshold)))"
            }
            rows.append((String(localized: "Compacts At"), line))
        }
        return rows
    }

    /// `value` in the reader's own digits, grouped: 38 210, 1 940.
    private static func number(_ value: Int) -> String {
        NumberFormatter.localizedString(from: NSNumber(value: value), number: .decimal)
    }

    private func row(name: String, value: String) -> UIView {
        let titleLabel = UILabel()
        titleLabel.text = name
        titleLabel.font = .preferredFont(forTextStyle: .subheadline)
        titleLabel.adjustsFontForContentSizeCategory = true
        let valueLabel = UILabel()
        valueLabel.text = value
        valueLabel.font = UIFont.preferredFont(forTextStyle: .subheadline).with(weight: .semibold)
        valueLabel.adjustsFontForContentSizeCategory = true
        valueLabel.textAlignment = .right

        let line = UIStackView(arrangedSubviews: [titleLabel, valueLabel])
        line.axis = .horizontal
        line.alignment = .firstBaseline
        line.spacing = 12

        let separator = UIView()
        separator.backgroundColor = .separator
        separator.heightAnchor.constraint(equalToConstant: 1 / max(traitCollection.displayScale, 1)).isActive = true

        let pair = UIStackView(arrangedSubviews: [line, separator])
        pair.axis = .vertical
        pair.spacing = 8
        pair.isLayoutMarginsRelativeArrangement = true
        pair.layoutMargins = UIEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        return pair
    }
}
