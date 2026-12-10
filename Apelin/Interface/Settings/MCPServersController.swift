import UIKit

// FORK-PERSONALISATION: máy chủ MCP khai báo trong Cài đặt (owner, 2026-12-10)
/// The external tool servers (MCP) the agent may use: one row each, a switch
/// to turn one off without deleting it, a row to add one, and a swipe to edit
/// or delete. The declarations live in `Settings/mcp.json`; a chat opened
/// after a change reads them, so the footer says so.
final class MCPServersController: TableController {
    private enum Section: Hashable {
        case servers
        case add
    }

    private enum RowID: Hashable {
        case server(String)
        case add
    }

    private struct Row: Equatable {
        let id: RowID
        let name: String
        let detail: String
        let enabled: Bool
    }

    /// The servers in hand, so a row's switch finds the one it belongs to.
    private var records: [MCPServerRecord] = []

    private lazy var dataSource = TableDataSource<Section, RowID, Row>(
        tableView: tableView,
        identifier: { $0.id },
    ) { [weak self] table, _, row in
        self?.cell(in: table, row: row)
    }

    private func updateRows() {
        records = MCPServers.all
        dataSource.headerTitle = { section in
            switch section {
            case .servers: String(localized: "MCP Servers")
            case .add: nil
            }
        }
        dataSource.footerTitle = { section in
            switch section {
            case .servers:
                String(localized: "Tools named mcp__server__tool come from these servers. A change reaches the next chat you open, not one already running. Swipe a server to edit or delete it.")
            case .add:
                String(localized: "A server is reached over an http(s) address, or run as a local program with its own arguments. Test it from its own page.")
            }
        }
        dataSource.update([
            (.servers, records.map { record in
                Row(id: .server(record.id), name: record.name, detail: record.subtitle, enabled: record.enabled)
            }),
            (.add, [Row(id: .add, name: String(localized: "Add Server"), detail: "", enabled: false)]),
        ], reconfigure: true)
    }

    init() {
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init()")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "MCP Servers")
        updateRows()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateRows()
    }

    private func cell(in tableView: UITableView, row: Row) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "mcp")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "mcp")
        var content = cell.defaultContentConfiguration()
        content.text = row.name
        content.secondaryText = row.detail.isEmpty ? nil : row.detail
        content.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = content
        cell.selectionStyle = .default
        cell.accessoryType = .none
        switch row.id {
        case .server:
            let toggle = (cell.accessoryView as? UISwitch) ?? UISwitch()
            toggle.isOn = row.enabled
            toggle.accessibilityLabel = row.name
            toggle.removeTarget(nil, action: nil, for: .valueChanged)
            toggle.addTarget(self, action: #selector(toggled(_:)), for: .valueChanged)
            toggle.tag = records.firstIndex { $0.id == serverID(row) } ?? -1
            cell.accessoryView = toggle
        case .add:
            cell.accessoryView = nil
        }
        return cell
    }

    private func serverID(_ row: Row) -> String {
        if case let .server(id) = row.id { return id }
        return ""
    }

    override func tableView(_: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let row = dataSource.value(at: indexPath) else { return }
        switch row.id {
        case let .server(id):
            guard let record = MCPServers.server(id) else { return }
            edit(record, isNew: false)
        case .add:
            edit(MCPServerRecord(), isNew: true)
        }
    }

    private func edit(_ record: MCPServerRecord, isNew: Bool) {
        let editor = MCPServerEditorController(record: record, isNew: isNew) { [weak self] saved in
            if isNew {
                MCPServers.add(saved)
            } else {
                MCPServers.update(saved)
            }
            self?.updateRows()
        }
        navigationController?.pushViewController(editor, animated: true)
    }

    @objc private func toggled(_ toggle: UISwitch) {
        guard records.indices.contains(toggle.tag) else { return }
        var record = records[toggle.tag]
        record.enabled = toggle.isOn
        MCPServers.update(record)
        updateRows()
    }

    override func tableView(
        _: UITableView,
        leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath,
    ) -> UISwipeActionsConfiguration? {
        guard case let .server(id)? = dataSource.value(at: indexPath)?.id,
              let record = MCPServers.server(id)
        else { return nil }
        let swipe = UIContextualAction(style: .normal, title: String(localized: "Edit")) { [weak self] _, _, done in
            self?.edit(record, isNew: false)
            done(true)
        }
        swipe.backgroundColor = .systemBlue
        return UISwipeActionsConfiguration(actions: [swipe])
    }

    override func tableView(
        _: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath,
    ) -> UISwipeActionsConfiguration? {
        guard case let .server(id)? = dataSource.value(at: indexPath)?.id,
              MCPServers.server(id) != nil
        else { return nil }
        let swipe = UIContextualAction(style: .destructive, title: String(localized: "Delete")) { [weak self] _, _, done in
            MCPServers.remove(id: id)
            self?.updateRows()
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [swipe])
    }
}

// FORK-PERSONALISATION: máy chủ MCP khai báo trong Cài đặt (owner, 2026-12-10)
/// One MCP server, edited: its name, a description, and either an http(s)
/// address or a local program with its arguments, with a button that reaches
/// the server and lists the tools it offers. The sheet builds nothing until
/// Save.
final class MCPServerEditorController: TableController {
    private enum Section: Hashable {
        case info
        case transport
        case connection
        case test
    }

    private enum RowID: Hashable {
        case name
        case detail
        case kind(MCPServerRecord.Kind)
        case address
        case command
        case arguments
        case test
    }

    private struct Row: Equatable {
        let id: RowID
        let selected: Bool
        let detail: String?
    }

    private let isNew: Bool
    private let onSave: (MCPServerRecord) -> Void
    private var draft: MCPServerRecord
    private var testDetail: String?

    private let nameField = UITextField()
    private let detailField = UITextField()
    private let addressField = UITextField()
    private let commandField = UITextField()
    private let argumentsField = UITextField()

    private lazy var dataSource = TableDataSource<Section, RowID, Row>(
        tableView: tableView,
        identifier: { $0.id },
    ) { [weak self] table, _, row in
        self?.cell(in: table, row: row)
    }

    init(record: MCPServerRecord, isNew: Bool, onSave: @escaping (MCPServerRecord) -> Void) {
        draft = record
        self.isNew = isNew
        self.onSave = onSave
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Use init(record:isNew:onSave:)")
    }

    private var kinds: [MCPServerRecord.Kind] { MCPServerRecord.Kind.allCases }

    private func updateRows() {
        dataSource.headerTitle = { section in
            switch section {
            case .info: String(localized: "Name")
            case .transport: String(localized: "Server Type")
            case .connection: String(localized: "Connection")
            case .test: nil
            }
        }
        let isHTTP = draft.kind == .http
        dataSource.footerTitle = { section in
            switch section {
            case .info, .transport, .test: nil
            case .connection:
                isHTTP
                    ? String(localized: "The address of a streamable HTTP MCP server, beginning with http:// or https://.")
                    : String(localized: "The program to run and its arguments, separated by spaces. It is started on this device and spoken to over its stdin and stdout.")
            }
        }
        let connection: [Row] = switch draft.kind {
        case .http: [Row(id: .address, selected: false, detail: nil)]
        case .stdio: [
            Row(id: .command, selected: false, detail: nil),
            Row(id: .arguments, selected: false, detail: nil),
        ]
        }
        dataSource.update([
            (.info, [
                Row(id: .name, selected: false, detail: nil),
                Row(id: .detail, selected: false, detail: nil),
            ]),
            (.transport, kinds.map { Row(id: .kind($0), selected: $0 == draft.kind, detail: nil) }),
            (.connection, connection),
            (.test, [Row(id: .test, selected: false, detail: testDetail)]),
        ], reconfigure: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = isNew ? String(localized: "New MCP Server") : String(localized: "Edit MCP Server")
        configure(
            nameField,
            label: String(localized: "Name"),
            placeholder: String(localized: "Name"),
            autocapitalization: .none,
        )
        configure(
            detailField,
            label: String(localized: "Description"),
            placeholder: String(localized: "Description"),
            autocapitalization: .sentences,
        )
        configure(
            addressField,
            label: String(localized: "Address"),
            placeholder: "https://example.com/mcp",
            autocapitalization: .none,
        )
        configure(
            commandField,
            label: String(localized: "Program"),
            placeholder: "/var/jb/usr/bin/server",
            autocapitalization: .none,
        )
        configure(
            argumentsField,
            label: String(localized: "Arguments"),
            placeholder: "--port 8080",
            autocapitalization: .none,
        )
        nameField.text = draft.name
        detailField.text = draft.detail
        addressField.text = draft.url
        commandField.text = draft.command
        argumentsField.text = draft.arguments.joined(separator: " ")
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: String(localized: "Save"),
            primaryAction: UIAction { [weak self] _ in self?.save() },
        )
        updateRows()
    }

    /// One line of text a row carries: a `UITextField` sized to the row,
    /// never an accessibility element of its own, since the field inside it
    /// is the one VoiceOver reads. The label and placeholder are already
    /// resolved text, so an example address is passed as it is and never
    /// becomes a translated key.
    private func configure(
        _ field: UITextField,
        label: String,
        placeholder: String,
        autocapitalization: UITextAutocapitalizationType,
    ) {
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.autocapitalizationType = autocapitalization
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.clearButtonMode = .whileEditing
        field.returnKeyType = .done
        field.placeholder = placeholder
        field.accessibilityLabel = label
    }

    private func cell(in tableView: UITableView, row: Row) -> UITableViewCell {
        switch row.id {
        case .name: return fieldCell(in: tableView, field: nameField, reuse: "mcpName")
        case .detail: return fieldCell(in: tableView, field: detailField, reuse: "mcpDetail")
        case .address: return fieldCell(in: tableView, field: addressField, reuse: "mcpAddress")
        case .command: return fieldCell(in: tableView, field: commandField, reuse: "mcpCommand")
        case .arguments: return fieldCell(in: tableView, field: argumentsField, reuse: "mcpArguments")
        case let .kind(kind):
            let cell = tableView.dequeueReusableCell(withIdentifier: "mcpKind")
                ?? UITableViewCell(style: .default, reuseIdentifier: "mcpKind")
            var content = cell.defaultContentConfiguration()
            content.text = Self.title(for: kind)
            cell.contentConfiguration = content
            cell.accessoryType = row.selected ? .checkmark : .none
            cell.accessibilityTraits = row.selected ? [.button, .selected] : [.button]
            cell.selectionStyle = .default
            return cell
        case .test:
            let cell = tableView.dequeueReusableCell(withIdentifier: "mcpTest")
                ?? UITableViewCell(style: .value1, reuseIdentifier: "mcpTest")
            var content = UIListContentConfiguration.valueCell()
            content.text = String(localized: "Test Connection")
            content.secondaryText = row.detail
            content.secondaryTextProperties.color = .secondaryLabel
            content.secondaryTextProperties.lineBreakMode = .byTruncatingMiddle
            cell.contentConfiguration = content
            cell.accessoryType = .none
            cell.selectionStyle = .default
            cell.accessibilityTraits = [.button]
            return cell
        }
    }

    private func fieldCell(in tableView: UITableView, field: UITextField, reuse: String) -> UITableViewCell {
        if let cell = tableView.dequeueReusableCell(withIdentifier: reuse) {
            return cell
        }
        let cell = UITableViewCell(style: .default, reuseIdentifier: reuse)
        cell.selectionStyle = .none
        cell.isAccessibilityElement = false
        field.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(field)
        let margins = cell.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            field.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            field.topAnchor.constraint(equalTo: margins.topAnchor),
            field.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            cell.contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        return cell
    }

    private static func title(for kind: MCPServerRecord.Kind) -> String {
        switch kind {
        case .http: String(localized: "HTTP Address")
        case .stdio: String(localized: "Local Program")
        }
    }

    override func tableView(_: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool {
        switch dataSource.value(at: indexPath)?.id {
        case .kind, .test: return true
        default: return false
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let row = dataSource.value(at: indexPath) else { return }
        switch row.id {
        case let .kind(kind):
            pullText()
            draft.kind = kind
            updateRows()
        case .test:
            runTest()
        default:
            return
        }
    }

    private func pullText() {
        draft.name = nameField.text ?? ""
        draft.detail = detailField.text ?? ""
        draft.url = addressField.text ?? ""
        draft.command = commandField.text ?? ""
        draft.arguments = (argumentsField.text ?? "")
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    }

    private func save() {
        view.endEditing(true)
        pullText()
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard MCPServerRecord.isValidName(name) else {
            presentNotice(
                title: "Name the Server",
                message: "A server name uses letters, digits, _ and -, and is not empty.",
            )
            return
        }
        var record = draft
        record.name = name
        record.detail = draft.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        switch record.kind {
        case .http:
            guard record.address != nil else {
                presentNotice(
                    title: "Enter an Address",
                    message: "An http server needs an address beginning with http:// or https://.",
                )
                return
            }
            record.command = ""
            record.arguments = []
        case .stdio:
            guard record.program != nil else {
                presentNotice(
                    title: "Enter a Program",
                    message: "A local server needs the program to run.",
                )
                return
            }
            record.url = ""
        }
        onSave(record)
        navigationController?.popViewController(animated: true)
    }

    private func runTest() {
        view.endEditing(true)
        pullText()
        let record = draft
        switch record.kind {
        case .http:
            guard record.address != nil else {
                presentNotice(
                    title: "Enter an Address",
                    message: "An http server needs an address beginning with http:// or https://.",
                )
                return
            }
        case .stdio:
            guard record.program != nil else {
                presentNotice(
                    title: "Enter a Program",
                    message: "A local server needs the program to run.",
                )
                return
            }
        }
        testDetail = String(localized: "Testing…")
        updateRows()
        Task { [weak self] in
            let result = await MCPProbe.test(record)
            await MainActor.run {
                guard let self else { return }
                if result.ok {
                    let message = Self.toolsMessage(result.tools)
                    self.testDetail = message
                    self.presentNotice(title: "Server Reached", message: message)
                } else {
                    let message = result.error ?? "The server could not be reached."
                    self.testDetail = message
                    self.presentNotice(title: "Connection Failed", message: message)
                }
                self.updateRows()
            }
        }
    }

    private static func toolsMessage(_ tools: [String]) -> String {
        tools.isEmpty
            ? String(localized: "The server answered but named no tools.")
            : tools.joined(separator: ", ")
    }
}
