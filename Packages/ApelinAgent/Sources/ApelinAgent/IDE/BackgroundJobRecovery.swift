// FORK-PERSONALISATION: IDE C6d — phuc hoi ban ghi viec treo sau khi khoi dong lai (owner, 2026-12-15)
import Foundation

/// Reconciles the background-job records found at launch with the processes
/// that are still alive. It is pure: it reads no disk, makes no network call
/// and never looks at a real clock. The caller supplies the answer to "is
/// this job's process still alive", so nothing here checks a process itself.
enum BackgroundJobRecovery {
    /// What came back from reconciliation: every record, with the ones left
    /// running by a process that is gone moved to `.stopped`, and the jobs the
    /// user must be told about.
    struct Outcome: Equatable, Sendable {
        var records: [BackgroundJobRecord]
        var stopped: [BackgroundJobRecord]
    }

    /// Walks `records` in order. A `.running` record whose process is gone
    /// becomes `.stopped` (never `.failed`) and is reported; a process that is
    /// still alive leaves the record as it was. Every other status — `.done`,
    /// `.failed`, `.queued`, `.stopped` — is passed through untouched and is
    /// never reported. No field other than `status` is changed, so no finish
    /// date is invented.
    static func reconcile(
        _ records: [BackgroundJobRecord],
        isProcessAlive: (BackgroundJobRecord) -> Bool,
    ) -> Outcome {
        var adjusted: [BackgroundJobRecord] = []
        var stopped: [BackgroundJobRecord] = []
        adjusted.reserveCapacity(records.count)
        for record in records {
            if record.status == .running, !isProcessAlive(record) {
                var changed = record
                changed.status = .stopped
                adjusted.append(changed)
                stopped.append(changed)
            } else {
                adjusted.append(record)
            }
        }
        return Outcome(records: adjusted, stopped: stopped)
    }
}
