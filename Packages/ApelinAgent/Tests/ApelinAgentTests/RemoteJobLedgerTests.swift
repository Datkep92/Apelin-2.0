// FORK-PERSONALISATION: IDE C6a — bài kiểm sổ việc từ xa (owner, 2026-12-15)
@testable import ApelinAgent
import Foundation
import Testing

@Suite("Remote job ledger")
struct RemoteJobLedgerTests {
    private func entry(
        phase: RemoteJobEntry.Phase = .sent,
        exitCode: Int? = nil,
        logPath: String? = "/tmp/job.log",
        revision: String = "abc1234",
        inputDigest: String = "digest-1",
    ) -> RemoteJobEntry {
        RemoteJobEntry(
            id: "job-1",
            project: "Apelin",
            revision: revision,
            inputDigest: inputDigest,
            phase: phase,
            exitCode: exitCode,
            logPath: logPath,
        )
    }

    @Test
    func `a finished read-only job with a zero exit code and a log succeeded`() {
        let result = RemoteJobLedger.decide(entry(phase: .finished, exitCode: 0), readOnly: true)
        #expect(result == .succeeded)
    }

    @Test
    func `a finished job with a zero exit code but no log is not a success`() {
        let result = RemoteJobLedger.decide(
            entry(phase: .finished, exitCode: 0, logPath: "  "),
            readOnly: true,
        )
        guard case .reconcileOnly = result else {
            Issue.record("expected reconcileOnly, got \(result)")
            return
        }
    }

    @Test
    func `a finished job without an exit code is not a success`() {
        let result = RemoteJobLedger.decide(entry(phase: .finished), readOnly: true)
        guard case .reconcileOnly = result else {
            Issue.record("expected reconcileOnly, got \(result)")
            return
        }
    }

    @Test
    func `a non-zero exit code is a failure carrying the code`() {
        #expect(RemoteJobLedger.decide(entry(phase: .finished, exitCode: 2), readOnly: false) == .failed(exitCode: 2))
    }

    @Test
    func `a read-only job cut off mid-run may be replayed after asking`() {
        let result = RemoteJobLedger.decide(entry(phase: .running), readOnly: true)
        guard case .askBeforeReplaying = result else {
            Issue.record("expected askBeforeReplaying, got \(result)")
            return
        }
    }

    @Test
    func `a job that may change the far end is only reconciled once cut off`() {
        #expect(isReconcileOnly(RemoteJobLedger.decide(entry(phase: .running), readOnly: false)))
        #expect(isReconcileOnly(RemoteJobLedger.decide(entry(phase: .unknown), readOnly: false)))
        #expect(isReconcileOnly(RemoteJobLedger.decide(entry(phase: .sent), readOnly: false)))
    }

    @Test
    func `a record without a revision or digest is only reconciled`() {
        #expect(isReconcileOnly(RemoteJobLedger.decide(entry(phase: .running, revision: ""), readOnly: true)))
        #expect(isReconcileOnly(RemoteJobLedger.decide(entry(phase: .running, inputDigest: " "), readOnly: true)))
    }

    @Test
    func `an answer from another run or tree is refused`() {
        let job = entry()
        #expect(RemoteJobLedger.accepts(id: "job-1", revision: "abc1234", inputDigest: "digest-1", for: job))
        #expect(!RemoteJobLedger.accepts(id: "job-2", revision: "abc1234", inputDigest: "digest-1", for: job))
        #expect(!RemoteJobLedger.accepts(id: "job-1", revision: "deadbee", inputDigest: "digest-1", for: job))
        #expect(!RemoteJobLedger.accepts(id: "job-1", revision: "abc1234", inputDigest: "digest-2", for: job))
        #expect(!RemoteJobLedger.accepts(id: "job-1", revision: "", inputDigest: "digest-1", for: job))
    }

    @Test
    func `a record written by an older build still decodes`() {
        let json = """
        {"id":"job-9","project":"Apelin","revision":"abc1234","inputDigest":"digest-1","phase":"running"}
        """
        let decoded = try? JSONDecoder().decode(RemoteJobEntry.self, from: Data(json.utf8))
        #expect(decoded?.phase == .running)
        #expect(decoded?.exitCode == nil)
    }

    private func isReconcileOnly(_ decision: RemoteJobDecision) -> Bool {
        if case .reconcileOnly = decision { return true }
        return false
    }
}
