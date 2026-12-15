// FORK-PERSONALISATION: IDE C7a — lap rap mot viec tu ke hoach, chuyen gia va kiem chung (owner, 2026-12-15)
import Foundation

/// Why a job could not be assembled. A refusal produces no record at all: the
/// caller must fix the plan or the roster itself before asking again.
///
/// A failed or under-evidenced verification is not a refusal — it still
/// produces a record, with `failed` status and the reason kept in that record.
enum JobAssemblyRefusal: Equatable, Sendable {
    /// The plan may not start: the writer and the reviewer are one person, or
    /// the budget is spent. The wrapped reason says which rule fired.
    case planNotStartable(WorkPlanRefusal)
    /// The roster cannot fill one or more of the job's roles. The wrapped
    /// reason names the roles or the expert that blocks the split.
    case rolesNotAssignable(ExpertRosterRefusal)
}

/// A finished job record together with the people chosen for its roles.
///
/// `BackgroundJobRecord` has no field for roles, so the assignment is kept
/// beside it: the expert codes in `assignment` say who writes, who checks and
/// who decides, while `record` carries the id, status, evidence and failure
/// reason of the job itself.
struct AssembledJob: Equatable, Sendable {
    let record: BackgroundJobRecord
    let assignment: RoleAssignment
}

/// The outcome of assembling one job: either a whole job or a reason why none
/// could be made.
enum JobAssemblyResult: Equatable, Sendable {
    case assembled(AssembledJob)
    case refused(JobAssemblyRefusal)
}

/// Builds one durable job record from a plan, a roster and an independent
/// verification.
///
/// This is a pure value operation: it reads no disk, calls no network and
/// reads no clock, so the same four inputs always give the same result. The
/// record's `started` is therefore a fixed epoch rather than `Date()`.
enum JobAssembly {
    private static let started = Date(timeIntervalSince1970: 0)

    /// Assembles the job, or says why it cannot be assembled.
    ///
    /// - Parameters:
    ///   - jobID: the id the resulting record must carry.
    ///   - plan: the work plan; it must be allowed to start.
    ///   - roster: the experts to fill the write, check and decide roles.
    ///   - verification: the independent conclusion about the change.
    /// - Returns: `.refused` when the plan may not start or the roles cannot be
    ///   filled; otherwise `.assembled`, whose record is `done` for a passing
    ///   verification and `failed` for both a known failure and missing proof.
    static func assemble(
        jobID: String,
        plan: WorkPlan,
        roster: ExpertRoster,
        verification: ChangeVerification,
    ) -> JobAssemblyResult {
        switch plan.canStart() {
        case .refused(let reason):
            return .refused(.planNotStartable(reason))
        case .allowed:
            break
        }

        let assignment: RoleAssignment
        switch roster.assign() {
        case .refused(let reason):
            return .refused(.rolesNotAssignable(reason))
        case .assigned(let chosen):
            assignment = chosen
        }

        // Agreements are not evidence and never reach the record; only the
        // three proof fields survive, exactly as ChangeVerification used them.
        let evidence = BackgroundJobRecord.Evidence(
            commit: verification.evidenceUsed.commit,
            ciRun: verification.evidenceUsed.ciRun,
            version: verification.evidenceUsed.version,
        )

        let status: BackgroundJobRecord.Status
        let failureReason: String?
        switch verification.conclusion {
        case .passed:
            status = .done
            failureReason = nil
        case .failed:
            status = .failed
            failureReason = reason("verification failed", for: verification)
        case .insufficientEvidence:
            status = .failed
            failureReason = reason("insufficient evidence", for: verification)
        }

        let record = BackgroundJobRecord(
            id: jobID,
            status: status,
            owner: assignment.writer.code,
            started: started,
            evidence: evidence,
            failureReason: failureReason,
        )
        return .assembled(AssembledJob(record: record, assignment: assignment))
    }

    /// The fixed lead-in plus the verification's own reasons, in their order.
    /// The two conclusions keep different leads so a reader can tell a known
    /// failure from a lack of proof even though both carry `failed` status.
    private static func reason(
        _ lead: String,
        for verification: ChangeVerification,
    ) -> String {
        let detail = verification.reasons.joined(separator: "; ")
        return detail.isEmpty ? lead : "\(lead): \(detail)"
    }
}
