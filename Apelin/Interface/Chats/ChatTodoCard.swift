// FORK-PERSONALISATION: thẻ "Việc còn lại" (danh sách việc của phiên) (owner, 2026-12-10)
import ApelinProtocol
import SnapKit
import UIKit

/// The to-do card: the list of work that outlives the turn, above the plan bar
/// and the composer. Closed it is one line — how far the list has got and what
/// is left — and opened it is the items themselves, the ones still to do first
/// and the ones done after, each in the order the session wrote it.
///
/// It draws and it decides nothing: the list lives in the session, and the app
/// follows its `todo` events (`ChatTodo`, `ChatRuntime.todos`), so the card and
/// the model never disagree about it. Apart from the plan bar, which is the bar
/// of the run under way and carries the controls for it; the to-do card carries
/// no controls, only the list.
///
/// Visual: the same floating rounded glass surface as the plan bar, a compact
/// header and (when opened) a small list of status-marked items.
final class ChatTodoCard: UIView {
    /// The room it now needs changed: opening or closing the items is the
    /// card's own doing, and the height it is given is its host's, which moves
    /// the conversation list with it.
    var onHeightChange: (() -> Void)?

    /// The list drawn, nil while the conversation has none.
    private(set) var list: AgentTodoList?
    /// Whether the reader opened the items.
    private(set) var isExpanded = false

    /// Items given room at once. A list with more of them scrolls, so a long
    /// list does not swallow the conversation.
    static let visibleItems = 5
    static let headerHeight: CGFloat = 42
    static let itemHeight: CGFloat = 32
    static let cornerRadius: CGFloat = 16
    static let surfaceInset: CGFloat = 10

    private let surface = UIView()
    private let content = UIStackView()
    private let header = UIButton(type: .system)
    private let chevron = UIImageView()
    private let scroll = UIScrollView()
    private let items = UIStackView()
    private let more = UILabel()

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        clipsToBounds = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.10
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 3)

        surface.layer.cornerRadius = Self.cornerRadius
        surface.layer.cornerCurve = .continuous
        surface.clipsToBounds = true
        addSubview(surface)
        surface.snp.makeConstraints { make in
            make.edges.equalTo(self).inset(UIEdgeInsets(
                top: 1,
                left: Self.surfaceInset,
                bottom: 1,
                right: Self.surfaceInset
            ))
        }

        let background: UIVisualEffectView
        if #available(iOS 26, *) {
            let glass = UIGlassEffect()
            glass.isInteractive = true
            background = UIVisualEffectView(effect: glass)
        } else {
            background = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
        }
        background.layer.cornerRadius = Self.cornerRadius
        background.layer.cornerCurve = .continuous
        background.clipsToBounds = true
        surface.addSubview(background)
        background.snp.makeConstraints { $0.edges.equalToSuperview() }

        let separator = UIView()
        separator.backgroundColor = .separator.withAlphaComponent(0.35)
        surface.addSubview(separator)
        separator.snp.makeConstraints { make in
            make.leading.top.trailing.equalToSuperview()
            make.height.equalTo(1 / max(traitCollection.displayScale, 1))
        }

        content.axis = .vertical
        content.spacing = 4
        surface.addSubview(content)
        content.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 5, left: 8, bottom: 5, right: 8))
        }

        var headerConfig = UIButton.Configuration.plain()
        headerConfig.image = UIImage(systemName: "checklist")
        headerConfig.imagePadding = 8
        headerConfig.contentInsets = .init(top: 0, leading: 10, bottom: 0, trailing: 32)
        headerConfig.background.cornerRadius = 8
        headerConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .preferredFont(forTextStyle: .subheadline).with(weight: .semibold)
            return outgoing
        }
        header.configuration = headerConfig
        header.contentHorizontalAlignment = .leading
        header.titleLabel?.font = .preferredFont(forTextStyle: .subheadline).with(weight: .semibold)
        header.titleLabel?.numberOfLines = 1
        header.titleLabel?.lineBreakMode = .byTruncatingTail
        header.tintColor = .label
        header.addAction(UIAction { [weak self] _ in self?.toggle() }, for: .touchUpInside)
        header.layer.cornerRadius = 12
        header.layer.cornerCurve = .continuous
        chevron.image = UIImage(systemName: "chevron.compact.down")
        chevron.tintColor = .secondaryLabel
        chevron.contentMode = .scaleAspectFit
        header.addSubview(chevron)
        chevron.snp.makeConstraints { make in
            make.trailing.equalToSuperview().inset(11)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(14)
        }
        header.snp.makeConstraints { make in
            make.height.equalTo(Self.headerHeight)
        }

        scroll.showsVerticalScrollIndicator = true
        scroll.alwaysBounceVertical = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.layer.cornerRadius = 10
        scroll.layer.cornerCurve = .continuous
        scroll.addSubview(items)
        items.axis = .vertical
        items.spacing = 2
        items.snp.makeConstraints { make in
            make.top.bottom.equalTo(scroll.contentLayoutGuide)
            make.leading.trailing.equalTo(scroll.frameLayoutGuide)
        }

        more.font = .preferredFont(forTextStyle: .footnote)
        more.textColor = .tertiaryLabel
        more.numberOfLines = 1
        more.isAccessibilityElement = true
        more.snp.makeConstraints { make in
            make.height.equalTo(Self.itemHeight)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init()")
    }

    /// The room it asks for: nothing at all when the conversation has no list;
    /// otherwise the surface, the line, and (when opened) its items.
    var preferredHeight: CGFloat {
        guard let list, !list.items.isEmpty else { return 0 }
        let hairline = 1 / max(traitCollection.displayScale, 1)
        let verticalInset: CGFloat = 4
        guard isExpanded else {
            return hairline + verticalInset + Self.headerHeight + verticalInset
        }
        let shown = min(list.items.count, Self.visibleItems)
        let beyond = list.items.count > shown ? Self.itemHeight : 0
        return hairline + verticalInset
            + Self.headerHeight + 4
            + (CGFloat(shown) * Self.itemHeight) + beyond + 4
            + verticalInset
    }

    /// Draws `list`, keeping the card as open or as closed as the reader left
    /// it, and taking it away when there is none. Drawing the list it is
    /// already drawing changes nothing but the line: a refresh comes with every
    /// batch of a turn, and rebuilding on each of them would take the items away
    /// from under a reader.
    func show(_ newList: AgentTodoList?) {
        guard let newList, !newList.items.isEmpty else {
            guard list != nil else { return }
            list = nil
            isExpanded = false
            clear()
            return
        }
        if list?.items == newList.items {
            list = newList
            updateHeader(newList)
            return
        }
        list = newList
        rebuild(newList)
    }

    private func updateHeader(_ list: AgentTodoList) {
        let line = ChatTodo.line(for: list)
        var config = header.configuration ?? .plain()
        config.title = line
        config.image = UIImage(systemName: list.openCount > 0 ? "checklist" : "checkmark.circle.fill")
        header.configuration = config
        header.accessibilityLabel = String(localized: "To-do list")
        header.accessibilityValue = line
        header.accessibilityHint = isExpanded
            ? String(localized: "Double tap to hide the to-do list")
            : String(localized: "Double tap to show the to-do list")
    }

    private func toggle() {
        guard let list else { return }
        isExpanded.toggle()
        rebuild(list)
        onHeightChange?()
    }

    private func rebuild(_ list: AgentTodoList) {
        clear()
        updateHeader(list)
        chevron.image = UIImage(systemName: isExpanded ? "chevron.compact.up" : "chevron.compact.down")
        let chevronAngle: CGFloat = isExpanded ? .pi : 0
        let chevronDuration = UIAccessibility.isReduceMotionEnabled ? 0 : 0.2
        UIView.animate(withDuration: chevronDuration, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
            self.chevron.transform = CGAffineTransform(rotationAngle: chevronAngle)
        }
        content.addArrangedSubview(header)
        guard isExpanded else { return }

        // The work still to do first, in the order the session wrote it, and
        // the finished items after it; each row keeps its item's own number, so
        // the numbers need not run in order.
        let order = list.items.indices.filter { !list.items[$0].done }
            + list.items.indices.filter { list.items[$0].done }
        var rendered: [UIView] = []
        for index in order {
            let row = makeItemRow(list.items[index], number: index + 1)
            row.alpha = 0
            items.addArrangedSubview(row)
            rendered.append(row)
        }
        let fadeDuration = UIAccessibility.isReduceMotionEnabled ? 0 : 0.22
        UIView.animate(withDuration: fadeDuration, delay: 0.04, options: [.beginFromCurrentState, .curveEaseOut]) {
            for row in rendered { row.alpha = 1 }
        }
        content.addArrangedSubview(scroll)
        let shown = min(list.items.count, Self.visibleItems)
        scroll.snp.remakeConstraints { make in make.height.equalTo(CGFloat(shown) * Self.itemHeight) }

        if list.items.count > shown {
            more.text = String(localized: "Scroll for the other items")
            more.accessibilityLabel = String(localized: "More items")
            content.addArrangedSubview(more)
        }
    }

    /// One item's row: its mark, its number and its text, the finished ones on
    /// the accent's faint ground. The label is the row's accessibility element,
    /// carrying the item's number and text and, as its value, whether it is done.
    private func makeItemRow(_ item: AgentTodoItem, number: Int) -> UIView {
        let row = UIView()
        row.layer.cornerCurve = .continuous
        if item.done {
            row.backgroundColor = AppAccent.color(glass: .systemBlue).withAlphaComponent(0.08)
            row.layer.cornerRadius = 8
        }
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .footnote).with(weight: .medium)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        label.textColor = item.done ? .secondaryLabel : .label
        label.text = "\(ChatTodo.mark(item.done)) \(number). \(item.text)"
        label.accessibilityLabel = "\(number). \(item.text)"
        label.accessibilityValue = ChatTodo.state(item.done)
        row.addSubview(label)
        label.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(8)
            make.top.bottom.equalToSuperview()
        }
        row.snp.makeConstraints { make in make.height.equalTo(Self.itemHeight) }
        return row
    }

    private func clear() {
        for view in content.arrangedSubviews {
            content.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for view in items.arrangedSubviews {
            items.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
    }
}
