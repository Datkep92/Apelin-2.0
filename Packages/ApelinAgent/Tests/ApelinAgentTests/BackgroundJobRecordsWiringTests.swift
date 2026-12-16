// FORK-PERSONALISATION: IDE C6 — viec nen ghi so xuong dia va doi soat sau khoi dong lai (owner, 2026-12-16)
@testable import ApelinAgent
import Darwin
import enum ApelinProtocol.AgentToolName
import Foundation
import KWWKAgent
import KWWKAI
import Testing

@Suite("Background job records")
struct BackgroundJobRecordsWiringTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("bg-records-\(UUID().uuidString)", isDirectory: true)
    }

    private func directory(_ url: URL) -> BackgroundJobDirectory {
        BackgroundJobDirectory(directory: url)
    }

    @Test
    func `a job that finishes leaves a record saying it is done`() async throws {
        let url = folder()
        let store = directory(url)
        let jobs = BackgroundJobs(records: store, owner: "session-1")
        let job = try await jobs.start(tool: .shellRun, label: "make") {
            RunCodeResponse(exitCode: 0, stdout: "ok\n", stderr: "")
        }
        _ = await jobs.waitFor(job.id, seconds: 5, cancelled: { false })
        let record = try store.read(id: job.id)
        #expect(record?.status == .done)
        #expect(record?.owner == "session-1")
        #expect(record?.finished != nil)
    }

    @Test
    func `a job that exits non-zero is recorded as failed`() async throws {
        let url = folder()
        let store = directory(url)
        let jobs = BackgroundJobs(records: store, owner: "session-1")
        let job = try await jobs.start(tool: .shellRun, label: "make") {
            RunCodeResponse(exitCode: 2, stdout: "", stderr: "boom\n")
        }
        _ = await jobs.waitFor(job.id, seconds: 5, cancelled: { false })
        let record = try store.read(id: job.id)
        #expect(record?.status == .failed)
    }

    @Test
    func `a job that could not run keeps the reason it did not`() async throws {
        let url = folder()
        let store = directory(url)
        let jobs = BackgroundJobs(records: store, owner: "session-1")
        let job = try await jobs.start(tool: .shellRun, label: "curl x") {
            throw HostRefusedPresetError(message: "the host does not recognise this command as a preset")
        }
        _ = await jobs.waitFor(job.id, seconds: 5, cancelled: { false })
        let record = try store.read(id: job.id)
        #expect(record?.status == .failed)
        #expect(record?.failureReason?.contains("as a preset") == true)
    }

    @Test
    func `a job left running by a dead process is reported stopped, and written back`() async throws {
        let url = folder()
        let store = directory(url)
        try store.save(BackgroundJobRecord(id: "bg9", status: .running, owner: "session-2"))
        let jobs = BackgroundJobs(records: store, owner: "session-2")
        let stopped = await jobs.reconcileRecords()
        #expect(stopped.map(\.id) == ["bg9"])
        let written = try store.read(id: "bg9")
        #expect(written?.status == .stopped)
    }

    @Test
    func `a record naming no process and no session here is left alone`() async throws {
        let url = folder()
        let store = directory(url)
        try store.save(BackgroundJobRecord(id: "bg7", status: .running, owner: "another-session"))
        let jobs = BackgroundJobs(records: store, owner: "session-4")
        let stopped = await jobs.reconcileRecords()
        #expect(stopped.isEmpty)
        let untouched = try store.read(id: "bg7")
        #expect(untouched?.status == .running)
    }

    @Test
    func `a job of another session whose process is gone is called stopped`() async throws {
        let url = folder()
        let store = directory(url)
        try store.save(BackgroundJobRecord(id: "bg8", status: .running, owner: "elsewhere", pid: 999_999))
        let jobs = BackgroundJobs(records: store, owner: "session-5")
        let stopped = await jobs.reconcileRecords()
        #expect(stopped.map(\.id) == ["bg8"])
        let written = try store.read(id: "bg8")
        #expect(written?.status == .stopped)
    }

    @Test
    func `a job naming this process but not running here is called stopped`() async throws {
        let url = folder()
        let store = directory(url)
        try store.save(BackgroundJobRecord(id: "bg10", status: .running, owner: "elsewhere", pid: getpid()))
        let jobs = BackgroundJobs(records: store, owner: "session-6")
        let stopped = await jobs.reconcileRecords()
        #expect(stopped.map(\.id) == ["bg10"])
    }

    @Test
    func `a job whose process this one may not signal is left alone`() async throws {
        let url = folder()
        let store = directory(url)
        // pid 1 belongs to launchd: alive, and not this process's to signal.
        try store.save(BackgroundJobRecord(id: "bg11", status: .running, owner: "elsewhere", pid: 1))
        let jobs = BackgroundJobs(records: store, owner: "session-7")
        let stopped = await jobs.reconcileRecords()
        #expect(stopped.isEmpty)
    }

    @Test
    func `a job this process is running is not called stopped`() async throws {
        let url = folder()
        let store = directory(url)
        let jobs = BackgroundJobs(records: store, owner: "session-3")
        let job = try await jobs.start(tool: .shellRun, label: "slow") {
            try await Task.sleep(nanoseconds: 300_000_000)
            return RunCodeResponse(exitCode: 0, stdout: "", stderr: "")
        }
        let stopped = await jobs.reconcileRecords()
        #expect(stopped.isEmpty, "the job is alive in this process")
        _ = await jobs.waitFor(job.id, seconds: 5, cancelled: { false })
    }

    @Test
    func `without a folder no record is written and nothing fails`() async throws {
        let jobs = BackgroundJobs()
        let job = try await jobs.start(tool: .shellRun, label: "make") {
            RunCodeResponse(exitCode: 0, stdout: "", stderr: "")
        }
        _ = await jobs.waitFor(job.id, seconds: 5, cancelled: { false })
        let stopped = await jobs.reconcileRecords()
        #expect(stopped.isEmpty)
    }
}

@Suite("Background job records listing")
struct BackgroundJobRecordsListingTests {
    private func directory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("bg-list-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test
    func `the newest record comes first`() async throws {
        let store = BackgroundJobDirectory(directory: directory())
        try store.save(BackgroundJobRecord(
            id: "older",
            status: .done,
            started: Date(timeIntervalSince1970: 100),
        ))
        try store.save(BackgroundJobRecord(
            id: "newer",
            status: .stopped,
            started: Date(timeIntervalSince1970: 200),
        ))
        let jobs = BackgroundJobs(records: store, owner: "session-8")
        let listed = await jobs.listRecords(limit: 20)
        #expect(listed.map(\.id) == ["newer", "older"])
        #expect(listed.first?.status == .stopped)
    }

    @Test
    func `the limit is respected`() async throws {
        let store = BackgroundJobDirectory(directory: directory())
        for index in 0 ..< 5 {
            try store.save(BackgroundJobRecord(
                id: "job-\(index)",
                status: .done,
                started: Date(timeIntervalSince1970: TimeInterval(index)),
            ))
        }
        let jobs = BackgroundJobs(records: store, owner: "session-9")
        let listed = await jobs.listRecords(limit: 2)
        #expect(listed.count == 2)
        #expect(listed.map(\.id) == ["job-4", "job-3"])
    }

    @Test
    func `a session with no folder answers no records`() async {
        let jobs = BackgroundJobs()
        let listed = await jobs.listRecords(limit: 20)
        #expect(listed.isEmpty)
    }
}

@Suite("Background job notices")
struct BackgroundJobNoticeWiringTests {
    private func record(_ status: BackgroundJobRecord.Status, reason: String? = nil) -> BackgroundJobRecord {
        BackgroundJobRecord(id: "bg-\(status.rawValue)", status: status, failureReason: reason)
    }

    @Test
    func `a stopped or failed job is said out loud, a running or done one is not`() {
        let said = BackgroundJobNotice.notices(for: [
            record(.stopped),
            record(.running),
            record(.done),
            record(.failed, reason: "make: 2 errors"),
        ])
        #expect(said.count == 2)
        #expect(said[0].contains("dừng"))
        #expect(said[1].contains("thất bại"))
        #expect(said[1].contains("2 errors"))
    }

    @Test
    func `nothing to say gives no notice at all`() {
        #expect(BackgroundJobNotice.notices(for: [record(.done), record(.queued)]).isEmpty)
        #expect(BackgroundJobNotice.notices(for: []).isEmpty)
    }

    @Test
    func `a path in a reason is taken out before the user sees it`() {
        let said = BackgroundJobNotice.notices(for: [
            record(.failed, reason: "could not write /var/mobile/secret/thing.txt"),
        ])
        #expect(said.count == 1)
        #expect(!said[0].contains("/var/mobile"))
    }
}

@Suite("Background job identity")
struct BackgroundJobIdentityTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("bg-id-\(UUID().uuidString)", isDirectory: true)
    }

    @Test
    func `two sessions never share a job id, so neither writes over the other`() async throws {
        let one = BackgroundJobs(records: BackgroundJobDirectory(directory: folder()), owner: "session-a")
        let other = BackgroundJobs(records: BackgroundJobDirectory(directory: folder()), owner: "session-b")
        let first = try await one.start(tool: .shellRun, label: "x") {
            RunCodeResponse(exitCode: 0, stdout: "", stderr: "")
        }
        let second = try await other.start(tool: .shellRun, label: "x") {
            RunCodeResponse(exitCode: 0, stdout: "", stderr: "")
        }
        #expect(first.id != second.id)
        #expect(first.id.hasPrefix("bg1-"))
        #expect(second.id.hasPrefix("bg1-"))
        _ = await one.waitFor(first.id, seconds: 5, cancelled: { false })
        _ = await other.waitFor(second.id, seconds: 5, cancelled: { false })
    }

    @Test
    func `saving a record answers whether it reached the disk`() async throws {
        let store = BackgroundJobDirectory(directory: folder())
        let withFolder = BackgroundJobs(records: store, owner: "session-c")
        let kept = await withFolder.saveRecord(BackgroundJobRecord(id: "kept", status: .done, owner: "session-c"))
        #expect(kept)
        #expect(try store.read(id: "kept")?.status == .done)

        let withoutFolder = BackgroundJobs()
        let missed = await withoutFolder.saveRecord(BackgroundJobRecord(id: "missed", status: .done))
        #expect(!missed, "a session with no folder kept nothing")
    }
}

@Suite("Background job records after an update")
struct BackgroundJobUpdatedRecordTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("bg-old-\(UUID().uuidString)", isDirectory: true)
    }

    private var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    @Test
    func `a status this build does not know is read as running, so it gets reconciled`() throws {
        let json = #"{"id":"bg-old","status":"in_progress","owner":"older-build"}"#
        let record = try decoder.decode(BackgroundJobRecord.self, from: Data(json.utf8))
        #expect(record.status == .running)
    }

    @Test
    func `a record written before the status field existed reads as queued`() throws {
        let json = #"{"id":"bg-legacy"}"#
        let record = try decoder.decode(BackgroundJobRecord.self, from: Data(json.utf8))
        #expect(record.status == .queued)
    }

    @Test
    func `a live pid whose start time differs is not the job that was running`() async throws {
        let store = BackgroundJobDirectory(directory: folder())
        // pid 1 always exists; a start time that is not its own means the
        // number was reused, so the job it recorded is gone.
        try store.save(BackgroundJobRecord(
            id: "bg-reused",
            status: .running,
            owner: "elsewhere",
            pid: 1,
            pidStarted: 12_345,
        ))
        let jobs = BackgroundJobs(records: store, owner: "session-reused")
        let stopped = await jobs.reconcileRecords()
        #expect(stopped.map(\.id) == ["bg-reused"])
        let written = try store.read(id: "bg-reused")
        #expect(written?.status == .stopped)
    }
}
