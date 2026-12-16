// FORK-PERSONALISATION: IDE C5 — nối việc nhiều chuyên gia, bộ ráp việc và cầu kiểm chứng vào một chỗ (owner, 2026-12-16)
import Foundation

/// One job whose write and check roles go to two different experts: the roles
/// are chosen and run, what came back is turned into an independent
/// verification, and a durable record is assembled from it. This is the one
/// place the three pieces meet, so a caller cannot take the record without the
/// run that produced it.
enum ExpertJobRun {
    /// What the caller knows before the job starts. `files` are the files the
    /// check covered and `checksPassed` what the independent checks said; the
    /// run's own failure is added to that, never used to lift it.
    struct Request: Equatable, Sendable {
        var jobID: String
        var plan: WorkPlan
        var roster: ExpertRoster
        var budget: WorkBudget
        var files: [String]
        var checksPassed: Bool
        /// Proof the caller already holds; a record missing all three is not
        /// called done, whatever the roles answered.
        var evidence: ChangeEvidence

        init(
            jobID: String,
            plan: WorkPlan,
            roster: ExpertRoster,
            budget: WorkBudget,
            files: [String],
            checksPassed: Bool,
            evidence: ChangeEvidence = ChangeEvidence(),
        ) {
            self.jobID = jobID
            self.plan = plan
            self.roster = roster
            self.budget = budget
            self.files = files
            self.checksPassed = checksPassed
            self.evidence = evidence
        }
    }

    enum Result: Equatable, Sendable {
        /// No expert could fill the two roles; nothing ran and nothing was kept.
        case refused(MultiExpertJobRefusal)
        /// The roles ran but no record could be assembled; the reason says why.
        case notAssembled(JobAssemblyRefusal)
        /// The roles ran and a record was assembled from what came back.
        case recorded(AssembledJob, MultiExpertJobOutcome)

        /// The record, when one was made.
        var record: BackgroundJobRecord? {
            if case let .recorded(assembled, _) = self { return assembled.record }
            return nil
        }
    }

    /// Runs the two roles through the experts the roster picks, then records
    /// the job. A run that stopped on a failed role is a failed check, so it is
    /// never assembled into a record that reads as done; a run that had no
    /// proof behind it is left as missing evidence rather than promoted.
    static func run(
        _ request: Request,
        executor: @escaping (String) -> JobRoleOutcome,
    ) -> Result {
        let job = MultiExpertJob(
            roster: request.roster,
            plan: request.plan,
            budget: request.budget,
            executor: executor,
        )
        switch job.run() {
        case let .refused(refusal):
            return .refused(refusal)
        case let .ran(outcome):
            let checksPassed = request.checksPassed && outcome.run.isComplete
            var provisional = BackgroundJobRecord(
                id: request.jobID,
                status: checksPassed ? .done : .failed,
                started: Date(timeIntervalSince1970: 0),
                finished: Date(timeIntervalSince1970: 0),
                evidence: BackgroundJobRecord.Evidence(
                    commit: request.evidence.commit,
                    ciRun: request.evidence.ciRun,
                    version: request.evidence.version,
                ),
            )
            if case let .roleFailed(role, detail) = outcome.run.stopReason {
                provisional.failureReason = "\(role): \(detail)"
            }
            let verification = JobVerificationBridge.verify(
                record: provisional,
                files: request.files,
                checksPassed: checksPassed,
            )
            switch JobAssembly.assemble(
                jobID: request.jobID,
                plan: request.plan,
                roster: request.roster,
                verification: verification,
            ) {
            case let .refused(refusal):
                return .notAssembled(refusal)
            case let .assembled(assembled):
                // A role that failed says what went wrong; the verification
                // says what proof was missing. Both belong in the record, so a
                // reader is not left guessing which check spoke.
                var record = assembled.record
                if case let .roleFailed(role, detail) = outcome.run.stopReason {
                    record.failureReason = [record.failureReason, "role \(role) failed: \(detail)"]
                        .compactMap { $0 }
                        .joined(separator: "; ")
                }
                return .recorded(
                    AssembledJob(record: record, assignment: assembled.assignment),
                    outcome,
                )
            }
        }
    }

    /// Runs the job as `run` does, then decides it with the sealed cases: what
    /// the writer never saw is what makes it done.
    ///
    /// A job whose roles came back complete is still not done when a sealed
    /// case fails, or when nothing sealed is left to judge. Those two are kept
    /// apart: a failed case is a verdict about the work, an empty sealed set is
    /// not, so the decision is returned beside the run and the record stays
    /// failed in both. A sealed decision can only take a success away — it
    /// never turns a caller's failed check into a pass.
    static func runAndDecide(
        _ request: Request,
        executor: @escaping (String) -> JobRoleOutcome,
        sealed: SealedCases,
        check: (SealedCases.Case) -> Bool,
    ) -> (result: Result, decision: FinalDecision) {
        let decision = FinalCheck.run(sealed, check: check)
        let decided: Bool
        switch decision {
        case .passed: decided = true
        case .failed, .undecided: decided = false
        }
        var deciding = request
        deciding.checksPassed = request.checksPassed && decided
        return (run(deciding, executor: executor), decision)
    }
}

/// The actors one job really has in this app, as a roster: the session that
/// wrote the change, the project's own check that reviews it, and the person
/// who decides. Nothing here runs anything — it only names the three.
enum JobRoster {
    /// The check role is the project's own build or check, so the reviewer is
    /// always a different actor from the writer.
    static let checkCode = "project-check"
    /// The decide role belongs to the user, never to the model that wrote.
    static let decideCode = "user"

    static func roster(writer model: String) -> ExpertRoster {
        let code = model.isEmpty ? "agent" : model
        return ExpertRoster(experts: [
            Expert(code: code, roles: [.write], model: model),
            Expert(code: checkCode, roles: [.check], model: ""),
            Expert(code: decideCode, roles: [.decide], model: ""),
        ])
    }

    /// The plan for a job written by `model` and reviewed by the project's own
    /// check, inside `budget`.
    static func plan(jobID: String, writer model: String, budget: WorkBudget) -> WorkPlan {
        WorkPlan(
            jobID: jobID,
            writer: model.isEmpty ? "agent" : model,
            reviewer: checkCode,
            budget: budget,
        )
    }
}

/// What `apelin_job_run` answers with: the record it kept and why.
struct JobRunReport: Encodable, Equatable {
    var jobID: String
    /// False when no record could be made: the reason is in `refusal`.
    var ran: Bool
    var writer: String?
    var checker: String?
    var rolesRun: [String] = []
    var stopReason: String?
    var status: String?
    var failureReason: String?
    /// Whether the record was written where the session keeps its jobs.
    var keptRecord: Bool = false
    var refusal: String?
    /// Anything the caller should know that is not a refusal, such as who chose
    /// the writer and on what evidence.
    var note: String?

    init(jobID: String, result: ExpertJobRun.Result, keptRecord: Bool) {
        self.jobID = jobID
        switch result {
        case let .refused(refusal):
            ran = false
            switch refusal {
            case let .missingRoles(roles):
                self.refusal = "no expert can fill: " + roles.map(\.rawValue).joined(separator: ", ")
            case let .singleWriterAndChecker(code):
                self.refusal = "one expert alone can both write and check: \(code)"
            }
        case let .notAssembled(refusal):
            ran = false
            switch refusal {
            case let .planNotStartable(reason):
                self.refusal = "the plan may not start: \(reason.rawValue)"
            case let .rolesNotAssignable(reason):
                switch reason {
                case let .missingRoles(roles):
                    self.refusal = "no expert can fill: " + roles.map(\.rawValue).joined(separator: ", ")
                case let .singleWriterAndChecker(code):
                    self.refusal = "one expert alone can both write and check: \(code)"
                }
            }
        case let .recorded(assembled, outcome):
            ran = true
            writer = assembled.assignment.writer.code
            checker = assembled.assignment.checker.code
            rolesRun = outcome.run.rolesRun
            switch outcome.run.stopReason {
            case .completed:
                stopReason = "completed"
            case .budgetExhausted:
                stopReason = "budgetExhausted"
            case let .roleFailed(role, detail):
                stopReason = "roleFailed: \(role): \(detail)"
            }
            status = assembled.record.status.rawValue
            failureReason = assembled.record.failureReason
            self.keptRecord = keptRecord
        }
    }
}
