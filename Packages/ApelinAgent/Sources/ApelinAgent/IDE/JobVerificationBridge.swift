// FORK-PERSONALISATION: IDE C6d — cau noi ban ghi viec voi kiem chung (owner, 2026-12-15)
import Foundation

/// Turns the proof carried by a durable background-job record into the same
/// independent conclusion `ChangeVerification` reaches for any other change.
///
/// This is a pure bridge: it reads no disk and calls no network. Every field
/// comes from the record and the arguments the caller already has. The record's
/// own failed status is a known error and is never allowed to read as a pass,
/// even when its evidence is complete.
enum JobVerificationBridge {
    /// - Parameters:
    ///   - record: the durable job record whose evidence is to be used.
    ///   - files: the changed files the check covered.
    ///   - checksPassed: whether the independent checks succeeded.
    /// - Returns: a verification built solely from those inputs.
    static func verify(
        record: BackgroundJobRecord,
        files: [String],
        checksPassed: Bool,
    ) -> ChangeVerification {
        let evidence = ChangeEvidence(
            commit: record.evidence.commit,
            ciRun: record.evidence.ciRun,
            version: record.evidence.version,
        )

        var result = ChangeVerification.verify(
            files: files,
            evidence: evidence,
            checksPassed: checksPassed,
        )

        if record.status == .failed, result.conclusion != .failed {
            result.conclusion = .failed
            result.reasons.append("recorded job status is failed")
        }

        return result
    }
}
