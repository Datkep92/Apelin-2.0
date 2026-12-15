// FORK-PERSONALISATION: IDE C5b — ke hoach mot viec: nguoi viet khac nguoi kiem (owner, 2026-12-15)

/// Why a work plan may not be started. A refusal never changes the plan or its
/// budget: the caller must resolve the cause itself.
enum WorkPlanRefusal: String, Equatable, Sendable {
    /// The writer and the reviewer are the same person.
    case samePerson
    /// The plan's budget has already been used up.
    case budgetExhausted
}

/// The outcome of asking whether a plan may start.
enum WorkPlanStartResult: Equatable, Sendable {
    case allowed
    case refused(WorkPlanRefusal)
}

/// A plan for one piece of work: who writes it, who reviews it, and the budget
/// the work must stay inside. It is a pure value — no disk, no network and no
/// clock — so the same plan always gives the same answer.
struct WorkPlan: Equatable, Sendable {
    let jobID: String
    let writer: String
    let reviewer: String
    let budget: WorkBudget

    init(jobID: String, writer: String, reviewer: String, budget: WorkBudget) {
        self.jobID = jobID
        self.writer = writer
        self.reviewer = reviewer
        self.budget = budget
    }

    /// Whether this plan may start, with the reason when it may not.
    ///
    /// The same-person rule is checked first: it is a property of the plan
    /// itself, independent of how much budget is left. Only when two distinct
    /// people are named does the budget decide.
    func canStart() -> WorkPlanStartResult {
        guard writer != reviewer else { return .refused(.samePerson) }
        guard !budget.isExhausted else { return .refused(.budgetExhausted) }
        return .allowed
    }
}
