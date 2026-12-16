// FORK-PERSONALISATION: IDE C6a — ban ghi viec nen ben vung (owner, 2026-12-14)
@testable import ApelinAgent
import Foundation
import Testing

/// A simple, durable record for work running in the background: it comes
/// back whole after a write, a second write does not damage it, and a record
/// an older build wrote still reads.
@Suite("Background job record")
struct BackgroundJobRecordTests {
    private func makeDirectory() throws -> URL {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("background-job-record-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// A record written to disk reads back with every field it was given.
    @Test func `a written record reads back whole`() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BackgroundJobStore(directory: directory)

        let before = try store.read()
        #expect(before == nil, "nothing written yet")

        let when = Date(timeIntervalSince1970: 1_800_000_000)
        let record = BackgroundJobRecord(
            id: "job-1",
            status: .done,
            owner: "mobile",
            started: when,
            finished: when.addingTimeInterval(12),
            evidence: BackgroundJobRecord.Evidence(commit: "abc123", ciRun: "777", version: "0.4.148"),
        )
        try store.write(record)

        let read = try #require(try store.read())
        #expect(read == record)
        #expect(read.id == "job-1")
        #expect(read.status == .done)
        #expect(read.owner == "mobile")
        #expect(read.started == when)
        #expect(read.finished == when.addingTimeInterval(12))
        #expect(read.failureReason == nil)
        #expect(read.evidence.commit == "abc123")
        #expect(read.evidence.ciRun == "777")
        #expect(read.evidence.version == "0.4.148")
    }

    /// A second write replaces the record without damaging the file or
    /// leaving the temporary file behind.
    @Test func `writing again replaces the record without a damaged file`() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BackgroundJobStore(directory: directory)

        let first = BackgroundJobRecord(
            id: "one",
            status: .running,
            owner: "a",
            started: Date(timeIntervalSince1970: 1_000),
        )
        let second = BackgroundJobRecord(
            id: "two",
            status: .failed,
            owner: "b",
            started: Date(timeIntervalSince1970: 2_000),
            finished: Date(timeIntervalSince1970: 2_005),
            failureReason: "the build stopped",
        )
        try store.write(first)
        try store.write(second)

        let read = try #require(try store.read())
        #expect(read == second, "the second write replaced the first whole")
        #expect(read.id == "two")
        #expect(read.failureReason == "the build stopped")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix(".") }
        #expect(leftovers.isEmpty, "the temporary file was renamed away")
    }

    /// A record from an older build that names only some fields still reads,
    /// with defaults standing in for the rest, and no error thrown.
    @Test func `a record missing fields still reads with defaults`() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BackgroundJobStore(directory: directory)

        try Data(#"{"id":"old"}"#.utf8).write(to: store.url)
        let bare = try #require(try store.read())
        #expect(bare.id == "old")
        #expect(bare.status == .queued)
        #expect(bare.owner == "")
        #expect(bare.started == Date(timeIntervalSince1970: 0))
        #expect(bare.finished == nil)
        #expect(bare.failureReason == nil)
        #expect(bare.evidence == BackgroundJobRecord.Evidence())

        try Data(#"{"id":"older","status":"ancient","evidence":{"commit":"deadbeef"}}"#.utf8)
            .write(to: store.url)
        let partial = try #require(try store.read())
        #expect(partial.id == "older")
        // A word this build does not know means the record came from a build
        // that knew more than this one: the job may well have been under way,
        // so it reads as running and recovery is what settles it. Reading it as
        // queued would invite a second start of something already in flight.
        #expect(partial.status == .running, "an unknown status may be running")
        #expect(partial.evidence.commit == "deadbeef")
        #expect(partial.evidence.ciRun == nil)
        #expect(partial.evidence.version == nil)
    }
}
