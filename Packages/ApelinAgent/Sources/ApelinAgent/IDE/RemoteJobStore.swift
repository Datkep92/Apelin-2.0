// FORK-PERSONALISATION: IDE C6a — giữ sổ việc gửi sang máy khác qua lần khởi động lại (owner, 2026-12-15)
import Foundation

/// Keeps the jobs handed to another machine on disk, so a job is not forgotten
/// when the app is closed or the device restarts. Everything that can be lost
/// is kept: an entry this build cannot read is counted and reported, never
/// dropped in silence.
struct RemoteJobStore: Sendable {
    static let fileName = "remote-jobs.json"

    /// What came off disk: the entries read, and how many could not be read.
    struct Loaded: Equatable, Sendable {
        var entries: [RemoteJobEntry]
        var unreadable: Int

        var isEmpty: Bool { entries.isEmpty }
    }

    private let file: URL

    init(directory: URL) {
        file = directory.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    /// The file the entries are kept in, so a test can plant one.
    var url: URL { file }

    /// The entries on disk, oldest first. No file yet reads as none. An entry
    /// whose shape this build does not know is counted as unreadable rather
    /// than taken as a job that finished.
    func read() throws -> Loaded {
        guard FileManager.default.fileExists(atPath: file.path) else {
            return Loaded(entries: [], unreadable: 0)
        }
        let boxes = try Self.decoder.decode([LostEntry].self, from: Data(contentsOf: file))
        let entries = boxes.compactMap(\.entry)
        return Loaded(entries: entries, unreadable: boxes.count - entries.count)
    }

    /// Replaces the whole list atomically: the bytes are written beside the
    /// file and renamed over it, so an interrupted write leaves the old list.
    func write(_ entries: [RemoteJobEntry]) throws {
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try Self.encoder.encode(entries)
        let temporary = directory.appendingPathComponent(".\(Self.fileName).\(UUID().uuidString).tmp")
        guard FileManager.default.createFile(
            atPath: temporary.path,
            contents: data,
            attributes: [.posixPermissions: 0o600],
        ) else {
            throw RemoteJobStoreError.io("could not write \(Self.fileName)")
        }
        guard rename(temporary.path, file.path) == 0 else {
            unlink(temporary.path)
            throw RemoteJobStoreError.io("could not replace \(Self.fileName)")
        }
    }

    /// Adds or replaces one entry by its id and writes the list back.
    @discardableResult
    func upsert(_ entry: RemoteJobEntry) throws -> Loaded {
        var loaded = try read()
        if let index = loaded.entries.firstIndex(where: { $0.id == entry.id }) {
            loaded.entries[index] = entry
        } else {
            loaded.entries.append(entry)
        }
        try write(loaded.entries)
        return loaded
    }

    /// One element as it sits on disk: read when this build understands it,
    /// nil when it does not.
    private struct LostEntry: Decodable {
        let entry: RemoteJobEntry?

        init(from decoder: Decoder) throws {
            entry = try? RemoteJobEntry(from: decoder)
        }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    private static let decoder = JSONDecoder()
}

enum RemoteJobStoreError: Error, Equatable {
    case io(String)
}

enum RemoteJobsRecovery {
    /// What the list must say after the app or the device came back up. A job
    /// that was merely sent or running when the process died is set to unknown:
    /// the far end may have run it, and this build was not there to hear the
    /// answer, so it is reconciled rather than called a success. A job that had
    /// already finished keeps its exit code and its log.
    static func afterRestart(_ entries: [RemoteJobEntry]) -> [RemoteJobEntry] {
        entries.map { entry in
            switch entry.phase {
            case .sent, .running:
                var unknown = entry
                unknown.phase = .unknown
                return unknown
            case .finished, .unknown:
                return entry
            }
        }
    }
}
