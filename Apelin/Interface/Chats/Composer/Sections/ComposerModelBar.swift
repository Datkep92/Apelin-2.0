// Lakr233's Inhouse Code, from FlowDown.
// I CAN DO WHAT THE FUCK I WANT.

import ApelinProtocol
import UIKit

/// FlowDown's model control below the text band, hidden while imports are open.
final class ComposerModelBar: ComposerSectionView {
    let button = ComposerBlockButton(text: String(localized: "Select Model"), image: UIImage(named: "ComposerModel"))
    /// The key that sends, when more than one of them can answer with the
    /// model shown: switching keeps the model, the conversation and its
    /// history, which is the one change that costs the reader nothing.
    private let keyButton = ComposerBlockButton(text: "", image: UIImage(systemName: "key"))
    private let effortButton = ComposerBlockButton(text: String(localized: "High"), image: UIImage(systemName: "brain"))
    private let tierButton = ComposerBlockButton(text: String(localized: "Standard"), image: UIImage(systemName: "bolt"))
    private let stopButton = ComposerBlockButton(
        text: String(localized: "Stop"),
        image: UIImage(systemName: "stop.fill"),
    )
    /// Answers a model that ran out of allowance with the next one, for the
    /// reader who does not want to wait for the automatic tries.
    private let retryButton = ComposerBlockButton(
        text: String(localized: "Retry"),
        image: UIImage(systemName: "arrow.clockwise"),
    )
    // FORK-PERSONALISATION: gửi ngay mở phiên con (owner, 12/12/2026)
    /// The reader's message at once in a conversation of its own, opened from
    /// this one, while this one's turn runs on untouched: shown only while a
    /// turn runs, beside Stop.
    private let sendNowButton = ComposerBlockButton(
        text: String(localized: "Send Now"),
        image: UIImage(systemName: "paperplane.fill"),
    )
    /// Opens the model activation sheet for the account that serves the
    /// model in use: the reader manages their model list without leaving
    /// the conversation.
    private let modelsButton = ComposerBlockButton(
        text: String(localized: "Models"),
        image: UIImage(systemName: "list.bullet"),
    )
    /// The settings of the model shown: its context window, the endpoints its
    /// words and pictures go to, and its image model — per model, so a figure
    /// set here never reaches another, and never leaves this device.
    private let configButton = ComposerBlockButton(
        text: String(localized: "Model Settings"),
        image: UIImage(systemName: "slider.horizontal.3"),
    )
    var onEffortChanged: ((AgentReasoningEffort?) -> Void)?
    var onTierChanged: ((AgentServiceTier?) -> Void)?
    var onRetry: (() -> Void)?
    // FORK-PERSONALISATION: gửi ngay mở phiên con (owner, 12/12/2026)
    /// What the Send Now button does; the owner decides, since only it knows
    /// the conversation the reader is reading.
    var onSendNow: (() -> Void)?
    var onModelsTapped: (() -> Void)?
    var onConfigTapped: (() -> Void)?
    /// The conversation's context, drawn as a ring at the end of the row: the
    /// one control here that shows a figure rather than naming a setting.
    let contextButton = ContextRingButton()
    var onContextTapped: (() -> Void)?
    /// The key the reader picked, which sends the model shown from now on.
    var onKeyChanged: ((AgentAccount) -> Void)?
    private var keyIDs: [String] = []
    private var keyNames: [String] = []
    private var currentKeyID: String?
    private var cancelOutput: (() -> Void)?
    private var compactMode = false

    override func initializeViews() {
        super.initializeViews()
        for control in [button, keyButton, effortButton, tierButton, modelsButton, configButton, retryButton, sendNowButton, stopButton] {
            addSubview(control)
        }
        addSubview(contextButton)
        contextButton.addAction(UIAction { [weak self] _ in self?.onContextTapped?() }, for: .touchUpInside)
        keyButton.showsMenuAsPrimaryAction = true
        keyButton.tintColor = .secondaryLabel
        setControl(keyButton, visible: false)
        effortButton.showsMenuAsPrimaryAction = true
        setControl(effortButton, visible: false)
        tierButton.showsMenuAsPrimaryAction = true
        setControl(tierButton, visible: false)
        modelsButton.tintColor = .secondaryLabel
        setControl(modelsButton, visible: true)
        modelsButton.accessibilityLabel = String(localized: "Manage Models")
        modelsButton.addAction(UIAction { [weak self] _ in self?.onModelsTapped?() }, for: .touchUpInside)
        configButton.tintColor = .secondaryLabel
        setControl(configButton, visible: true)
        configButton.accessibilityLabel = String(localized: "Model Settings")
        configButton.addAction(UIAction { [weak self] _ in self?.onConfigTapped?() }, for: .touchUpInside)
        retryButton.tintColor = .systemOrange
        retryButton.borderColor = .systemOrange.withAlphaComponent(0.5)
        setControl(retryButton, visible: false)
        retryButton.addAction(UIAction { [weak self] _ in self?.onRetry?() }, for: .touchUpInside)
        stopButton.tintColor = .systemRed
        stopButton.borderColor = .systemRed.withAlphaComponent(0.5)
        stopButton.accessibilityLabel = String(localized: "Stop Generating")
        setControl(stopButton, visible: false)
        stopButton.addAction(UIAction { [weak self] _ in self?.cancelOutput?() }, for: .touchUpInside)
        // FORK-PERSONALISATION: gửi ngay mở phiên con (owner, 12/12/2026)
        sendNowButton.tintColor = .systemBlue
        sendNowButton.borderColor = .systemBlue.withAlphaComponent(0.5)
        sendNowButton.accessibilityLabel = String(localized: "Send Now in a New Chat")
        setControl(sendNowButton, visible: false)
        sendNowButton.addAction(UIAction { [weak self] _ in self?.onSendNow?() }, for: .touchUpInside)
        setModelName(nil)
        setVisible(true)
    }

    func setModelName(_ name: String?) {
        updateControls { [self] in
            button.setText(name ?? String(localized: "Select Model"))
            button.accessibilityLabel = String(localized: "Select Model")
            button.accessibilityValue = name
        }
    }

    /// The keys that can send the model shown, when more than one can: the
    /// row then offers the switch, and hides it again when a single key
    /// answers, which says nothing the model button does not. Each key is
    /// named the way Settings names it — the configuration's name, and the
    /// letter of its place where two keys would read alike — a name, never a
    /// secret.
    func setKeys(_ keys: [AgentAccount], selected: AgentAccount?) {
        let ids = keys.map(\.id)
        let names = ModelKeys.labels(keys, title: \.title)
        guard ids != keyIDs || names != keyNames || selected?.id != currentKeyID else { return }
        keyIDs = ids
        keyNames = names
        currentKeyID = selected?.id
        let name = selected.map { ModelKeys.controlName(for: $0, among: keys, title: \.title) }
        updateControls { [self] in
            setControl(keyButton, visible: keys.count > 1)
            keyButton.setText(name ?? "")
            keyButton.accessibilityLabel = String(localized: "API Key")
            keyButton.accessibilityValue = name
        }
        keyButton.menu = keys.count > 1
            ? UIMenu(children: zip(keys, names).map { account, label in
                UIAction(
                    title: label,
                    state: account.id == selected?.id ? .on : .off,
                ) { [weak self] _ in
                    self?.onKeyChanged?(account)
                }
            })
            : nil
    }

    /// The import panel takes this row's place, so the row hands over to it.
    func setVisible(_ visible: Bool) {
        handOver(visible: visible)
        updateControls { [self] in
            isUserInteractionEnabled = visible
            accessibilityElementsHidden = !visible
            heightPublisher.send(visible ? button.intrinsicContentSize.height : 0)
        }
    }

    /// The level a prompt sends, or Default where none is sent: the state an
    /// assumed model starts in, the row that returns it there, and nil for a
    /// model that offers no levels at all (its control is hidden).
    func setEfforts(_ efforts: [AgentReasoningEffort], selected: AgentReasoningEffort?, offersDefault: Bool = false) {
        updateControls { [self] in
            setControl(effortButton, visible: !efforts.isEmpty)
            effortButton.setText(Self.effortTitle(for: selected))
            effortButton.accessibilityLabel = String(localized: "Reasoning Effort")
            effortButton.accessibilityValue = Self.effortTitle(for: selected)
        }
        var rows: [AgentReasoningEffort?] = efforts.map { $0 }
        if offersDefault {
            rows.insert(nil, at: 0)
        }
        effortButton.menu = UIMenu(children: rows.map { effort in
            UIAction(title: Self.effortTitle(for: effort), state: effort == selected ? .on : .off) { [weak self] _ in
                self?.setEfforts(efforts, selected: effort, offersDefault: offersDefault)
                self?.onEffortChanged?(effort)
            }
        })
    }

    /// The standard tier first, then the faster ones the model offers;
    /// hidden for a model that offers none.
    func setTiers(_ tiers: [AgentServiceTier], selected: AgentServiceTier?) {
        updateControls { [self] in
            setControl(tierButton, visible: !tiers.isEmpty)
            tierButton.setText(Self.title(for: selected))
            tierButton.accessibilityLabel = String(localized: "Speed")
            tierButton.accessibilityValue = Self.title(for: selected)
        }
        tierButton.menu = UIMenu(children: ([nil] + tiers).map { tier in
            UIAction(title: Self.title(for: tier), state: tier == selected ? .on : .off) { [weak self] _ in
                self?.setTiers(tiers, selected: tier)
                self?.onTierChanged?(tier)
            }
        })
    }

    /// The owner supplies its live run's cancellation; absent means no output to stop.
    func setOutputCancellation(_ cancel: (() -> Void)?) {
        cancelOutput = cancel
        updateControls { [self] in setControl(stopButton, visible: cancel != nil) }
    }

    /// Shown while a model is left to answer the reader's last message
    /// again, and nothing is running that a second prompt would join.
    func setRetry(_ available: Bool) {
        updateControls { [self] in setControl(retryButton, visible: available) }
    }

    // FORK-PERSONALISATION: gửi ngay mở phiên con (owner, 12/12/2026)
    /// Shown while this conversation is in the middle of a turn: what the
    /// reader typed can go at once to a conversation of its own, opened from
    /// this one, instead of waiting for that turn to end.
    func setSendNow(_ available: Bool) {
        updateControls { [self] in setControl(sendNowButton, visible: available) }
    }

    private func setControl(_ control: UIButton, visible: Bool) {
        control.alpha = visible ? 1 : 0
        control.isUserInteractionEnabled = visible
        control.accessibilityElementsHidden = !visible
    }

    private func updateControls(_ changes: @escaping () -> Void) {
        let update = { [self] in
            changes()
            setNeedsLayout()
            layoutIfNeeded()
        }
        if window != nil, !UIAccessibility.isReduceMotionEnabled {
            doWithAnimation(update)
        } else {
            UIView.performWithoutAnimation(update)
        }
    }

    /// The control's title: the level sent, or Default where nothing is.
    private static func effortTitle(for effort: AgentReasoningEffort?) -> String {
        guard let effort else { return String(localized: "Default") }
        return title(for: effort)
    }

    private static func title(for effort: AgentReasoningEffort) -> String {
        switch effort {
        case .off: String(localized: "Off")
        case .minimal: String(localized: "Minimal")
        case .low: String(localized: "Low")
        case .medium: String(localized: "Medium")
        case .high: String(localized: "High")
        case .xhigh: String(localized: "Extra High")
        case .max: String(localized: "Maximum")
        }
    }

    private static func title(for tier: AgentServiceTier?) -> String {
        switch tier {
        case nil: String(localized: "Standard")
        case .priority: String(localized: "Fast")
        case .ultrafast: String(localized: "Ultrafast")
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let secondaryControls = [keyButton, effortButton, tierButton, modelsButton, configButton, retryButton, sendNowButton, stopButton]
        let spacing: CGFloat = 8
        let modelMin: CGFloat = 44
        // The ring keeps its size whatever the row does around it: it has no
        // title to fold away, and a crowded row takes the width from them.
        let ring = ContextRingButton.side + spacing
        let visibleSecondaries = secondaryControls.filter(\.isUserInteractionEnabled)
        let fullOtherWidth = visibleSecondaries.reduce(CGFloat.zero) { $0 + $1.titledIntrinsicWidth + spacing } + ring
        let needsCompact = bounds.width < (fullOtherWidth + modelMin + spacing)
        if needsCompact != compactMode {
            compactMode = needsCompact
            for control in secondaryControls {
                control.showsTitle = !needsCompact
            }
        }
        let otherWidth: CGFloat
        if compactMode {
            let iconOnlyWidth: CGFloat = 8 + 16 + 8
            otherWidth = visibleSecondaries.reduce(CGFloat.zero) { sum, _ in sum + iconOnlyWidth + spacing } + ring
        } else {
            otherWidth = fullOtherWidth
        }
        let modelWidth = min(button.intrinsicContentSize.width, max(modelMin, bounds.width - otherWidth - spacing))
        var x: CGFloat = 0
        if bounds.width > (modelWidth + otherWidth + spacing) {
            x = (bounds.width - modelWidth - otherWidth) / 2
        }
        let rowHeight = button.intrinsicContentSize.height
        for control in [button, keyButton, effortButton, tierButton, modelsButton, configButton, retryButton, sendNowButton, stopButton] {
            let width = control === button ? modelWidth : control.intrinsicContentSize.width
            control.frame = directionalFrame(
                CGRect(x: x, y: 0, width: width, height: control.intrinsicContentSize.height),
            )
            if control.isUserInteractionEnabled {
                x += width + spacing
            }
        }
        contextButton.frame = directionalFrame(CGRect(
            x: x,
            y: (rowHeight - ContextRingButton.side) / 2,
            width: ContextRingButton.side,
            height: ContextRingButton.side,
        ))
    }

    /// Takes the conversation's latest count: nil while it has none.
    func setContext(_ usage: ChatContextUsage?) {
        contextButton.setUsage(usage)
    }
}
