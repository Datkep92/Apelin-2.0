// FORK-PERSONALISATION: IDE C6c — thu muc nhieu ban ghi viec nen ben vung (owner, 2026-12-15)
import Darwin
import Foundation

/// A directory holding one JSON record per background job, keyed by the job's
/// id. Unlike the single-job store, many jobs live side by side here: saving
/// an id again replaces that job's file rather than adding a second one, and
/// a file written by an older build still reads with defaults for the fields
/// it did not name.
struct BackgroundJobDirectory: Sendable {
    private let directory: URL

    init(directory: URL) {
        self.directory = directory
    }

    /// The device's own: `background-jobs/` inside the app's data folder, so a
    /// record outlives the process that wrote it.
    static func inDataRoot(_ root: ApelinDataRoot) -> BackgroundJobDirectory {
        BackgroundJobDirectory(directory: root.url.appendingPathComponent("background-jobs", isDirectory: true))
    }

    /// The file one job's record lives in. Exposed so a test can plant a
    /// record written by an older build, or a damaged one.
    func url(for id: String) -> URL {
        directory.appendingPathComponent(Self.fileName(for: id), isDirectory: false)
    }

    /// The record for an id, or nil when that job has no file. Nothing is
    /// written and no error is thrown for an id that was never saved.
    func read(id: String) throws -> BackgroundJobRecord? {
        let file = url(for: id)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try Self.decoder.decode(BackgroundJobRecord.self, from: Data(contentsOf: file))
    }

    /// Replaces the record for its id, writing the new bytes to a temporary
    /// file in the same folder and renaming them over the old one. A write
    /// cut short leaves the previous record whole, never a damaged JSON file,
    /// and a second save of the same id never makes a second file.
    func save(_ record: BackgroundJobRecord) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try Self.encoder.encode(record)
        let file = url(for: record.id)
        let temporary = directory.appendingPathComponent(
            ".\(Self.fileName(for: record.id)).\(UUID().uuidString).tmp",
            isDirectory: false,
        )
        guard FileManager.default.createFile(
            atPath: temporary.path,
            contents: data,
            attributes: [.posixPermissions: 0o600],
        ) else {
            throw BackgroundJobStoreError.io("could not write \(Self.fileName(for: record.id))")
        }
        guard rename(temporary.path, file.path) == 0 else {
            unlink(temporary.path)
            throw BackgroundJobStoreError.io("could not replace \(Self.fileName(for: record.id))")
        }
    }

    /// Every record that can be read from the directory, sorted by id. A
    /// damaged file, or one that cannot be read, is skipped: it does not
    /// break the list or hide the good records beside it.
    func list() throws -> [BackgroundJobRecord] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        var records: [BackgroundJobRecord] = []
        for name in names where name.hasPrefix("job-") && name.hasSuffix(".json") {
            let file = directory.appendingPathComponent(name, isDirectory: false)
            guard let data = try? Data(contentsOf: file),
                  let record = try? Self.decoder.decode(BackgroundJobRecord.self, from: data)
            else { continue }
            records.append(record)
        }
        return records.sorted { $0.id < $1.id }
    }

    /// Percent-encodes the id into a safe, deterministic file name: the same
    /// id always names the same file, and no id can escape the directory or
    /// collide with another through a path separator.
    private static func fileName(for id: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return "job-\(encoded).json"
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
