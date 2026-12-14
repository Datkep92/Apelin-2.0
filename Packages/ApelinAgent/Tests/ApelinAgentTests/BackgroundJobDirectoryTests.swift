// FORK-PERSONALISATION: IDE C6c — thu muc nhieu ban ghi viec nen ben vung (owner, 2026-12-15)
@testable import ApelinAgent
import Foundation
import Testing

/// A directory of durable background-job records: one file per job id, a
/// second save replaces rather than duplicates, a damaged file cannot break
/// the listing, and an unsaved id reads as nil.
@Suite("Background job directory")
struct BackgroundJobDirectoryTests {
    private func makeDirectory() throws -> URL {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("background-job-directory-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// A record saved under an id reads back whole, and only under that id.
    @Test func `a saved record reads back by its id`() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let jobs = BackgroundJobDirectory(directory: directory)

        let when = Date(timeIntervalSince1970: 1_800_000_000)
        let record = BackgroundJobRecord(
            id: "job-1",
            status: .done,
            owner: "mobile",
            started: when,
            finished: when.addingTimeInterval(12),
            evidence: BackgroundJobRecord.Evidence(commit: "abc123", ciRun: "777", version: "0.4.148"),
        )
        try jobs.save(record)

        let read = try #require(try jobs.read(id: "job-1"))
        #expect(read == record)
        #expect(read.id == "job-1")
        #expect(read.status == .done)
        #expect(read.owner == "mobile")
        #expect(read.started == when)
        #expect(read.finished == when.addingTimeInterval(12))
        #expect(read.evidence.commit == "abc123")
        #expect(read.evidence.ciRun == "777")
        #expect(read.evidence.version == "0.4.148")
        #expect(try jobs.read(id: "another-job") == nil)
    }

    /// Saving the same id again keeps the newer record and leaves just one
    /// file for that id, with no temporary file behind.
    @Test func `saving the same id twice keeps the newest without a second file`() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let jobs = BackgroundJobDirectory(directory: directory)

        let first = BackgroundJobRecord(
            id: "job-1",
            status: .queued,
            owner: "a",
            started: Date(timeIntervalSince1970: 1_000),
        )
        let newest = BackgroundJobRecord(
            id: "job-1",
            status: .failed,
            owner: "b",
            started: Date(timeIntervalSince1970: 2_000),
            finished: Date(timeIntervalSince1970: 2_005),
            failureReason: "the build stopped",
        )
        try jobs.save(first)
        try jobs.save(newest)

        let read = try #require(try jobs.read(id: "job-1"))
        #expect(read == newest, "the second save replaced the first whole")
        #expect(read.status == .failed)
        #expect(read.failureReason == "the build stopped")
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(names.filter { $0.hasPrefix("job-") && $0.hasSuffix(".json") }.count == 1)
        #expect(names.filter { $0.hasPrefix(".") }.isEmpty, "the temporary file was renamed away")
    }

    /// A damaged file is passed over when listing: the good records beside
    /// it still come back, and nor does a stray temporary file stop them.
    @Test func `a damaged file is skipped when listing without breaking the list`() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let jobs = BackgroundJobDirectory(directory: directory)

        let one = BackgroundJobRecord(id: "a", status: .running, owner: "m", started: Date(timeIntervalSince1970: 10))
        let two = BackgroundJobRecord(id: "b", status: .done, owner: "m", started: Date(timeIntervalSince1970: 20))
        try jobs.save(one)
        try jobs.save(two)
        try Data(#"{"id":"bad","status":"broken""#.utf8).write(to: jobs.url(for: "bad"))
        try Data("half written".utf8).write(to: directory.appendingPathComponent("job-temp.tmp.json.tmp", isDirectory: false))

        let listed = try jobs.list()
        #expect(listed.count == 2)
        #expect(listed == [one, two])
        #expect(listed.map(\.id) == ["a", "b"])
    }

    /// An id that was never saved reads as nil without throwing.
    @Test func `reading an id that was never saved returns nil`() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let jobs = BackgroundJobDirectory(directory: directory)

        #expect(try jobs.read(id: "missing") == nil)
        #expect(try jobs.list().isEmpty)
    }
}
