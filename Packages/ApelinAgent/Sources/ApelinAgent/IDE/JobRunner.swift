// FORK-PERSONALISATION: IDE C5g — bo chay mot viec: ke hoach, ngan sach, ket qua (owner, 2026-12-15)

/// What one executor attempt at a role came back with. A failure always carries
/// a short description so the run can say why it stopped.
enum JobRoleOutcome: Equatable, Sendable {
    case passed
    case failed(String)
}

/// Why a run stopped.
enum JobStopReason: Equatable, Sendable {
    /// Every required role ran and passed.
    case completed
    /// The budget would not grant another call, so the run stopped early.
    case budgetExhausted
    /// A role failed; its name and the executor's short description are kept.
    case roleFailed(role: String, detail: String)
}

/// Everything the caller needs after a run: what actually ran, what failed,
/// why it stopped, and the budget as it was left. It is a pure value — no disk,
/// no network and no clock.
struct JobRunResult: Equatable, Sendable {
    /// The roles handed to the executor, in the order they were attempted,
    /// including the one that failed.
    let rolesRun: [String]
    let stopReason: JobStopReason
    /// The budget after the run. Its limits are untouched and only the calls
    /// actually made were spent.
    let remainingBudget: WorkBudget

    /// The role that failed, when the run ended because of one.
    var failedRole: String? {
        if case let .roleFailed(role, _) = stopReason { return role }
        return nil
    }

    /// True only when every required role ran and passed.
    var isComplete: Bool {
        if case .completed = stopReason { return true }
        return false
    }
}

/// Runs one work plan's roles in order through an executor supplied by the
/// caller, keeping the work inside a fixed budget.
///
/// The runner is pure: the executor is its only effect and the budget is its
/// only state. It spends one call per attempted role, asks the budget before
/// every call, and stops at the first refusal or failure. It never raises a
/// limit, never retries and never reads a clock — elapsed time, if any, is
/// already in the budget the caller passed in.
struct JobRunner {
    let plan: WorkPlan
    let budget: WorkBudget
    /// Ordered role names handed to the executor. By default these are the
    /// plan's writer and then its reviewer.
    let roles: [String]
    private let executor: (String) -> JobRoleOutcome

    init(
        plan: WorkPlan,
        budget: WorkBudget,
        executor: @escaping (String) -> JobRoleOutcome
    ) {
        self.plan = plan
        self.budget = budget
        roles = [plan.writer, plan.reviewer]
        self.executor = executor
    }

    init(
        plan: WorkPlan,
        budget: WorkBudget,
        roles: [String],
        executor: @escaping (String) -> JobRoleOutcome
    ) {
        self.plan = plan
        self.budget = budget
        self.roles = roles
        self.executor = executor
    }

    /// Runs the roles in order and returns what happened.
    func run() -> JobRunResult {
        var budget = self.budget
        var rolesRun: [String] = []

        for role in roles {
            guard budget.canCall else {
                return JobRunResult(
                    rolesRun: rolesRun,
                    stopReason: .budgetExhausted,
                    remainingBudget: budget,
                )
            }
            guard case .allowed = budget.spendCall() else {
                return JobRunResult(
                    rolesRun: rolesRun,
                    stopReason: .budgetExhausted,
                    remainingBudget: budget,
                )
            }

            rolesRun.append(role)
            switch executor(role) {
            case .passed:
                continue
            case let .failed(detail):
                return JobRunResult(
                    rolesRun: rolesRun,
                    stopReason: .roleFailed(role: role, detail: detail),
                    remainingBudget: budget,
                )
            }
        }

        return JobRunResult(
            rolesRun: rolesRun,
            stopReason: .completed,
            remainingBudget: budget,
        )
    }
}
