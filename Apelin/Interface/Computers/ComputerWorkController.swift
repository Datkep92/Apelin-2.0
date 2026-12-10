import ApelinCore
import UIKit

/// Làm việc với một máy tính đã nối: gõ lệnh, xem kết quả ngay trong màn này.
final class ComputerWorkController: UIViewController, UITextFieldDelegate {
    private let name: String
    private let link = ComputerLink.shared
    private let output = UITextView()
    private let field = UITextField()
    private let runButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)
    private var running = false

    init(name: String) {
        self.name = name
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init(name:)")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = name
        navigationItem.backButtonDisplayMode = .minimal
        view.backgroundColor = .systemBackground

        output.isEditable = false
        output.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        output.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        output.alwaysBounceVertical = true
        output.accessibilityLabel = String(localized: "Output")

        field.borderStyle = .roundedRect
        field.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        field.placeholder = String(localized: "Run a command")
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.returnKeyType = .send
        field.delegate = self
        field.accessibilityLabel = String(localized: "Run a command")

        runButton.setTitle(String(localized: "Run"), for: .normal)
        runButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        runButton.accessibilityLabel = String(localized: "Run")
        runButton.addTarget(self, action: #selector(runTyped), for: .touchUpInside)

        cancelButton.setTitle(String(localized: "Cancel"), for: .normal)
        cancelButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        cancelButton.tintColor = .systemRed
        cancelButton.accessibilityLabel = String(localized: "Cancel")
        cancelButton.isHidden = true
        cancelButton.addTarget(self, action: #selector(cancelRun), for: .touchUpInside)

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "folder"),
            menu: UIMenu(children: [
                UIAction(title: String(localized: "Files"), image: UIImage(systemName: "folder")) { [weak self] _ in
                    guard let self else { return }
                    navigationController?.pushViewController(ComputerFilesController(), animated: true)
                },
                UIAction(title: String(localized: "Run a Long Job"), image: UIImage(systemName: "hourglass")) { [weak self] _ in
                    guard let self, let command = self.field.text, !command.isEmpty else { return }
                    self.run(command, long: true)
                },
                UIAction(title: String(localized: "Computer Info"), image: UIImage(systemName: "info.circle")) { [weak self] _ in
                    self?.showInfo()
                },
            ]),
        )
        navigationItem.rightBarButtonItem?.accessibilityLabel = String(localized: "Actions")

        let bar = UIStackView(arrangedSubviews: [field, cancelButton, runButton])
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
        if case .connected(_) = link.state {
            append(String(localized: "Connected") + "\n")
        } else {
            append(String(localized: "Not Connected") + "\n")
        }
    }

    func textFieldShouldReturn(_: UITextField) -> Bool {
        runTyped()
        return true
    }

    @objc private func runTyped() {
        guard let command = field.text, !command.isEmpty else { return }
        field.text = ""
        run(command, long: false)
    }

    private func run(_ command: String, long: Bool) {
        guard !running else { return }
        running = true
        cancelButton.isHidden = !long
        cancelButton.isEnabled = true
        append("\n$ " + command + "\n")
        let stream: (String) -> Void = { [weak self] text in
            self?.append(text)
        }
        Task { @MainActor in
            do {
                let code = long
                    ? try await link.runLongJob(command, output: stream)
                    : try await link.run(command, output: stream)
                append("\n" + String(localized: "Done") + " (" + String(code) + ")\n")
            } catch {
                append("\n" + error.readableMessage + "\n")
            }
            running = false
            cancelButton.isHidden = true
        }
    }

    /// Hỏi máy tính tên máy và hệ điều hành (`ver`), hiện ngay vào phần kết quả.
    private func showInfo() {
        guard !running else { return }
        running = true
        append("\n" + name + "\n")
        let stream: (String) -> Void = { [weak self] text in
            self?.append(text)
        }
        Task { @MainActor in
            do {
                _ = try await link.run("ver", output: stream)
            } catch {
                append("\n" + error.readableMessage + "\n")
            }
            running = false
        }
    }

    @objc private func cancelRun() {
        link.cancelJob()
        cancelButton.isEnabled = false
        append("\n" + String(localized: "Cancel") + "…\n")
    }

    private func append(_ text: String) {
        if Thread.isMainThread {
            output.text += text
            let end = output.text.count
            output.scrollRangeToVisible(NSRange(location: end, length: 0))
        } else {
            DispatchQueue.main.async { [weak self] in self?.append(text) }
        }
    }
}
