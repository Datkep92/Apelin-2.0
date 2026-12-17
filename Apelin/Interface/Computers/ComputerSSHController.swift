import UIKit

/// Cấu hình SSH trên máy tính đã ghép đôi, ngay trong app: xem máy chủ SSH đã
/// chạy chưa, cài và bật nó, xem địa chỉ để nối, chép sẵn câu lệnh `ssh`, và
/// thêm khoá công khai để đăng nhập không cần mật khẩu.
///
/// FORK-PERSONALISATION: SSH setup from the app (owner, 2026-12-17)
/// FORK-PERSONALISATION: adding a key appends it, keeping the keys already there
final class ComputerSSHController: TableController {
    private enum Section: Int, CaseIterable {
        case state
        case connect
        case login
    }

    private enum Row {
        case status
        case install
        case account
        case command
        case addKey
    }

    private let link = ComputerLink.shared
    /// Trạng thái dịch vụ đọc được từ máy tính: `nil` là chưa hỏi xong.
    private var service: String?
    private var account: String?
    private var busy = false

    private var computer: SavedComputer? { link.saved.first }

    init() {
        super.init(style: .insetGrouped)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "SSH Access")
        navigationItem.backButtonDisplayMode = .minimal
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "arrow.clockwise"),
            style: .plain,
            target: self,
            action: #selector(refresh),
        )
        navigationItem.rightBarButtonItem?.accessibilityLabel = String(localized: "Refresh Status")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
    }

    // MARK: - Đọc trạng thái

    @objc private func refresh() {
        guard !busy, computer != nil else { return }
        service = nil
        tableView.reloadData()
        Task { @MainActor in
            let status = await run("powershell -NoProfile -Command \"$s=Get-Service sshd -ErrorAction SilentlyContinue; if ($s) { $s.Status.ToString() + ' / ' + $s.StartType.ToString() } else { 'missing' }\"")
            service = status.trimmingCharacters(in: .whitespacesAndNewlines)
            let who = await run("powershell -NoProfile -Command \"whoami\"")
            account = who.trimmingCharacters(in: .whitespacesAndNewlines)
            tableView.reloadData()
        }
    }

    /// Chạy một lệnh trên máy tính, gom hết phần in ra. Không ném lỗi: trang chỉ
    /// hiện trạng thái, lỗi thành chữ trong ô trạng thái.
    private func run(_ command: String) async -> String {
        var text = ""
        do {
            _ = try await link.run(command) { out in text += out }
        } catch {
            return text + error.readableMessage
        }
        return text
    }

    // MARK: - Bảng

    private func rows(in section: Section) -> [Row] {
        switch section {
        case .state: return [.status, .install]
        case .connect: return [.account, .command]
        case .login: return [.addKey]
        }
    }

    override func numberOfSections(in _: UITableView) -> Int {
        Section.allCases.filter { !rows(in: $0).isEmpty }.count
    }

    private func section(at index: Int) -> Section {
        Section.allCases.filter { !rows(in: $0).isEmpty }[index]
    }

    override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows(in: self.section(at: section)).count
    }

    override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch self.section(at: section) {
        case .state: return nil
        case .connect: return String(localized: "How to Connect")
        case .login: return String(localized: "Sign In Without a Password")
        }
    }

    override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
        switch self.section(at: section) {
        case .state:
            return String(localized: "The computer keeps the SSH server on port 22. It can be reached over Tailscale from anywhere, or over Wi-Fi at home.")
        case .connect:
            return String(localized: "Tap an address to copy it. The computer's own account and password are used.")
        case .login:
            return String(localized: "Paste a public key (the text of a .pub file) and it is added to the administrators' keys on the computer.")
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = rows(in: section(at: indexPath.section))[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "ssh")
            ?? UITableViewCell(style: .value1, reuseIdentifier: "ssh")
        var content = UIListContentConfiguration.valueCell()
        var accessory = UITableViewCell.AccessoryType.none
        var selectable = false
        switch row {
        case .status:
            content.text = String(localized: "SSH Server")
            switch service {
            case nil:
                content.secondaryText = String(localized: "Checking…")
            case "missing"?:
                content.secondaryText = String(localized: "Not installed")
            case let value?:
                content.secondaryText = value
            }
        case .install:
            content.text = String(localized: "Install and Start SSH Server")
            content.secondaryText = busy ? String(localized: "Working…") : nil
            selectable = !busy
        case .account:
            content.text = String(localized: "Account")
            content.secondaryText = account ?? String(localized: "Checking…")
        case .command:
            content.text = String(localized: "SSH Command")
            content.secondaryText = sshCommand
            accessory = .disclosureIndicator
            selectable = true
        case .addKey:
            content.text = String(localized: "Add a Public Key")
            accessory = .disclosureIndicator
            selectable = true
        }
        cell.contentConfiguration = content
        cell.accessoryType = accessory
        cell.selectionStyle = selectable ? .default : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch rows(in: section(at: indexPath.section))[indexPath.row] {
        case .install: install()
        case .command: copy(sshCommand)
        case .account: if let account { copy(account) }
        case .addKey: askForKey()
        case .status: break
        }
    }

    // MARK: - Địa chỉ và câu lệnh

    private var host: String {
        computer.flatMap { link.address(of: $0) } ?? ""
    }

    private var user: String {
        // `whoami` trên Windows trả `may\tai-khoan`; SSH nhận tên tài khoản.
        let name = (account ?? "").split(separator: "\\").last.map(String.init) ?? ""
        return name.isEmpty ? "" : name
    }

    private var sshCommand: String {
        guard !host.isEmpty else { return "" }
        return user.isEmpty ? "ssh \(host)" : "ssh \(user)@\(host)"
    }

    private func copy(_ text: String) {
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        let alert = UIAlertController(
            title: String(localized: "Copied"),
            message: text,
            preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "Done"), style: .default))
        present(alert, animated: true)
    }

    // MARK: - Việc

    private func install() {
        busy = true
        tableView.reloadData()
        let command = """
        powershell -NoProfile -Command "Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0 | Out-Null; Set-Service sshd -StartupType Automatic; Start-Service sshd; New-NetFirewallRule -Name OpenSSH-Server-In-TCP -DisplayName 'OpenSSH Server (sshd)' -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 -ErrorAction SilentlyContinue"
        """
        Task { @MainActor in
            // Cài máy chủ SSH là việc dài (Windows mất vài phút tới vài chục
            // phút), nên chạy như việc nền để app không cắt ngang.
            var text = ""
            do {
                _ = try await link.runLongJob(command) { out in text += out }
            } catch {
                text += error.readableMessage
            }
            busy = false
            refresh()
            let alert = UIAlertController(
                title: String(localized: "SSH Server"),
                message: text.isEmpty
                    ? String(localized: "The request was sent to the computer.")
                    : text,
                preferredStyle: .alert,
            )
            alert.addAction(UIAlertAction(title: String(localized: "Done"), style: .default))
            present(alert, animated: true)
        }
    }

    private func askForKey() {
        let alert = UIAlertController(
            title: String(localized: "Add a Public Key"),
            message: String(localized: "Paste the text of a public key, starting with ssh-rsa, ssh-ed25519 or ecdsa-sha2-."),
            preferredStyle: .alert,
        )
        alert.addTextField { field in
            field.placeholder = "ssh-ed25519 AAAA…"
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
            field.accessibilityLabel = String(localized: "Public Key")
        }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: String(localized: "Add"), style: .default) { [weak self, weak alert] _ in
            let key = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard let self, !key.isEmpty else { return }
            self.addKey(key)
        })
        present(alert, animated: true)
    }

    private func addKey(_ key: String) {
        busy = true
        tableView.reloadData()
        let folder = FileManager.default.temporaryDirectory
        let file = folder.appendingPathComponent("apelin-ssh.pub")
        let script = folder.appendingPathComponent("apelin-ssh-add-key.ps1")
        Task { @MainActor in
            var problem: String?
            do {
                try key.write(to: file, atomically: true, encoding: .utf8)
                try Self.addKeyScript.write(to: script, atomically: true, encoding: .utf8)
                _ = try await link.upload(file, to: "ssh-key.pub")
                _ = try await link.upload(script, to: "ssh-add-key.ps1")
                var text = ""
                let code = try await link.run(Self.addKeyCommand) { out in text += out }
                if code != 0 { problem = text.trimmingCharacters(in: .whitespacesAndNewlines) }
            } catch {
                problem = error.readableMessage
            }
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: script)
            busy = false
            tableView.reloadData()
            let alert = UIAlertController(
                title: String(localized: "Add a Public Key"),
                message: problem ?? String(localized: "The key was added and the SSH server restarted."),
                preferredStyle: .alert,
            )
            alert.addAction(UIAlertAction(title: String(localized: "Done"), style: .default))
            present(alert, animated: true)
        }
    }

    // MARK: - Script chạy trên máy tính

    private static let addKeyCommand =
        #"powershell -NoProfile -ExecutionPolicy Bypass -File "%USERPROFILE%\Documents\Apelin\ssh-add-key.ps1""#

    /// Thêm khoá vào cuối tệp khoá của nhóm quản trị. Không ghi đè: mỗi dòng là
    /// một thiết bị đang đăng nhập được. Khoá đã có thì không thêm lần nữa.
    private static let addKeyScript = #"""
    $ErrorActionPreference = 'Stop'
    $source = Join-Path $env:USERPROFILE 'Documents\Apelin\ssh-key.pub'
    $target = Join-Path $env:ProgramData 'ssh\administrators_authorized_keys'
    try {
        $key = [IO.File]::ReadAllText($source).Trim()
        if ($key -match '[\r\n]' -or $key -notmatch '^(ssh-rsa|ssh-ed25519|ecdsa-sha2-\S+)\s+\S+') {
            throw 'Not a public key.'
        }
        $old = ''
        if (Test-Path -LiteralPath $target) { $old = [IO.File]::ReadAllText($target) }
        $body = ($key -split '\s+')[1]
        $known = @($old -split "`n" | ForEach-Object { ($_.Trim() -split '\s+')[1] })
        if ($known -cnotcontains $body) {
            $gap = ''
            if ($old.Length -gt 0 -and -not $old.EndsWith("`n")) { $gap = "`r`n" }
            [IO.File]::AppendAllText($target, $gap + $key + "`r`n")
        }
        icacls $target /inheritance:r /grant '*S-1-5-32-544:F' /grant '*S-1-5-18:F' | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'Could not set the permissions of the key file.' }
        Restart-Service sshd
    } catch {
        Write-Output $_.Exception.Message
        exit 1
    } finally {
        Remove-Item -LiteralPath $source -Force -ErrorAction SilentlyContinue
    }
    """#
}
