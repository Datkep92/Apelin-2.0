import ApelinCore
import ApelinProtocol
import Darwin
import Runestone
import RunestoneLanguageSupport
import RunestoneThemeSupport
import UIKit

/// Where an editor opens to, sent by the list that opened it (C2b).
enum EditorJump {
    /// A diagnostics item: the line and the revision the file had when the
    /// check ran. A mismatch, or no revision, warns that the position may
    /// have shifted.
    case diagnostic(line: Int, revision: String?)
    /// A crash frame: a location read from a dSYM, with no revision to check
    /// against, so the editor says where the line came from rather than
    /// presenting it as the current one.
    case frame(line: Int)

    var line: Int {
        switch self {
        case let .diagnostic(line, _): line
        case let .frame(line): line
        }
    }
}

/// One project file: read, and — where the host grants it — edited as a draft
/// with a revision, saved through the same protected-edit path C1 built
/// (backup first, atomic replace, a version that refuses an overwrite), with a
/// real diff, a conflict it never papers over, a draft undo that is not a
/// write, and a file-level revert that goes through a backup.
/// FORK-PERSONALISATION: the IDE's one-file editor (owner, 2026-12-13).
final class FileViewerViewController: UIViewController {
    private let projectName: String
    private let relativePath: String
    private let path: String
    /// Where on open the editor should land, from a diagnostics item or a
    /// crash frame (C2b), and the line to mark there. Spent after the first
    /// jump, so a reload does not move the caret again.
    private var jump: EditorJump?
    // FORK-PERSONALISATION: trình soạn thảo tô màu cú pháp, số dòng, tìm/thay (owner, 2026-12-18)
    private let textView = TextView()
    private let languageProvider = RunestoneLanguageProvider()

    /// Above this a file opens as plain text: parsing it would stall a phone.
    private static let highlightLimit = 400_000

    private var theme: any EditorTheme {
        traitCollection.userInterfaceStyle == .dark ? OneDarkTheme() : TomorrowTheme(size: 13)
    }

    private var draft: FileEditorDraft?
    private var version: FileVersion?
    private var grantID: String?
    private var backups: [String] = []
    private var needsConfirmation = false
    /// The caret offsets a "back" reaches, newest last.
    private var positionStack: [Int] = []
    private var previewURL: URL?

    private lazy var saveItem = UIBarButtonItem(
        title: String(localized: "Save"),
        style: .done,
        target: self,
        action: #selector(saveTapped),
    )
    private lazy var menuItem = UIBarButtonItem(
        image: UIImage(systemName: "ellipsis.circle"),
        menu: nil,
    )

    private static let previewableExtensions: Set<String> = ["html", "htm", "svg"]

    init(
        projectName: String,
        relativePath: String,
        path: String,
        jump: EditorJump? = nil,
    ) {
        self.projectName = projectName
        self.relativePath = relativePath
        self.path = path
        self.jump = jump
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = (relativePath as NSString).lastPathComponent
        navigationItem.backButtonDisplayMode = .minimal
        view.backgroundColor = .systemBackground
        menuItem.accessibilityLabel = String(localized: "File actions")

        textView.showLineNumbers = true
        textView.isFindInteractionEnabled = true
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 4, bottom: 8, right: 8)
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)
        applyTheme()

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            // The keyboard covers no line of the file.
            textView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])

        load()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            applyTheme()
        }
    }

    private func applyTheme() {
        let theme = self.theme
        textView.theme = theme
        textView.backgroundColor = theme.backgroundColor
    }

    /// Puts a whole new text in the editor, parsed as the file's language.
    private func display(_ text: String) {
        let language = text.utf16.count <= Self.highlightLimit ? RunestoneLanguage(fileName: relativePath) : nil
        let state = if let language {
            TextViewState(text: text, theme: theme, language: language.treeSitterLanguage, languageProvider: languageProvider)
        } else {
            TextViewState(text: text, theme: theme)
        }
        textView.setState(state)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if draft != nil {
            positionDefaults.set(textView.selectedRange.location, forKey: positionKey)
        }
    }

    // MARK: - Load

    private func load() {
        previewURL = resolvedPreviewURL()
        textView.isEditable = false
        Task { await openForEditing() }
    }

    /// Asks the host to grant an edit of this file. A grant means the file is a
    /// regular, editable text file inside the project; a refusal carries its
    /// own reason and the file opens read-only.
    private func openForEditing() async {
        do {
            let (opened, descriptor) = try await ApelinService.app.protectedEditOpen(path: path)
            grantID = opened.grantID
            version = opened.version
            backups = opened.backups
            needsConfirmation = opened.needsConfirmation
            let data = descriptor.flatMap { try? FileHandle(fileDescriptor: $0.rawValue, closeOnDealloc: false).readToEnd() } ?? Data()
            guard let text = String(data: data, encoding: .utf8) else {
                showReadOnly(reason: String(localized: "This file is not text, so it opens read-only."))
                return
            }
            beginEditing(text: text, revision: opened.version.sha256 ?? "")
        } catch {
            let reason = (error as? ApelinError)?.description ?? error.readableMessage
            showReadOnly(reason: reason)
        }
    }

    private func beginEditing(text: String, revision: String) {
        var draft = FileEditorDraft(path: relativePath, revision: revision, opened: text)
        draft.text = text
        self.draft = draft
        display(text)
        textView.isEditable = true
        configureForCode()
        textView.editorDelegate = self
        buildMenu()
        refreshDirtyState()
        if let jump {
            jumpTo(jump)
        } else {
            restorePosition()
        }
    }

    private func showReadOnly(reason: String) {
        draft = nil
        textView.isEditable = false
        if textView.text.isEmpty {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
                if let text = String(data: data, encoding: .utf8) {
                    display(text)
                } else {
                    textView.text = String(format: String(localized: "Binary file (%d bytes)."), data.count)
                }
            } else {
                textView.text = String(localized: "Unable to read file.")
            }
        }
        navigationItem.prompt = reason
        refreshDirtyState()
    }

    private func configureForCode() {
        textView.autocorrectionType = .no
        textView.autocapitalizationType = .none
        textView.spellCheckingType = .no
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        textView.inputAccessoryView = EditorKeyBar(editor: textView)
    }

    private func resolvedPreviewURL() -> URL? {
        let fileExtension = (relativePath as NSString).pathExtension.lowercased()
        guard FileViewerViewController.previewableExtensions.contains(fileExtension) else { return nil }
        return URL(fileURLWithPath: path)
    }

    // MARK: - Menu and buttons

    private func buildMenu() {
        var actions: [UIKit.UIAction] = []
        if previewURL != nil {
            actions.append(UIKit.UIAction(title: String(localized: "Preview"), image: UIImage(systemName: "safari")) { [weak self] _ in
                self?.previewTapped()
            })
        }
        if draft?.isDirty == true {
            actions.append(UIKit.UIAction(title: String(localized: "Diff"), image: UIImage(systemName: "plusminus")) { [weak self] _ in
                self?.showDiff()
            })
            actions.append(UIKit.UIAction(
                title: String(localized: "Discard Changes"),
                image: UIImage(systemName: "arrow.uturn.backward"),
                attributes: .destructive,
            ) { [weak self] _ in
                self?.discardChanges()
            })
        }
        actions.append(UIKit.UIAction(title: String(localized: "Find and Replace"), image: UIImage(systemName: "magnifyingglass")) { [weak self] _ in
            self?.textView.findInteraction?.presentFindNavigator(showingReplace: self?.textView.isEditable == true)
        })
        actions.append(UIKit.UIAction(title: String(localized: "Go to Line…"), image: UIImage(systemName: "number")) { [weak self] _ in
            self?.goToLine()
        })
        if !positionStack.isEmpty {
            actions.append(UIKit.UIAction(
                title: String(localized: "Back to Previous Position"),
                image: UIImage(systemName: "arrow.uturn.left"),
            ) { [weak self] _ in
                self?.backToPreviousPosition()
            })
        }
        if !backups.isEmpty {
            actions.append(UIKit.UIAction(title: String(localized: "Restore Backup…"), image: UIImage(systemName: "clock.arrow.circlepath")) { [weak self] _ in
                self?.restoreBackup()
            })
        }
        menuItem.menu = UIMenu(children: actions)
    }

    private func refreshDirtyState() {
        let name = (relativePath as NSString).lastPathComponent
        let dirty = draft?.isDirty == true
        title = dirty ? "• \(name)" : name
        saveItem.isEnabled = dirty
        navigationItem.setRightBarButtonItems(dirty ? [saveItem, menuItem] : [menuItem], animated: false)
        buildMenu()
    }

    // MARK: - Diff, undo, revert

    private func showDiff() {
        guard let draft else { return }
        let diff = draft.diff()
        navigationController?.pushViewController(EditorDiffViewController(title: draft.path, diff: diff), animated: true)
    }

    /// A draft undo: the text goes back to the file on disk, nothing is written.
    private func discardChanges() {
        guard var draft, draft.isDirty else { return }
        draft.discardChanges()
        self.draft = draft
        display(draft.text)
        refreshDirtyState()
    }

    private func goToLine() {
        guard draft != nil else { return }
        presentTextInput(
            title: "Go to Line",
            message: "The line number to reach.",
            placeholder: "Line number",
            doneTitle: "Go",
        ) { [weak self] typed in
            guard let self, let line = Int(typed.trimmingCharacters(in: .whitespaces)), let draft = self.draft,
                  let offset = draft.offset(ofLine: line)
            else { return }
            self.positionStack.append(self.textView.selectedRange.location)
            self.moveCaret(to: offset)
            self.refreshDirtyState()
        }
    }

    private func backToPreviousPosition() {
        guard let offset = positionStack.popLast() else { return }
        moveCaret(to: offset)
        refreshDirtyState()
    }

    private func moveCaret(to offset: Int) {
        let capped = min(max(0, offset), textView.text.utf16.count)
        textView.selectedRange = NSRange(location: capped, length: 0)
        textView.scrollRangeToVisible(NSRange(location: capped, length: 0))
    }

    private func restoreBackup() {
        guard draft != nil, !backups.isEmpty else { return }
        let sheet = UIAlertController(title: String(localized: "Restore a Backup"), message: nil, preferredStyle: .actionSheet)
        for name in backups {
            sheet.addAction(UIAlertAction(title: name, style: .default) { [weak self] _ in
                self?.applyBackup(named: name)
            })
        }
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.barButtonItem = menuItem
        }
        present(sheet, animated: true)
    }

    /// A file revert: the chosen backup becomes the draft and is saved through
    /// the protected edit, so the file on disk is backed up first and the save
    /// still refuses a version that moved.
    private func applyBackup(named name: String) {
        guard var draft else { return }
        // `DataFolder.app`, not `NSHomeDirectory()`: the app is handed a data
        // container, so the latter answers a path inside
        // `Containers/Data/Application/<uuid>` and reads nothing, while the
        // host's backups live in mobile's own `~/Documents/wiki.qaq.apelin`.
        let backupPath = DataFolder.app.backups.appendingPathComponent(name).path
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: backupPath)),
              let text = String(data: data, encoding: .utf8)
        else {
            presentNotice(title: "Unable to Restore", message: "That backup could not be read as text.")
            return
        }
        draft.text = text
        self.draft = draft
        display(text)
        refreshDirtyState()
        save()
    }

    // MARK: - Save

    @objc private func saveTapped() { save() }

    private func save() {
        guard let draft, let version, let grantID, draft.isDirty else { return }
        if needsConfirmation {
            presentConfirmation(
                title: "Save This File?",
                message: "This is a launch daemon property list. It is saved only, never loaded.",
                cancelTitle: "Cancel",
                confirmTitle: "Save",
            ) { [weak self] in
                self?.commit(text: draft.text, grantID: grantID, version: version, confirmed: true)
            }
            return
        }
        commit(text: draft.text, grantID: grantID, version: version, confirmed: false)
    }

    private func commit(text: String, grantID: String, version: FileVersion, confirmed: Bool) {
        let data = Data(text.utf8)
        Task {
            do {
                let (descriptor, temporary) = try Self.contentsDescriptor(data)
                defer { try? FileManager.default.removeItem(at: temporary) }
                let response = try await ApelinService.app.protectedEditCommit(
                    grantID: grantID,
                    contents: descriptor,
                    expectedVersion: version,
                    confirmed: confirmed,
                )
                saved(revision: response.version.sha256 ?? "")
            } catch let error as ApelinError where error.code == .conflict {
                presentConflict()
            } catch {
                presentNotice(title: "Unable to Save", message: error.readableMessage)
            }
        }
    }

    private func saved(revision: String) {
        guard var draft else { return }
        draft.saved(revision: revision)
        self.draft = draft
        refreshDirtyState()
        // The grant is spent by the save; open again so the next edit has one,
        // and pick up the refreshed backups list.
        Task { await reopen() }
    }

    private func reopen() async {
        do {
            let (opened, descriptor) = try await ApelinService.app.protectedEditOpen(path: path)
            grantID = opened.grantID
            version = opened.version
            backups = opened.backups
            needsConfirmation = opened.needsConfirmation
            // Keep the user's text; only refresh what the host knows.
            if var draft, draft.text == draft.opened {
                let data = descriptor.flatMap { try? FileHandle(fileDescriptor: $0.rawValue, closeOnDealloc: false).readToEnd() } ?? Data()
                if let text = String(data: data, encoding: .utf8), text != draft.opened {
                    draft.reloaded(revision: opened.version.sha256 ?? "", text: text)
                    self.draft = draft
                    display(text)
                }
            }
            refreshDirtyState()
        } catch {
            // The file may have been removed; leave the draft as it is.
            refreshDirtyState()
        }
    }

    /// A file that changed on disk is never overwritten: the draft is kept and
    /// the user chooses to reload.
    private func presentConflict() {
        let alert = UIAlertController(
            title: String(localized: "File Changed on Disk"),
            message: String(localized: "This file changed on disk since you opened it. Your draft is kept. Reload to start from the disk version."),
            preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "Keep Editing"), style: .cancel))
        alert.addAction(UIAlertAction(title: String(localized: "Reload from Disk"), style: .destructive) { [weak self] _ in
            self?.reloadFromDisk()
        })
        present(alert, animated: true)
    }

    private func reloadFromDisk() {
        Task {
            await openForEditing()
            await reopen()
        }
    }

    private static func contentsDescriptor(_ data: Data) throws -> (OwnedDescriptor, URL) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("apelin-edit-\(UUID().uuidString)")
        try data.write(to: url)
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw ApelinError(.internal, "could not stage the edit") }
        return (OwnedDescriptor(adopting: descriptor), url)
    }

    private var positionDefaults: UserDefaults { .standard }
    private var positionKey: String { "apeFileEditorPosition.\(projectName)/\(relativePath)" }

    private func restorePosition() {
        let saved = positionDefaults.integer(forKey: positionKey)
        guard saved > 0 else { return }
        moveCaret(to: saved)
    }

    // MARK: - Diagnostics (C2b)

    /// Reaches the line the list sent the editor to, then spends the jump so a
    /// reload does not move the caret again. A diagnostics item names the
    /// revision the file had when the check ran: the line is highlighted only
    /// when the file still holds that revision, a mismatch warns, and no
    /// revision claims nothing. A crash frame names a line from the build that
    /// crashed and always says so.
    private func jumpTo(_ jump: EditorJump) {
        self.jump = nil
        guard let draft else { return }
        guard let offset = draft.offset(ofLine: jump.line) else { return }
        positionStack.append(textView.selectedRange.location)
        moveCaret(to: offset)
        switch jump {
        case .frame:
            notice(
                title: "Line From a Crash Report",
                message: "This line comes from the build that crashed; the file may have changed since, so it may not be the line the frame means now.",
            )
        case let .diagnostic(_, revision):
            if revision == nil {
                break // No content mark to check against, so nothing is claimed.
            }
            if revision == version?.sha256 {
                highlight(line: jump.line)
            } else {
                notice(
                    title: "Position May Have Shifted",
                    message: "The file changed since this diagnostic was found, so the line shown may not be the one it named.",
                )
            }
        }
        refreshDirtyState()
    }

    /// A notice shown after the push finishes: presenting one while the editor
    /// is still being pushed can drop it.
    private func notice(title: String.LocalizationValue, message: String.LocalizationValue) {
        DispatchQueue.main.async { [weak self] in
            self?.presentNotice(title: title, message: message)
        }
    }

    private func highlight(line: Int) {
        guard let draft, let start = draft.offset(ofLine: line) else { return }
        let end = draft.offset(ofLine: line + 1) ?? textView.text.utf16.count
        let length = end - start
        guard length > 0 else { return }
        textView.highlightedRanges = [HighlightedRange(
            range: NSRange(location: start, length: length),
            color: UIColor.systemYellow.withAlphaComponent(0.28),
        )]
    }

    /// The highlight marks the line a diagnostic named at a revision; the first
    /// edit makes it stale, so it is lifted.
    private func clearHighlight() {
        if !textView.highlightedRanges.isEmpty {
            textView.highlightedRanges = []
        }
    }

    @objc private func previewTapped() {
        guard let previewURL else { return }
        CaptureOpener.open(previewURL) { [weak self] in
            self?.presentNotice(
                title: "Apelin Capture is not installed",
                message: "Install Apelin Capture to open this page and capture its API calls.",
            )
        }
    }
}

extension FileViewerViewController: @preconcurrency TextViewDelegate {
    func textViewDidChange(_ textView: TextView) {
        clearHighlight()
        guard var draft else { return }
        draft.text = textView.text
        self.draft = draft
        refreshDirtyState()
    }
}

/// The unified diff of a draft and the file on disk, coloured by line.
private final class EditorDiffViewController: UIViewController {
    private let diff: String
    private let textView = UITextView()

    init(title: String, diff: String) {
        self.diff = diff
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.backButtonDisplayMode = .minimal
        textView.isEditable = false
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
        let base = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let attributed = NSMutableAttributedString()
        for line in diff.split(separator: "\n", omittingEmptySubsequences: false) {
            let text = String(line) + "\n"
            let color: UIColor
            if line.hasPrefix("+++") || line.hasPrefix("---") {
                color = .secondaryLabel
            } else if line.hasPrefix("+") {
                color = .systemGreen
            } else if line.hasPrefix("-") {
                color = .systemRed
            } else if line.hasPrefix("@@") {
                color = .systemCyan
            } else {
                color = .label
            }
            attributed.append(NSAttributedString(string: text, attributes: [.font: base, .foregroundColor: color]))
        }
        textView.attributedText = attributed.length == 0 ? NSAttributedString(string: String(localized: "No changes.")) : attributed
    }
}
