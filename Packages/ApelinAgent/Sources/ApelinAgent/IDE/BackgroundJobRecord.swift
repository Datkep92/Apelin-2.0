// FORK-PERSONALISATION: IDE C6a — ban ghi viec nen ben vung (owner, 2026-12-14)
import Darwin
import Foundation

/// One durable background job, kept as a JSON file so a job started before
/// Apelin stopped can be accounted for when it comes back. A record an older
/// build wrote — one missing fields this build knows — still reads: the
/// fields it did not name take a default, never an error.
struct BackgroundJobRecord: Codable, Equatable, Sendable {
    /// Where a job has got to.
    enum Status: String, Codable, Sendable, CaseIterable {
        case queued
        case running
        case done
        case failed
        case stopped
    }

    /// The build a job is tied to. Every field is optional so a record written
    /// before evidence was kept still reads.
    struct Evidence: Codable, Equatable, Sendable {
        var commit: String?
        var ciRun: String?
        var version: String?

        init(commit: String? = nil, ciRun: String? = nil, version: String? = nil) {
            self.commit = commit
            self.ciRun = ciRun
            self.version = version
        }
    }

    var id: String
    var status: Status
    /// Who owns the job: the session or person that started it.
    var owner: String
    var started: Date
    var finished: Date?
    var evidence: Evidence
    /// Why the job failed, when it did.
    var failureReason: String?
    /// When that process started, in microseconds since 1970, so a pid the
    /// system handed to somebody else is not mistaken for the same job still
    /// running.
    // FORK-PERSONALISATION: IDE C6 — mốc bắt đầu của tiến trình (owner, 2026-12-16)
    var pidStarted: UInt64?

    /// The process that ran it, when a build that keeps one wrote the record.
    /// It is what tells a later launch whether a job left `running` is really
    /// still going, rather than assuming it is dead.
    // FORK-PERSONALISATION: IDE C6 — ghi tien trinh da chay viec (owner, 2026-12-16)
    var pid: Int32?

    init(
        id: String = UUID().uuidString,
        status: Status = .queued,
        owner: String = "",
        started: Date = Date(),
        finished: Date? = nil,
        evidence: Evidence = Evidence(),
        failureReason: String? = nil,
        pid: Int32? = nil,
        pidStarted: UInt64? = nil,
    ) {
        self.id = id
        self.status = status
        self.owner = owner
        self.started = started
        self.finished = finished
        self.evidence = evidence
        self.failureReason = failureReason
        self.pid = pid
        self.pidStarted = pidStarted
    }

    /// Reads what is there, putting a default in place of every field a
    /// record from an older build did not write. A status this build does not
    /// know is read as `running`: the job may well have been under way when the
    /// process died, and recovery is what reconciles it — reading it as queued
    /// would leave it looking untouched for ever.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? values.decode(String.self, forKey: .id)) ?? ""
        if let raw = try? values.decode(String.self, forKey: .status),
           let known = Status(rawValue: raw) {
            status = known
        } else {
            status = raw_status_was_present(values) ? .running : .queued
        }
        owner = (try? values.decode(String.self, forKey: .owner)) ?? ""
        started = (try? values.decode(Date.self, forKey: .started)) ?? Date(timeIntervalSince1970: 0)
        finished = try? values.decode(Date.self, forKey: .finished)
        evidence = (try? values.decode(Evidence.self, forKey: .evidence)) ?? Evidence()
        failureReason = try? values.decode(String.self, forKey: .failureReason)
        pid = try? values.decode(Int32.self, forKey: .pid)
        pidStarted = try? values.decode(UInt64.self, forKey: .pidStarted)
    }

    /// Whether the record carried a status at all: a record written before the
    /// field existed is queued, while one written with a word this build does
    /// not know may have been running.
    private static func raw_status_was_present(
        _ values: KeyedDecodingContainer<CodingKeys>,
    ) -> Bool {
        (try? values.decode(String.self, forKey: .status)) != nil
    }
}

enum BackgroundJobStoreError: Error, Equatable {
    case io(String)
}

/// The single JSON file one background job's record lives in. A write goes
/// to a temporary file in the same folder and is renamed over the record, so
/// a write cut short leaves the previous record whole rather than a damaged
/// one.
struct BackgroundJobStore: Sendable {
    static let fileName = "background-job.json"

    private let file: URL

    init(directory: URL) {
        file = directory.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    /// The file the record is kept in, so a test can plant a record written
    /// by an older build.
    var url: URL { file }

    /// The record on disk, or nil when none has been written. A record from
    /// an older build reads with defaults for the fields it did not name.
    func read() throws -> BackgroundJobRecord? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try Self.decoder.decode(BackgroundJobRecord.self, from: Data(contentsOf: file))
    }

    /// Replaces the record atomically: the new bytes are written to a
    /// temporary file and renamed over the old one, so nothing already there
    /// is lost part way through.
    func write(_ record: BackgroundJobRecord) throws {
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try Self.encoder.encode(record)
        let temporary = directory.appendingPathComponent(".\(Self.fileName).\(UUID().uuidString).tmp")
        guard FileManager.default.createFile(
            atPath: temporary.path,
            contents: data,
            attributes: [.posixPermissions: 0o600],
        ) else {
            throw BackgroundJobStoreError.io("could not write \(Self.fileName)")
        }
        guard rename(temporary.path, file.path) == 0 else {
            unlink(temporary.path)
            throw BackgroundJobStoreError.io("could not replace \(Self.fileName)")
        }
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
