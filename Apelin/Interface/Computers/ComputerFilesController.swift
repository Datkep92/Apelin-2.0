import ApelinCore
import UIKit
import UniformTypeIdentifiers

/// Thư mục chia sẻ trên máy tính: xem, tải về điện thoại, và gửi một tệp từ
/// điện thoại lên máy tính.
final class ComputerFilesController: TableController, UIDocumentPickerDelegate {
    private let link = ComputerLink.shared
    private var entries: [RemoteEntry] = []
    private var path = ""
    private var loading = false

    init() {
        super.init(style: .insetGrouped)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Files")
        navigationItem.backButtonDisplayMode = .minimal
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: String(localized: "Send File"),
            style: .plain,
            target: self,
            action: #selector(sendFile),
        )
        reload()
    }

    private func reload() {
        guard !loading else { return }
        loading = true
        Task { @MainActor in
            do {
                entries = try await link.list(path)
            } catch {
                entries = []
                show(error)
            }
            loading = false
            tableView.reloadData()
        }
    }

    override func numberOfSections(in _: UITableView) -> Int { 1 }

    override func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { entries.count }

    override func tableView(_: UITableView, titleForFooterInSection _: Int) -> String? {
        path.isEmpty ? nil : path
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "entry")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "entry")
        var content = UIListContentConfiguration.subtitleCell()
        let entry = entries[indexPath.row]
        content.text = entry.name
        content.image = UIImage(systemName: entry.isFolder ? "folder" : "doc")
        if entry.isFolder {
            content.secondaryText = nil
            cell.accessoryType = .disclosureIndicator
        } else {
            content.secondaryText = ByteCountFormatter.string(fromByteCount: Int64(entry.size), countStyle: .file)
            cell.accessoryType = .none
        }
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let entry = entries[indexPath.row]
        if entry.isFolder {
            path = path.isEmpty ? entry.name : path + "\\" + entry.name
            entries = []
            tableView.reloadData()
            reload()
        } else {
            download(entry)
        }
    }

    private func download(_ entry: RemoteEntry) {
        let remote = path.isEmpty ? entry.name : path + "\\" + entry.name
        Task { @MainActor in
            do {
                let (name, data) = try await link.download(remote)
                let folder = DataFolder.app.root.appendingPathComponent("ComputerFiles")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let target = folder.appendingPathComponent(name)
                try data.write(to: target)
                let alert = UIAlertController(
                    title: String(localized: "Download"),
                    message: target.path,
                    preferredStyle: .alert,
                )
                alert.addAction(UIAlertAction(title: String(localized: "Done"), style: .default))
                present(alert, animated: true)
            } catch {
                show(error)
            }
        }
    }

    @objc private func sendFile() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let remote = path.isEmpty ? url.lastPathComponent : path + "\\" + url.lastPathComponent
        Task { @MainActor in
            do {
                _ = try await link.upload(url, to: remote)
                reload()
            } catch {
                show(error)
            }
        }
    }

    private func show(_ error: Error) {
        let alert = UIAlertController(
            title: String(localized: "Error"),
            message: error.readableMessage,
            preferredStyle: .alert,
        )
        alert.addAction(UIAlertAction(title: String(localized: "Done"), style: .default))
        present(alert, animated: true)
    }
}
