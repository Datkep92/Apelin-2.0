// FORK-PERSONALISATION: IDE C6d — phuc hoi ban ghi viec treo sau khi khoi dong lai (owner, 2026-12-15)
@testable import ApelinAgent
import Foundation
import Testing

/// Reconciliation is pure: the liveness answer is injected, so a test says
/// which processes are alive and checks the records and notices that come
/// back without any disk, network or clock.
@Suite("Background job recovery")
struct BackgroundJobRecoveryTests {
    private func record(
        id: String,
        status: BackgroundJobRecord.Status,
        owner: String = "mobile",
    ) -> BackgroundJobRecord {
        BackgroundJobRecord(
            id: id,
            status: status,
            owner: owner,
            started: Date(timeIntervalSince1970: 1_800_000_000),
            evidence: BackgroundJobRecord.Evidence(commit: "abc123"),
        )
    }

    /// A job left running by a process that is gone moves to `.stopped`, is
    /// reported, and keeps every field except its status.
    @Test func `a running job whose process is gone is stopped and reported`() {
        let running = record(id: "gone", status: .running, owner: "build-1")
        let outcome = BackgroundJobRecovery.reconcile([running]) { _ in false }

        #expect(outcome.records.count == 1)
        #expect(outcome.records[0].status == .stopped, "stopped, not failed")
        #expect(outcome.records[0].id == "gone")
        #expect(outcome.records[0].owner == "build-1")
        #expect(outcome.records[0].started == running.started)
        #expect(outcome.records[0].evidence == running.evidence)
        #expect(outcome.records[0].finished == nil, "no finish date is invented")
        #expect(outcome.records[0].failureReason == nil)
        #expect(outcome.stopped == [outcome.records[0]])
    }

    /// A running job whose process is still alive is left alone and is not
    /// reported.
    @Test func `a running job whose process is alive is left alone`() {
        let running = record(id: "alive", status: .running)
        let outcome = BackgroundJobRecovery.reconcile([running]) { _ in true }

        #expect(outcome.records == [running])
        #expect(outcome.records[0].status == .running)
        #expect(outcome.stopped.isEmpty)
    }

    /// A job that already finished is kept as it was, whatever the injected
    /// liveness answer says, and is never reported.
    @Test func `a finished job is left alone and is not reported`() {
        let done = record(id: "done", status: .done)
        let failed = record(id: "failed", status: .failed)
        let outcome = BackgroundJobRecovery.reconcile([done, failed]) { _ in false }

        #expect(outcome.records == [done, failed])
        #expect(outcome.stopped.isEmpty)
    }

    /// With no records there is nothing to change and nothing to report; the
    /// liveness question is never asked.
    @Test func `an empty list changes nothing and reports nothing`() {
        let outcome = BackgroundJobRecovery.reconcile([]) { _ in
            Issue.record("liveness must not be asked for an empty list")
            return false
        }

        #expect(outcome.records.isEmpty)
        #expect(outcome.stopped.isEmpty)
    }

    /// Queued and already-stopped records pass through untouched too, and a
    /// mixed list keeps its order with only the dead running job reported.
    @Test func `other statuses pass through and a mixed list keeps its order`() {
        let queued = record(id: "q", status: .queued)
        let dead = record(id: "d", status: .running)
        let stopped = record(id: "s", status: .stopped)
        let alive = record(id: "a", status: .running)
        let outcome = BackgroundJobRecovery.reconcile([queued, dead, stopped, alive]) { record in
            record.id == "a"
        }

        let expectedDead = {
            var changed = dead
            changed.status = .stopped
            return changed
        }()
        #expect(outcome.records == [queued, expectedDead, stopped, alive])
        #expect(outcome.stopped == [expectedDead])
    }
}
