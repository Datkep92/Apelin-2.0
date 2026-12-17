import UIKit

/// Giao việc cho trợ lý trên máy tính (opencode) rồi xem câu trả lời ngay trong
/// app. Việc chạy nền trên máy tính nên mất kết nối giữa chừng không mất việc:
/// mở lại trang là đọc tiếp phần đã ghi.
///
/// FORK-PERSONALISATION: opencode page in the app (owner, 2026-12-17)
final class ComputerAgentController: UIViewController, UITextFieldDelegate {
    private let link = ComputerLink.shared
    private let output = UITextView()
    private let field = UITextField()
    private let runButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var running = false
    private var poller: Task<Void, Never>?
    private var shown = 0

    private var computer: SavedComputer? { link.saved.first }

    /// Model dùng khi giao việc. Đổi được, nhớ giữa các lần mở.
    private var model: String {
        get {
            let saved = UserDefaults.standard.string(forKey: "computerAgent.model") ?? ""
            return saved.isEmpty ? "opencode/hy4-flash-free" : saved
        }
        set { UserDefaults.standard.set(newValue, forKey: "computerAgent.model") }
    }

    /// Thư mục máy tính làm việc trong. Trống là thư mục người dùng.
    private var folder: String {
        get { UserDefaults.standard.string(forKey: "computerAgent.folder") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "computerAgent.folder") }
    }

    init() {
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init()")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Computer Agent")
        navigationItem.backButtonDisplayMode = .minimal
        view.backgroundColor = .systemBackground

        output.isEditable = false
        output.font = .preferredFont(forTextStyle: .body)
        output.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        output.alwaysBounceVertical = true
        output.accessibilityLabel = String(localized: "Reply")

        field.borderStyle = .roundedRect
        field.placeholder = String(localized: "What should the computer do?")
        field.returnKeyType = .send
        field.delegate = self
        field.accessibilityLabel = String(localized: "What should the computer do?")

        runButton.setTitle(String(localized: "Send"), for: .normal)
        runButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        runButton.accessibilityLabel = String(localized: "Send")
        runButton.addTarget(self, action: #selector(send), for: .touchUpInside)

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis.circle"),
            menu: UIMenu(children: [
                UIAction(title: String(localized: "Change Model"), image: UIImage(systemName: "cpu")) { [weak self] _ in
                    self?.askModel()
                },
                UIAction(title: String(localized: "Change Folder"), image: UIImage(systemName: "folder")) { [weak self] _ in
                    self?.askFolder()
                },
                UIAction(title: String(localized: "Clear"), image: UIImage(systemName: "trash")) { [weak self] _ in
                    self?.clear()
                },
            ]),
        )
        navigationItem.rightBarButtonItem?.accessibilityLabel = String(localized: "Actions")

        let bar = UIStackView(arrangedSubviews: [field, spinner, runButton])
        bar.axis = .horizontal
        bar.spacing = 8
        bar.translatesAutoresizingMaskIntoConstraints = false
        output.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(output)
        view.addSubview(bar)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            output.topAnchor.constraint(equalTo: guide.topAnchor),
            output.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            output.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            output.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -8),
            bar.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 12),
            bar.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -12),
            bar.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -8),
            runButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 56),
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        link.reconnect()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        poller?.cancel()
        poller = nil
    }

    func textFieldShouldReturn(_: UITextField) -> Bool {
        send()
        return true
    }

    // MARK: - Giao việc

    @objc private func send() {
        guard !running else { return }
        let task = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.isEmpty else { return }
        guard computer != nil else {
            note(String(localized: "Pair a computer first, in Settings ▸ Computers."))
            return
        }
        field.text = ""
        note("\n" + String(localized: "You") + ": " + task + "\n\n")
        running = true
        spinner.startAnimating()
        shown = 0

        Task { @MainActor in
            do {
                try await prepare(task)
                try await launch()
                note(String(localized: "Working…") + "\n")
                startPolling()
            } catch {
                note("\n" + error.readableMessage + "\n")
                finish()
            }
        }
    }

    /// Gửi ba tệp máy tính cần: việc, thư mục, model — cùng ba script chạy nền.
    private func prepare(_ task: String) async throws {
        try await put(Self.runner, to: "run.ps1")
        try await put(Self.launcher, to: "launch.ps1")
        try await put(Self.status, to: "status.ps1")
        try await put(task, to: "task.txt")
        try await put(model, to: "model.txt")
        try await put(folder, to: "dir.txt")
    }

    private func put(_ text: String, to name: String) async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = try await link.upload(url, to: "oc/" + name)
    }

    private func launch() async throws {
        var text = ""
        _ = try await link.run(Self.launchCommand) { out in text += out }
        guard text.contains("pid=") else {
            throw ComputerError.refused(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    // MARK: - Đọc kết quả

    private func startPolling() {
        poller?.cancel()
        poller = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if Task.isCancelled { return }
                guard let answer = await self.status() else { continue }
                if answer.text.count > self.shown {
                    let start = answer.text.index(answer.text.startIndex, offsetBy: self.shown)
                    self.note(String(answer.text[start...]))
                    self.shown = answer.text.count
                }
                if !answer.done.isEmpty {
                    self.note("\n" + String(localized: "Done") + " (" + answer.done + ")\n")
                    self.finish()
                    return
                }
            }
        }
    }

    private func status() async -> (done: String, text: String)? {
        var text = ""
        do {
            _ = try await link.run(Self.statusCommand) { out in text += out }
        } catch {
            return nil
        }
        // Trả lời là `done|số byte|nội dung base64`, mỗi phần một dòng.
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let index = lines.firstIndex(where: { $0.contains("|") }) else { return nil }
        let parts = lines[index].split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3 else { return nil }
        let body = lines[(index + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let data = Data(base64Encoded: body) ?? Data()
        return (parts[0].trimmingCharacters(in: .whitespaces), String(decoding: data, as: UTF8.self))
    }

    private func finish() {
        running = false
        spinner.stopAnimating()
        poller?.cancel()
        poller = nil
    }

    // MARK: - Đổi model và thư mục

    private func askModel() {
        ask(
            title: String(localized: "Change Model"),
            message: String(localized: "The model the computer uses, as provider/model."),
            current: model,
            placeholder: "opencode/hy4-flash-free",
        ) { [weak self] value in
            self?.model = value
            self?.note("\n" + String(localized: "Model") + ": " + value + "\n")
        }
    }

    private func askFolder() {
        ask(
            title: String(localized: "Change Folder"),
            message: String(localized: "The folder on the computer the work happens in. Leave it empty for your own folder."),
            current: folder,
            placeholder: "C:\\Users\\you\\Documents\\project",
        ) { [weak self] value in
            self?.folder = value
            self?.note("\n" + String(localized: "Folder") + ": " + (value.isEmpty ? String(localized: "Your folder") : value) + "\n")
        }
    }

    private func ask(
        title: String,
        message: String,
        current: String,
        placeholder: String,
        then save: @escaping (String) -> Void,
    ) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addTextField { textField in
            textField.text = current
            textField.placeholder = placeholder
            textField.autocorrectionType = .no
            textField.autocapitalizationType = .none
            textField.accessibilityLabel = title
        }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: String(localized: "Save"), style: .default) { [weak alert] _ in
            save((alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        })
        present(alert, animated: true)
    }

    private func clear() {
        output.text = ""
        shown = 0
    }

    private func note(_ text: String) {
        output.text += text
        let end = output.text.count
        output.scrollRangeToVisible(NSRange(location: end, length: 0))
    }

    // MARK: - Script chạy trên máy tính

    private static let folder = "%USERPROFILE%\\Documents\\Apelin\\oc"

    private static let launchCommand =
        #"powershell -NoProfile -ExecutionPolicy Bypass -File "%USERPROFILE%\Documents\Apelin\oc\launch.ps1""#

    private static let statusCommand =
        #"powershell -NoProfile -ExecutionPolicy Bypass -File "%USERPROFILE%\Documents\Apelin\oc\status.ps1""#

    /// Đọc việc, thư mục và model từ ba tệp, chạy opencode, ghi chữ ra log.txt và
    /// mã thoát ra done.txt. Xuống dòng trong việc đổi thành khoảng trắng vì việc
    /// là một tham số dòng lệnh.
    private static let runner = #"""
    $b = Join-Path $env:USERPROFILE 'Documents\Apelin\oc'
    New-Item -ItemType Directory -Force -Path $b | Out-Null
    $log = Join-Path $b 'log.txt'
    $err = Join-Path $b 'err.txt'
    $done = Join-Path $b 'done.txt'
    Remove-Item $log, $err, $done -ErrorAction SilentlyContinue

    function Read-Or($name, $fallback) {
        $p = Join-Path $b $name
        if (Test-Path $p) {
            $v = Get-Content -LiteralPath $p -Raw -Encoding UTF8
            if ($null -ne $v -and $v.Trim().Length -gt 0) { return $v.Trim() }
        }
        return $fallback
    }

    $task = Read-Or 'task.txt' ''
    if ($task.Length -eq 0) {
        Set-Content -LiteralPath $done -Value 'thieu-viec' -Encoding ascii
        return
    }
    $task = ($task -replace "`r?`n", ' ').Trim()
    $dir = Read-Or 'dir.txt' $env:USERPROFILE
    $model = Read-Or 'model.txt' 'opencode/hy4-flash-free'
    $exe = Join-Path $env:USERPROFILE 'AppData\Roaming\npm\opencode.cmd'

    $p = Start-Process -FilePath $exe `
        -ArgumentList @('run', '--model', $model, '--dir', $dir, $task) `
        -RedirectStandardOutput $log -RedirectStandardError $err `
        -WindowStyle Hidden -PassThru
    $p.WaitForExit()
    Set-Content -LiteralPath $done -Value ([string]$p.ExitCode) -Encoding ascii
    """#

    /// Khởi động runner ở nền bằng WMI, để nó không chết theo kết nối.
    private static let launcher = #"""
    $s = Join-Path $env:USERPROFILE 'Documents\Apelin\oc\run.ps1'
    $line = 'powershell -NoProfile -ExecutionPolicy Bypass -File "' + $s + '"'
    $r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $line }
    Write-Output ('pid=' + $r.ProcessId)
    """#

    /// Trả lời một dòng `done|bytes|base64 của log`, để app đọc được tiếng Việt
    /// mà không phụ thuộc bảng mã của cửa sổ lệnh.
    private static let status = #"""
    $b = Join-Path $env:USERPROFILE 'Documents\Apelin\oc'
    $log = Join-Path $b 'log.txt'
    $done = Join-Path $b 'done.txt'
    $bytes = 0
    if (Test-Path $log) { $bytes = (Get-Item $log).Length }
    $flag = ''
    if (Test-Path $done) { $flag = (Get-Content -LiteralPath $done -Raw).Trim() }
    $b64 = ''
    if ($bytes -gt 0) { $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($log)) }
    Write-Output ($flag + '|' + $bytes + '|')
    if ($b64.Length -gt 0) { Write-Output $b64 }
    """#
}
