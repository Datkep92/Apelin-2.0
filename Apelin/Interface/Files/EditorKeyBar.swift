import Runestone
import UIKit

// FORK-PERSONALISATION: hàng phím phụ cho trình soạn thảo (owner, 2026-12-18)

/// The keys a phone keyboard buries, above it: indent, the characters code is
/// made of, undo, redo and putting the keyboard away.
final class EditorKeyBar: UIInputView {
    private weak var editor: TextView?

    private static let symbols = ["{", "}", "(", ")", "[", "]", ";", "\"", "'", "=", "<", ">", "#", "@", "_", "/", "*", "&", "|", "!"]

    init(editor: TextView) {
        self.editor = editor
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: 44), inputViewStyle: .keyboard)

        let keys = UIStackView()
        keys.axis = .horizontal
        keys.spacing = 4
        keys.addArrangedSubview(symbolKey("arrow.right.to.line", label: String(localized: "Indent")) { $0.shiftRight() })
        for symbol in Self.symbols {
            keys.addArrangedSubview(textKey(symbol))
        }
        keys.addArrangedSubview(symbolKey("arrow.uturn.backward", label: String(localized: "Undo")) { $0.undoManager?.undo() })
        keys.addArrangedSubview(symbolKey("arrow.uturn.forward", label: String(localized: "Redo")) { $0.undoManager?.redo() })

        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        let hide = symbolKey("keyboard.chevron.compact.down", label: String(localized: "Hide Keyboard")) { _ = $0.resignFirstResponder() }

        for view in [scroll, hide, keys] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        addSubview(scroll)
        addSubview(hide)
        scroll.addSubview(keys)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 4),
            scroll.trailingAnchor.constraint(equalTo: hide.leadingAnchor, constant: -4),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            hide.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -4),
            hide.centerYAnchor.constraint(equalTo: centerYAnchor),
            keys.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            keys.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            keys.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            keys.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            keys.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func textKey(_ symbol: String) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(symbol, for: .normal)
        button.titleLabel?.font = .monospacedSystemFont(ofSize: 18, weight: .regular)
        button.addAction(UIKit.UIAction { [weak self] _ in
            self?.editor?.insertText(symbol)
        }, for: .touchUpInside)
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true
        return button
    }

    private func symbolKey(_ image: String, label: String, _ act: @escaping @MainActor (TextView) -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: image), for: .normal)
        button.accessibilityLabel = label
        button.addAction(UIKit.UIAction { [weak self] _ in
            guard let editor = self?.editor else { return }
            act(editor)
        }, for: .touchUpInside)
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true
        return button
    }
}
