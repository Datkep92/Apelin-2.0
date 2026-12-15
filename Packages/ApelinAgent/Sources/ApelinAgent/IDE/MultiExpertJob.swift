// FORK-PERSONALISATION: IDE C5i — mot viec nhieu chuyen gia: chon vai roi chay (owner, 2026-12-15)

/// Why a multi-expert job cannot be set up, before any role is run. A refusal
/// changes nothing: the caller must add experts itself.
enum MultiExpertJobRefusal: Equatable, Sendable {
    /// No expert can fill one of the two split roles. Every missing role is
    /// named in `ExpertRole.allCases` order.
    case missingRoles([ExpertRole])
    /// Only one expert can both write and check, so the two roles cannot go to
    /// different people. `code` names that expert.
    case singleWriterAndChecker(code: String)
}

/// What a job produced once its two roles were chosen and handed to the runner.
struct MultiExpertJobOutcome: Equatable, Sendable {
    /// The expert chosen for the write role.
    let writer: Expert
    /// The expert chosen for the check role; always a different expert.
    let checker: Expert
    /// The result the runner came back with.
    let run: JobRunResult
    /// A record for the last role that actually ran, or nil when none ran. Its
    /// `role` is `write` or `check` and its `expert` is whoever filled it.
    let dispatch: ExpertDispatchRecord?
}

/// Either a setup refusal or a completed attempt at the work.
enum MultiExpertJobResult: Equatable, Sendable {
    case refused(MultiExpertJobRefusal)
    case ran(MultiExpertJobOutcome)

    /// The refusal, when no role was run.
    var refusal: MultiExpertJobRefusal? {
        if case let .refused(refusal) = self { return refusal }
        return nil
    }

    /// The outcome, when the two roles were chosen and the runner was used.
    var outcome: MultiExpertJobOutcome? {
        if case let .ran(outcome) = self { return outcome }
        return nil
    }
}

/// Picks a different writer and checker from a roster, then runs the plan's
/// work through a `JobRunner` built around a caller-supplied executor.
///
/// The runner is pure: its only effect is the executor and its only state is
/// the budget. The plan supplies the job identity; the two role names the
/// executor sees are the chosen experts' codes, never the plan's own names.
/// The budget passed in is authoritative, and the runner keeps its rules: a
/// spent budget or a failed role stops the run before the next role. Nothing
/// reads a disk, calls a network or reads a clock.
struct MultiExpertJob {
    let roster: ExpertRoster
    let plan: WorkPlan
    let budget: WorkBudget
    private let executor: (String) -> JobRoleOutcome

    init(
        roster: ExpertRoster,
        plan: WorkPlan,
        budget: WorkBudget,
        executor: @escaping (String) -> JobRoleOutcome
    ) {
        self.roster = roster
        self.plan = plan
        self.budget = budget
        self.executor = executor
    }

    /// Chooses two different experts, or refuses and names what is missing.
    /// When it runs, the executor is handed the writer's code and then the
    /// checker's code through the runner.
    func run() -> MultiExpertJobResult {
        let writers = roster.experts.filter { $0.roles.contains(.write) }
        let checkers = roster.experts.filter { $0.roles.contains(.check) }

        var missing: [ExpertRole] = []
        if writers.isEmpty { missing.append(.write) }
        if checkers.isEmpty { missing.append(.check) }
        if !missing.isEmpty { return .refused(.missingRoles(missing)) }

        guard
            let writer = writers.first(where: { candidate in
                checkers.contains { $0.code != candidate.code }
            }),
            let checker = checkers.first(where: { $0.code != writer.code })
        else {
            return .refused(.singleWriterAndChecker(code: writers.first?.code ?? ""))
        }

        let runnerPlan = WorkPlan(
            jobID: plan.jobID,
            writer: writer.code,
            reviewer: checker.code,
            budget: budget,
        )
        let runner = JobRunner(
            plan: runnerPlan,
            budget: budget,
            roles: [writer.code, checker.code],
            executor: executor,
        )
        let run = runner.run()

        return .ran(
            MultiExpertJobOutcome(
                writer: writer,
                checker: checker,
                run: run,
                dispatch: Self.dispatch(
                    for: run,
                    writer: writer,
                    checker: checker,
                    jobID: plan.jobID,
                ),
            ),
        )
    }

    /// The record names the last role that ran and the expert who filled it.
    /// A run that failed ends on the failing role, so the record carries the
    /// failure; every other run that reached a role passed that role.
    private static func dispatch(
        for run: JobRunResult,
        writer: Expert,
        checker: Expert,
        jobID: String
    ) -> ExpertDispatchRecord? {
        guard let lastRole = run.rolesRun.last else { return nil }

        let role: String
        let expert: String
        if lastRole == writer.code {
            role = ExpertRole.write.rawValue
            expert = writer.code
        } else if lastRole == checker.code {
            role = ExpertRole.check.rawValue
            expert = checker.code
        } else {
            return nil
        }

        let outcome: ExpertDispatchRecord.Outcome
        switch run.stopReason {
        case .roleFailed:
            outcome = .failed
        case .completed, .budgetExhausted:
            outcome = .passed
        }

        return ExpertDispatchRecord(task: jobID, role: role, expert: expert, outcome: outcome)
    }
}
