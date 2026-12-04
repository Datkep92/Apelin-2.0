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
    private var fields: [Row: UITextField] = [:]
    private var cells: [Row: UITableViewCell] = [:]
    /// The provider and the model these settings belong to: data, above the
    /// fields, so the sheet says whose settings it is.
    private lazy var identityCell: UITableViewCell = {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.selectionStyle = .none
        var content = cell.defaultContentConfiguration()
        content.text = selection.provider.displayName
        content.secondaryText = selection.model
        cell.contentConfiguration = content
        return cell
    }()
    var onSave: ((AgentModelTuning) -> Void)?

    init(selection: ComposerModelSelection, tuning: AgentModelTuning?, configuration: [String: String]) {
        self.selection = selection
        saved = tuning
        self.configuration = configuration
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init(selection:tuning:configuration:)")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Model Settings")
        tableView.keyboardDismissMode = .interactive
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: String(localized: "Save"),
            primaryAction: UIAction { [weak self] _ in self?.save() },
        )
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
            switch row {
            case .window:
                field.keyboardType = .numbersAndPunctuation
                if let window = saved?.contextWindow ?? nil { field.text = String(window) }
                field.placeholder = configuration[AgentSignInField.contextWindow.rawValue]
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
}
