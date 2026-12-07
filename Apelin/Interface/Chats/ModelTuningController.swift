import ApelinProtocol
import UIKit

/// The settings of the model in use, opened from its row below the composer:
/// the context window its context is sized from, the endpoints its words and
/// its pictures go to, and the image model.
///
/// Each model keeps its own, on this device, and nothing is written into the
/// saved sign-in: the key, its configuration and every other model of it stay
/// as they were, and a figure set here reaches the next message that model
/// answers.
///
/// Every row is automatic until the reader types in it, and an empty row says
/// what it will use instead: the window the model's own answer was counted
/// against where the app has that figure, else what the configuration keeps.
final class ModelTuningController: UITableViewController {
    private enum Row: Int, CaseIterable {
        case window, textEndpoint, imageEndpoint, imageModel

        var title: String {
            switch self {
            case .window: String(localized: "Context Window")
            case .textEndpoint: String(localized: "Text Endpoint")
            case .imageEndpoint: String(localized: "Image Endpoint")
            case .imageModel: String(localized: "Image Model")
            }
        }
    }

    private let selection: ComposerModelSelection
    private let saved: AgentModelTuning?
    /// What the saved configuration says, shown as each field's placeholder
    /// so the reader sees what applies without typing anything.
    private let configuration: [String: String]
    /// The configuration's own name, so the sheet says which of several saved
    /// keys these settings belong to; nil for a provider's first one.
    private let configurationName: String?
    /// The window the model's last answer was counted against, when the reader
    /// has set no figure of their own: the automatic value an empty Context
    /// Window row will use, so the row says what it will do.
    private let detectedWindow: Int?
    private var fields: [Row: UITextField] = [:]
    private var cells: [Row: UITableViewCell] = [:]
    /// The provider, the model and the configuration these settings belong
    /// to: data, above the fields, so the sheet says whose settings it is.
    private lazy var identityCell: UITableViewCell = {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.selectionStyle = .none
        var content = cell.defaultContentConfiguration()
        content.text = selection.provider.displayName
        content.secondaryText = [configurationName, selection.model]
            .compactMap { $0 }
            .joined(separator: " · ")
        content.secondaryTextProperties.numberOfLines = 2
        cell.contentConfiguration = content
        return cell
    }()
    var onSave: ((AgentModelTuning) -> Void)?
    /// Takes every setting of this model back to automatic, so the next
    /// message is sent with what the app detects again.
    var onReset: (() -> Void)?

    init(
        selection: ComposerModelSelection,
        tuning: AgentModelTuning?,
        configuration: [String: String],
        configurationName: String? = nil,
        detectedWindow: Int? = nil,
    ) {
        self.selection = selection
        saved = tuning
        self.configuration = configuration
        self.configurationName = configurationName
        self.detectedWindow = detectedWindow
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init(selection:tuning:configuration:configurationName:detectedWindow:)")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Model Settings")
        tableView.keyboardDismissMode = .interactive
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: String(localized: "Save"),
            primaryAction: UIAction { [weak self] _ in self?.save() },
        )
        // Only a model with something set has anything to go back to; the
        // sheet a reader opens on an untouched model says nothing about it.
        if let saved, !saved.isEmpty {
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                title: String(localized: "Reset to Automatic"),
                primaryAction: UIAction { [weak self] _ in self?.reset() },
            )
        }
        for row in Row.allCases {
            let field = UITextField()
            field.font = .preferredFont(forTextStyle: .body)
            field.adjustsFontForContentSizeCategory = true
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.spellCheckingType = .no
            field.smartDashesType = .no
            field.smartQuotesType = .no
            field.clearButtonMode = .whileEditing
            field.returnKeyType = .done
            field.accessibilityLabel = row.title
            field.accessibilityHint = footer(for: row)
            switch row {
            case .window:
                field.keyboardType = .numbersAndPunctuation
                if let window = saved?.contextWindow { field.text = String(window) }
                field.placeholder = automaticWindow
            case .textEndpoint:
                field.keyboardType = .URL
                field.textContentType = .URL
                field.text = saved?.textEndpoint
                field.placeholder = configuration[AgentSignInField.baseURL.rawValue]
            case .imageEndpoint:
                field.keyboardType = .URL
                field.textContentType = .URL
                field.text = saved?.imageEndpoint
                field.placeholder = configuration[AgentSignInField.baseURL.rawValue]
            case .imageModel:
                field.keyboardType = .asciiCapable
                field.text = saved?.imageModel
                field.placeholder = configuration[AgentSignInField.imageModel.rawValue]
            }
            fields[row] = field
            cells[row] = cell(containing: field)
        }
    }

    /// What an empty Context Window row uses, named: the figure the model's
    /// own answer was counted against, else the configuration's, and "Auto"
    /// when nothing says yet.
    private var automaticWindow: String {
        if let detectedWindow { return Self.tokens(detectedWindow) }
        if let declared = configuration[AgentSignInField.contextWindow.rawValue] { return declared }
        return String(localized: "Auto")
    }

    // MARK: - Table

    override func numberOfSections(in _: UITableView) -> Int {
        Row.allCases.count + 1
    }

    override func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int {
        1
    }

    override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? nil : Row(rawValue: section - 1)?.title
    }

    /// What the row does when it is left empty: the automatic value it would
    /// use, said in words, so a reader never has to guess what "empty" means.
    override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section > 0, let row = Row(rawValue: section - 1) else { return nil }
        return footer(for: row)
    }

    private func footer(for row: Row) -> String? {
        switch row {
        case .window:
            guard detectedWindow == nil else {
                return String(localized: "Empty uses the window the last answer was counted against.")
            }
            return String(localized: "Empty uses the detected window: what the endpoint reports, else the saved configuration.")
        case .textEndpoint, .imageEndpoint, .imageModel:
            return String(localized: "Empty uses the value saved in the configuration.")
        }
    }

    override func tableView(_: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard indexPath.section > 0, let row = Row(rawValue: indexPath.section - 1) else {
            return identityCell
        }
        return cells[row] ?? UITableViewCell()
    }

    override func tableView(_: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section > 0, let row = Row(rawValue: indexPath.section - 1) else { return }
        fields[row]?.becomeFirstResponder()
    }

    // MARK: - Saving

    private func cell(containing input: UIView) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.selectionStyle = .none
        cell.isAccessibilityElement = false
        input.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(input)
        let margins = cell.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            input.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            input.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            input.topAnchor.constraint(equalTo: margins.topAnchor),
            input.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            cell.contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 52),
        ])
        return cell
    }

    private func save() {
        view.endEditing(true)
        var window: Int?
        let typed = (fields[.window]?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty {
            guard let parsed = ModelTuningStore.parseWindow(typed) else {
                fields[.window]?.becomeFirstResponder()
                presentWindowRefusal()
                return
            }
            window = parsed
        }
        // A field left empty asks for the configuration's own value again.
        let tuning = AgentModelTuning(
            contextWindow: window,
            textEndpoint: text(of: .textEndpoint),
            imageEndpoint: text(of: .imageEndpoint),
            imageModel: text(of: .imageModel),
        )
        onSave?(tuning)
        navigationController?.dismiss(animated: true)
    }

    private func reset() {
        view.endEditing(true)
        onReset?()
        navigationController?.dismiss(animated: true)
    }

    private func text(of row: Row) -> String? {
        let value = (fields[row]?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private func presentWindowRefusal() {
        presentNotice(
            title: "Model Settings",
            message: "Enter the context window in tokens, such as 1000000 or 1m.",
        )
    }

    /// A count the way the reader reads one: 200,000, not 200000.
    private static func tokens(_ count: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: count)) ?? String(count)
    }
}