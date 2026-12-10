import UIKit

/// Máy tính ở cùng Wi-Fi: máy đã ghép đôi và máy vừa dò thấy. Chạm một máy đã
/// ghép đôi để mở, chạm máy mới để nhập mã 6 số và ghép đôi.
final class ComputersController: TableController {
    private enum Section: Int, CaseIterable {
        case saved
        case inbound
        case nearby
    }

    private enum Row {
        case computer(SavedComputer)
        case found(ComputerDiscovery.Found)
        case inbound(String)
        case hint
    }

    private let link = ComputerLink.shared
    private var saved: [SavedComputer] = []
    private var nearby: [ComputerDiscovery.Found] = []
    private var inbound: [String] = []

    init() {
        super.init(style: .insetGrouped)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Computers")
        navigationItem.backButtonDisplayMode = .minimal
        reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        link.onChange = { [weak self] in self?.reload() }
        link.start()
        link.askForLocalNetwork()
        reload()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        link.onChange = nil
    }

    private func reload() {
        saved = link.saved
        nearby = link.discovered.filter { found in !saved.contains { $0.id == found.id } }
        inbound = link.inbound
        tableView.reloadData()
    }

    private func rows(in section: Section) -> [Row] {
        switch section {
        case .saved:
            return saved.isEmpty ? [] : saved.map { .computer($0) }
        case .inbound:
            return inbound.isEmpty ? [] : inbound.reversed().map { .inbound($0) }
        case .nearby:
            return nearby.isEmpty && saved.isEmpty ? [.hint] : nearby.map { .found($0) }
        }
    }

    override func numberOfSections(in _: UITableView) -> Int {
        let sections = Section.allCases.filter { !rows(in: $0).isEmpty }
        return sections.count
    }

    private func section(at index: Int) -> Section {
        Section.allCases.filter { !rows(in: $0).isEmpty }[index]
    }

    override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows(in: self.section(at: section)).count
    }

    override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch self.section(at: section) {
        case .saved: return String(localized: "Computers")
        case .inbound: return String(localized: "From the Computer")
        case .nearby: return String(localized: "Nearby")
        }
    }

    override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
        let last = numberOfSections(in: tableView) - 1
        guard section == last else { return nil }
        return String(localized: "Open the helper on your computer and keep its window running.")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "computer")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "computer")
        var content = UIListContentConfiguration.subtitleCell()
        var detail: String?
        var accessory = UITableViewCell.AccessoryType.none
        var selectable = false
        switch rows(in: section(at: indexPath.section))[indexPath.row] {
        case let .computer(computer):
            content.text = computer.name
            if link.state == .connected(computer.name) {
                detail = String(localized: "Connected")
                selectable = true
                accessory = .disclosureIndicator
            } else if link.state == .connecting(computer.name) {
                detail = String(localized: "Connecting…")
            } else {
                detail = String(localized: "Not Connected")
                selectable = true
                accessory = .disclosureIndicator
            }
        case let .found(found):
            content.text = found.name
            detail = found.address
            accessory = .none
            selectable = true
        case let .inbound(line):
            content.text = line
            accessory = .disclosureIndicator
            selectable = true
        case .hint:
            content.text = String(localized: "No computers found. Open the helper on your computer and keep its window running.")
            selectable = false
        }
        content.secondaryText = detail
        if case .hint = rows(in: section(at: indexPath.section))[indexPath.row] {
            content = UIListContentConfiguration.explanatoryCell()
            content.text = String(localized: "No computers found. Open the helper on your computer and keep its window running.")
        }
        cell.contentConfiguration = content
        cell.accessoryType = accessory
        cell.selectionStyle = selectable ? .default : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch rows(in: section(at: indexPath.section))[indexPath.row] {
        case let .computer(computer):
            if link.state == .connected(computer.name) {
                navigationController?.pushViewController(ComputerWorkController(name: computer.name), animated: true)
            } else {
                choose(computer, at: indexPath)
            }
        case let .found(found):
            askForCode(for: found)
        case let .inbound(line):
            showInbound(line)
        case .hint:
            break
        }
    }

    /// Nội dung đầy đủ của một việc máy tính gửi sang, khi chạm vào hàng.
    private func showInbound(_ line: String) {
        let alert = UIAlertController(
            title: String(localized: "From the Computer"),
            message: line,
            preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "Done"), style: .default))
        present(alert, animated: true)
    }

    /// Máy đang không nối: chọn đánh thức máy, giữ máy không ngủ, hay mở ô lệnh.
    /// Máy đang ngủ thì lệnh không tới được, nên đánh thức đứng đầu — nhưng máy
    /// chỉ tỉnh khi BIOS và Windows đã cho phép, nên vẫn phải mở ô lệnh được.
    private func choose(_ computer: SavedComputer, at indexPath: IndexPath) {
        let alert = UIAlertController(
            title: computer.name,
            message: link.maybeAsleep(computer)
                ? String(localized: "Not answering")
                : nil,
            preferredStyle: .actionSheet,
        )
        alert.addAction(UIAlertAction(title: String(localized: "Wake the Computer"), style: .default) { [weak self] _ in
            self?.wake(computer)
        })
        alert.addAction(UIAlertAction(title: String(localized: "Keep the Computer Awake"), style: .default) { [weak self] _ in
            self?.keepAwake(true, computer: computer)
        })
        alert.addAction(UIAlertAction(title: String(localized: "Stop Keeping Awake"), style: .default) { [weak self] _ in
            self?.keepAwake(false, computer: computer)
        })
        alert.addAction(UIAlertAction(title: String(localized: "Open in Terminal"), style: .default) { [weak self] _ in
            guard let self else { return }
            self.link.reconnect()
            self.navigationController?.pushViewController(
                ComputerWorkController(name: computer.name),
                animated: true,
            )
        })
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        if let popover = alert.popoverPresentationController {
            popover.sourceView = tableView
            popover.sourceRect = tableView.rectForRow(at: indexPath)
        }
        present(alert, animated: true)
    }

    private func wake(_ computer: SavedComputer) {
        link.askForLocalNetwork()
        let sent = link.wake(computer)
        guard sent > 0 else {
            show(ComputerError.notConnected)
            return
        }
        let alert = UIAlertController(
            title: String(localized: "Wake the Computer"),
            message: String(localized: "Wake signal sent. If the screen stays dark, allow the computer to wake over Wi-Fi in its BIOS."),
            preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "Done"), style: .default))
        present(alert, animated: true)
    }

    private func keepAwake(_ on: Bool, computer: SavedComputer) {
        Task { @MainActor in
            do {
                try await link.setKeepAwake(on)
                let alert = UIAlertController(
                    title: on ? String(localized: "Keep the Computer Awake") : String(localized: "Stop Keeping Awake"),
                    message: on
                        ? String(localized: "Keeping the computer awake.")
                        : String(localized: "Computer is awake again."),
                    preferredStyle: .alert,
                )
                alert.addAction(UIAlertAction(title: String(localized: "Done"), style: .default))
                present(alert, animated: true)
            } catch {
                show(error)
            }
        }
    }

    override func tableView(
        _: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath,
    ) -> UISwipeActionsConfiguration? {
        guard case let .computer(computer) = rows(in: section(at: indexPath.section))[indexPath.row] else { return nil }
        let forget = UIContextualAction(style: .destructive, title: String(localized: "Forget This Computer")) { [weak self] _, _, done in
            self?.link.forget(computer)
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [forget])
    }

    private func askForCode(for found: ComputerDiscovery.Found) {
        let alert = UIAlertController(
            title: String(localized: "Pairing Code"),
            message: String(localized: "Enter the 6-digit code shown in the window on your computer."),
            preferredStyle: .alert,
        )
        alert.addTextField { field in
            field.keyboardType = .numberPad
            field.placeholder = "000000"
            field.accessibilityLabel = String(localized: "Pairing Code")
        }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: String(localized: "Pair"), style: .default) { [weak self, weak alert] _ in
            let code = alert?.textFields?.first?.text ?? ""
            guard let self, !code.isEmpty else { return }
            Task { @MainActor in
                do {
                    try await self.link.pair(code: code, with: found)
                    self.reload()
                    if case .connected(_) = self.link.state {
                        self.navigationController?.pushViewController(
                            ComputerWorkController(name: found.name),
                            animated: true,
                        )
                    }
                } catch {
                    self.show(error)
                }
            }
        })
        present(alert, animated: true)
    }

    private func show(_ error: Error) {
        let alert = UIAlertController(
            title: String(localized: "Error"),
            message: error.localizedDescription,
            preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "Done"), style: .default))
        present(alert, animated: true)
    }
}
