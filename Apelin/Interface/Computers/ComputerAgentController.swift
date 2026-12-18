import UIKit

/// Giao việc cho các CLI AI trên máy tính đã ghép đôi: chọn CLI, model, quyền,
/// thư mục; nói tiếp một phiên cũ, đổi model giữa chừng. Phiên nằm trên máy
/// tính và việc chạy nền ở đó, nên đóng trang hay mất kết nối không mất gì.
///
/// FORK-PERSONALISATION: every computer CLI from the phone (owner, 2026-12-18)
final class ComputerAgentController: UIViewController, UITextFieldDelegate {
    private let link = ComputerLink.shared
    private let output = UITextView()
    private let field = UITextField()
    private let sendButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let cliButton = UIButton(type: .system)
    private let modelButton = UIButton(type: .system)
    private let accessButton = UIButton(type: .system)
    private let changesButton = UIButton(type: .system)
    private let applyButton = UIButton(type: .system)

    private var tools: [ComputerCli.Tool] = []
    private var turns: [ComputerCli.Turn] = []
    private var poller: Task<Void, Never>?
    private var sending = false
    /// What went wrong last, shown under the conversation until the next send.
    private var problem = ""

    // MARK: - Lựa chọn, nhớ giữa các lần mở

    private let defaults = UserDefaults.standard

    private var session: String? {
        get { defaults.string(forKey: "computerAgent.session") }
        set { defaults.set(newValue, forKey: "computerAgent.session") }
    }

    private var cli: String {
        get { defaults.string(forKey: "computerAgent.cli") ?? "opencode" }
        set { defaults.set(newValue, forKey: "computerAgent.cli") }
    }

    /// Mỗi CLI nhớ model riêng. Trống là để CLI tự chọn.
    private var model: String {
        get { defaults.string(forKey: "computerAgent.model." + cli) ?? "" }
        set { defaults.set(newValue, forKey: "computerAgent.model." + cli) }
    }

    /// Model đang chọn có tính tiền không — Sếp đã đồng ý lúc chọn nó.
    private var modelIsPaid: Bool {
        get { defaults.bool(forKey: "computerAgent.paid." + cli) }
        set { defaults.set(newValue, forKey: "computerAgent.paid." + cli) }
    }

    private var writes: Bool {
        get { defaults.bool(forKey: "computerAgent.writes") }
        set { defaults.set(newValue, forKey: "computerAgent.writes") }
    }

    private var folder: String {
        get { defaults.string(forKey: "computerAgent.folder") ?? "" }
        set { defaults.set(newValue, forKey: "computerAgent.folder") }
    }

    /// The project of this phone the work is on, or nil for a computer folder.
    private var phoneProject: String? {
        get { defaults.string(forKey: "computerAgent.phoneProject") }
        set { defaults.set(newValue, forKey: "computerAgent.phoneProject") }
    }

    private var place: String {
        if let phoneProject { return String(localized: "Phone project") + ": " + phoneProject }
        return String(localized: "Folder") + ": " + (folder.isEmpty ? String(localized: "Your folder") : folder)
    }

    private var working: Bool { turns.last?.isActive == true }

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
        buildBar()
        buildLayout()
        render()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        link.reconnect()
        refresh()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        poller?.cancel()
        poller = nil
    }

    private func buildBar() {
        let new = UIBarButtonItem(
            image: UIImage(systemName: "square.and.pencil"),
            style: .plain,
            target: self,
            action: #selector(startNew),
        )
        new.accessibilityLabel = String(localized: "New Conversation")
        let history = UIBarButtonItem(
            image: UIImage(systemName: "clock.arrow.circlepath"),
            style: .plain,
            target: self,
            action: #selector(showSessions),
        )
        history.accessibilityLabel = String(localized: "Conversations")
        // Built when opened, so a project made meanwhile is listed.
        let places = UIDeferredMenuElement.uncached { [weak self] done in
            done(self?.placeActions() ?? [])
        }
        let folderItem = UIBarButtonItem(image: UIImage(systemName: "folder"), menu: UIMenu(children: [places]))
        folderItem.accessibilityLabel = String(localized: "Change Folder")
        navigationItem.rightBarButtonItems = [new, history, folderItem]
    }

    private func buildLayout() {
        output.isEditable = false
        output.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        output.alwaysBounceVertical = true
        output.accessibilityLabel = String(localized: "Reply")

        field.borderStyle = .roundedRect
        field.placeholder = String(localized: "What should the computer do?")
        field.returnKeyType = .send
        field.delegate = self
        field.accessibilityLabel = String(localized: "What should the computer do?")

        sendButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        sendButton.addTarget(self, action: #selector(sendOrStop), for: .touchUpInside)
        sendButton.setContentHuggingPriority(.required, for: .horizontal)

        for button in [cliButton, modelButton, accessButton] {
            button.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
            button.titleLabel?.lineBreakMode = .byTruncatingMiddle
        }
        cliButton.showsMenuAsPrimaryAction = true
        accessButton.showsMenuAsPrimaryAction = true
        modelButton.addTarget(self, action: #selector(showModels), for: .touchUpInside)
        cliButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        accessButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        changesButton.setTitle(String(localized: "View Changes"), for: .normal)
        changesButton.addTarget(self, action: #selector(showChanges), for: .touchUpInside)
        applyButton.setTitle(String(localized: "Apply to Project"), for: .normal)
        applyButton.addTarget(self, action: #selector(confirmApply), for: .touchUpInside)

        let changes = UIStackView(arrangedSubviews: [changesButton, applyButton])
        changes.distribution = .fillEqually
        let choices = UIStackView(arrangedSubviews: [cliButton, modelButton, accessButton])
        choices.spacing = 12
        let entry = UIStackView(arrangedSubviews: [field, spinner, sendButton])
        entry.spacing = 8
        let bottom = UIStackView(arrangedSubviews: [changes, choices, entry])
        bottom.axis = .vertical
        bottom.spacing = 8

        bottom.translatesAutoresizingMaskIntoConstraints = false
        output.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(output)
        view.addSubview(bottom)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            output.topAnchor.constraint(equalTo: guide.topAnchor),
            output.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            output.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            output.bottomAnchor.constraint(equalTo: bottom.topAnchor, constant: -8),
            bottom.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 12),
            bottom.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -12),
            bottom.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -8),
        ])
    }

    // MARK: - Hiện phiên

    private func render() {
        let body = UIFont.preferredFont(forTextStyle: .body)
        let small = UIFont.preferredFont(forTextStyle: .footnote)
        let bold = UIFont.preferredFont(forTextStyle: .headline)
        let text = NSMutableAttributedString()
        func add(_ string: String, _ font: UIFont, _ color: UIColor = .label) {
            text.append(NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color]))
        }
        if turns.isEmpty {
            add(String(localized: "Choose a CLI and a model, then say what the computer should do."), body, .secondaryLabel)
            add("\n\n" + place, small, .secondaryLabel)
        }
        for turn in turns {
            add(turn.task + "\n", bold)
            add([turn.cli, turn.model].filter { !$0.isEmpty }.joined(separator: " · ") + "\n", small, .secondaryLabel)
            if !turn.note.isEmpty { add(turn.note + "\n", small, .systemOrange) }
            if turn.isActive {
                add(String(localized: "Working…") + " " + turn.activity + "\n", body, .secondaryLabel)
            }
            if !turn.answer.isEmpty { add(turn.answer + "\n", body) }
            if !turn.error.isEmpty { add(turn.error + "\n", body, .systemRed) }
            if turn.state == "stopped" { add(String(localized: "Stopped") + "\n", small, .secondaryLabel) }
            add("\n", body)
        }
        if !problem.isEmpty { add("\n" + problem, body, .systemRed) }

        if output.attributedText.string != text.string {
            output.attributedText = text
            output.scrollRangeToVisible(NSRange(location: text.length, length: 0))
        }
        updateControls()
    }

    private func updateControls() {
        cliButton.setTitle(cli, for: .normal)
        cliButton.accessibilityLabel = "CLI"
        cliButton.accessibilityValue = cli
        cliButton.menu = UIMenu(children: tools.filter(\.usable).map { tool in
            UIAction(
                title: tool.name,
                subtitle: tool.paid ? String(localized: "Paid") : String(localized: "Free"),
                state: tool.name == cli ? .on : .off,
            ) { [weak self] _ in self?.choose(cli: tool.name) }
        })

        let modelName = model.isEmpty ? String(localized: "Automatic") : (model.split(separator: "/").last.map(String.init) ?? model)
        modelButton.setTitle(modelName, for: .normal)
        modelButton.accessibilityLabel = String(localized: "Model")
        modelButton.accessibilityValue = modelName
        modelButton.isEnabled = tools.contains { $0.name == cli }

        let access = writes ? String(localized: "Can Edit") : String(localized: "Read Only")
        accessButton.setTitle(access, for: .normal)
        accessButton.accessibilityLabel = access
        accessButton.menu = UIMenu(children: [false, true].map { value in
            UIAction(
                title: value ? String(localized: "Can Edit") : String(localized: "Read Only"),
                state: value == writes ? .on : .off,
            ) { [weak self] _ in self?.choose(writes: value) }
        })

        let last = turns.last
        let hasChanges = last?.changes == true && last?.isActive == false
        changesButton.superview?.isHidden = !hasChanges
        applyButton.isEnabled = last?.state == "done"
        applyButton.setTitle(
            last.flatMap { ComputerPhoneProject.matching($0.dir) } == nil
                ? String(localized: "Apply to Project")
                : String(localized: "Apply to Phone"),
            for: .normal,
        )

        let title = working ? String(localized: "Stop") : String(localized: "Send")
        sendButton.setTitle(title, for: .normal)
        sendButton.accessibilityLabel = title
        sendButton.isEnabled = !sending
        if sending || working { spinner.startAnimating() } else { spinner.stopAnimating() }
    }

    // MARK: - Đọc từ máy tính

    /// Reads the CLIs once and the conversation until its last turn is over.
    private func refresh() {
        poller?.cancel()
        guard !link.saved.isEmpty else {
            problem = String(localized: "Pair a computer first, in Settings ▸ Computers.")
            render()
            return
        }
        poller = Task { @MainActor [weak self] in
            // Empty asks for the conversation as it is now.
            var stamp = ""
            while !Task.isCancelled {
                guard let self else { return }
                var again = false
                do {
                    if tools.isEmpty { tools = try await ComputerCli.tools() }
                    if let session {
                        let read = try await ComputerCli.follow(session, stamp: stamp)
                        guard !Task.isCancelled, self.session == session else { return }
                        turns = read.turns
                        stamp = read.stamp
                    }
                    problem = ""
                    again = working
                } catch {
                    guard !Task.isCancelled else { return }
                    // The link may still be coming up, or have dropped mid-job.
                    problem = error.readableMessage
                    link.reconnect()
                    again = true
                }
                render()
                if !again { return }
                // The computer itself waits for news; only a failure waits here.
                if !problem.isEmpty { try? await Task.sleep(nanoseconds: 3_000_000_000) }
            }
        }
    }

    // MARK: - Gửi và dừng

    func textFieldShouldReturn(_: UITextField) -> Bool {
        if !working { send() }
        return true
    }

    @objc private func sendOrStop() {
        if working { stopJob() } else { send() }
    }

    private func send() {
        let task = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sending, !task.isEmpty else { return }
        sending = true
        problem = ""
        poller?.cancel()
        render()
        let request = ComputerCli.Request(
            session: session,
            cli: cli,
            model: model,
            writes: writes,
            folder: folder,
            allowsPaid: modelIsPaid || tools.first { $0.name == cli }?.paid == true,
            task: task,
        )
        let project = phoneProject.map(ComputerPhoneProject.init(name:))
        Task { @MainActor in
            do {
                var stale = false
                var outgoing = request
                if let project {
                    let mirror = try await ComputerCli.mirror(project, session: request.session)
                    outgoing.folder = mirror.dir
                    stale = !mirror.synced
                    outgoing.refreshed = request.session != nil && mirror.changed
                }
                let sent = try await ComputerCli.send(outgoing)
                field.text = ""
                session = sent.thread
                sending = false
                if stale {
                    presentNotice(
                        title: "Phone project",
                        message: "The computer still holds changes you have not applied, so its copy was not updated from this phone.",
                    )
                }
                refresh()
            } catch {
                sending = false
                problem = error.readableMessage
                render()
            }
        }
    }

    private func stopJob() {
        guard let job = turns.last?.id else { return }
        Task { @MainActor in
            do { try await ComputerCli.stop(job) }
            catch { problem = error.readableMessage }
            refresh()
        }
    }

    // MARK: - Lựa chọn

    private func placeActions() -> [UIMenuElement] {
        let projects = ComputerPhoneProject.all().map { project in
            UIAction(title: project.name, state: project.name == phoneProject ? .on : .off) { [weak self] _ in
                self?.choose(project: project.name)
            }
        }
        return [
            UIMenu(title: String(localized: "Phone Projects"), options: .displayInline, children: projects),
            UIAction(title: String(localized: "Folder on the Computer…"), image: UIImage(systemName: "desktopcomputer")) { [weak self] _ in
                self?.askFolder()
            },
        ]
    }

    private func choose(project: String) {
        guard project != phoneProject else { return }
        leaveSession()
        phoneProject = project
        folder = ""
        // Working on the phone's project means changing it, on a copy first.
        writes = true
        render()
    }

    /// A conversation belongs to the CLI, access and folder it started with;
    /// only the model may change inside it.
    private func leaveSession() {
        guard session != nil else { return }
        poller?.cancel()
        session = nil
        turns = []
    }

    private func choose(cli name: String) {
        guard name != cli else { return }
        leaveSession()
        cli = name
        // A paid CLI's own default spends the account too: say so before anything is sent.
        if tools.first(where: { $0.name == name })?.paid == true {
            presentNotice(
                title: "Paid CLI",
                message: "Work sent with it is billed to the account signed in on the computer.",
            )
        }
        render()
    }

    private func choose(writes value: Bool) {
        guard value != writes else { return }
        leaveSession()
        writes = value
        render()
    }

    @objc private func showModels() {
        guard let tool = tools.first(where: { $0.name == cli }) else { return }
        navigationController?.pushViewController(
            ComputerModelsController(tool: tool, current: model) { [weak self] picked, paid in
                guard let self else { return }
                model = picked
                modelIsPaid = paid
                render()
            },
            animated: true,
        )
    }

    @objc private func showSessions() {
        navigationController?.pushViewController(
            ComputerSessionsController(
                current: session,
                pick: { [weak self] picked in self?.open(picked) },
                forgot: { [weak self] id in
                    if self?.session == id { self?.startNew() }
                },
            ),
            animated: true,
        )
    }

    private func open(_ picked: ComputerCli.Session) {
        poller?.cancel()
        session = picked.id
        turns = []
        cli = picked.cli
        writes = picked.mode == "write"
        phoneProject = ComputerPhoneProject.matching(picked.dir)?.name
        folder = phoneProject == nil ? picked.dir : ""
        model = picked.model
        // What it ran on last was already agreed to when it was sent.
        modelIsPaid = picked.paid
        render()
        refresh()
    }

    @objc private func startNew() {
        leaveSession()
        problem = ""
        render()
    }

    private func askFolder() {
        presentTextInput(
            title: "Change Folder",
            message: "The folder on the computer the work happens in. Leave it empty for your own folder.",
            placeholder: "C:\\Users\\you\\Documents\\project",
            doneTitle: "Save",
        ) { [weak self] value in
            guard let self else { return }
            leaveSession()
            phoneProject = nil
            folder = value.trimmingCharacters(in: .whitespacesAndNewlines)
            render()
        }
    }

    // MARK: - Bản sửa

    @objc private func showChanges() {
        guard let job = turns.last?.id else { return }
        Task { @MainActor in
            do {
                let text = try await ComputerCli.difference(of: job)
                navigationController?.pushViewController(ComputerDiffController(text: text), animated: true)
            } catch {
                presentNotice(title: "View Changes", message: error.readableMessage)
            }
        }
    }

    @objc private func confirmApply() {
        guard let turn = turns.last else { return }
        if let project = ComputerPhoneProject.matching(turn.dir) {
            applyToPhone(turn.id, project: project)
            return
        }
        let job = turn.id
        presentConfirmation(
            title: "Apply to Project",
            message: "The changes go into the project on the computer. Nothing is committed.",
            confirmTitle: "Apply",
        ) { [weak self] in
            Task { @MainActor in
                do {
                    let said = try await ComputerCli.apply(job)
                    self?.presentNotice(title: "Apply to Project", message: said)
                } catch {
                    self?.presentNotice(title: "Apply to Project", message: error.readableMessage)
                }
            }
        }
    }
}

extension ComputerAgentController {
    private func applyToPhone(_ job: String, project: ComputerPhoneProject) {
        presentConfirmation(
            title: "Apply to Phone",
            message: "The changed files are written into the project on this phone.",
            confirmTitle: "Apply",
        ) { [weak self] in
            Task { @MainActor in
                do {
                    let count = try await ComputerCli.bringBack(job, into: project)
                    self?.presentNotice(title: "Apply to Phone", message: String(localized: "\(count) files written."))
                } catch {
                    self?.presentNotice(title: "Apply to Phone", message: error.readableMessage)
                }
            }
        }
    }
}

/// The changes of one turn, as the unified diff the computer made.
final class ComputerDiffController: UIViewController {
    private let text: String

    init(text: String) {
        self.text = text
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init(text:)")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "View Changes")
        view.backgroundColor = .systemBackground
        let output = UITextView(frame: view.bounds)
        output.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        output.isEditable = false
        output.font = .monospacedSystemFont(
            ofSize: UIFont.preferredFont(forTextStyle: .footnote).pointSize,
            weight: .regular,
        )
        output.text = text.isEmpty ? String(localized: "No changes.") : text
        view.addSubview(output)
    }
}
