// FORK-PERSONALISATION: IDE C6a — bài kiểm sổ việc giữ qua khởi động lại (owner, 2026-12-15)
@testable import ApelinAgent
import Foundation
import Testing

@Suite("Remote job store")
struct RemoteJobStoreTests {
    private func directory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("remote-jobs-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func entry(
        id: String = "job-1",
        phase: RemoteJobEntry.Phase = .sent,
        exitCode: Int? = nil,
        logPath: String? = "/tmp/job.log",
    ) -> RemoteJobEntry {
        RemoteJobEntry(
            id: id,
            project: "Apelin",
            revision: "abc1234",
            inputDigest: "digest-1",
            phase: phase,
            exitCode: exitCode,
            logPath: logPath,
        )
    }

    @Test
    func `an entry written comes back the same`() throws {
        let store = RemoteJobStore(directory: directory())
        try store.write([entry(), entry(id: "job-2", phase: .running)])
        let loaded = try store.read()
        #expect(loaded.entries.count == 2)
        #expect(loaded.entries.first?.id == "job-1")
        #expect(loaded.entries.last?.phase == .running)
        #expect(loaded.unreadable == 0)
    }

    @Test
    func `no file yet reads as no jobs, not as a failure`() throws {
        let loaded = try RemoteJobStore(directory: directory()).read()
        #expect(loaded.isEmpty)
        #expect(loaded.unreadable == 0)
    }

    @Test
    func `upserting the same id replaces it instead of adding a second`() throws {
        let store = RemoteJobStore(directory: directory())
        try store.upsert(entry())
        let loaded = try store.upsert(entry(phase: .finished, exitCode: 0))
        #expect(loaded.entries.count == 1)
        #expect(loaded.entries.first?.phase == .finished)
    }

    @Test
    func `a phase this build does not know reads as unknown, never as finished`() throws {
        let store = RemoteJobStore(directory: directory())
        let json = """
        [{"id":"job-9","project":"Apelin","revision":"abc1234","inputDigest":"d","phase":"paused-elsewhere"}]
        """
        try Data(json.utf8).write(to: store.url)
        let loaded = try store.read()
        #expect(loaded.entries.count == 1)
        #expect(loaded.entries.first?.phase == .unknown)
        #expect(loaded.unreadable == 0)
    }

    @Test
    func `an entry of the wrong shape is counted, and the good ones survive`() throws {
        let store = RemoteJobStore(directory: directory())
        let json = """
        [{"id":"job-1","project":"Apelin","revision":"abc1234","inputDigest":"d","phase":"finished"},
         {"nonsense":true}]
        """
        try Data(json.utf8).write(to: store.url)
        let loaded = try store.read()
        #expect(loaded.entries.count == 1)
        #expect(loaded.unreadable == 1)
    }

    @Test
    func `after a restart a job that was sent or running is unknown, not a success`() {
        let recovered = RemoteJobsRecovery.afterRestart([
            entry(id: "a", phase: .sent),
            entry(id: "b", phase: .running),
        ])
        #expect(recovered.map(\.phase) == [.unknown, .unknown])
    }

    @Test
    func `after a restart a finished job keeps its exit code and log`() {
        let recovered = RemoteJobsRecovery.afterRestart([
            entry(id: "a", phase: .finished, exitCode: 0),
        ])
        #expect(recovered.first?.phase == .finished)
        #expect(recovered.first?.exitCode == 0)
        #expect(recovered.first?.logPath == "/tmp/job.log")
    }

    @Test
    func `a job recovered as unknown is only reconciled, never replayed on its own`() {
        let recovered = RemoteJobsRecovery.afterRestart([entry(phase: .running)]).first
        guard let recovered else {
            Issue.record("nothing came back")
            return
        }
        guard case .reconcileOnly = RemoteJobLedger.decide(recovered, readOnly: false) else {
            Issue.record("expected reconcileOnly")
            return
        }
    }
}
