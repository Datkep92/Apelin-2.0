// FORK-PERSONALISATION: IDE C4b — chinh sach tu sua co gioi han (owner, 2026-12-15)

/// Why the repair policy refuses another attempt. A refusal never raises a
/// limit or grows the budget: the work stops instead.
enum RepairStopReason: String, Equatable, Sendable {
    case retriesExhausted
    case budgetExhausted
}

/// The answer to "should I try to repair again?". When allowed, `attempt` is
/// the one-based number of the attempt being made now.
enum RepairDecision: Equatable, Sendable {
    case repair(attempt: Int)
    case stop(RepairStopReason)
}

/// A pure policy deciding whether another repair attempt is allowed. It takes
/// the number of attempts already made and a work budget; the budget's retry
/// limit is the ceiling. No disk, no network and no clock — the same inputs
/// always give the same answer, and nothing here raises a limit or grows the
/// budget.
struct RepairPolicy: Equatable, Sendable {
    let attemptsAlready: Int
    let budget: WorkBudget

    init(attemptsAlready: Int, budget: WorkBudget) {
        self.attemptsAlready = max(0, attemptsAlready)
        self.budget = budget
    }

    /// Decide whether to repair again. The retry limit is checked before the
    /// budget, so a policy at its retry ceiling reports the retry reason even
    /// when the budget is exhausted too.
    func decide() -> RepairDecision {
        guard attemptsAlready < budget.retryLimit else {
            return .stop(.retriesExhausted)
        }
        guard !budget.isExhausted else {
            return .stop(.budgetExhausted)
        }
        return .repair(attempt: attemptsAlready + 1)
    }
}
