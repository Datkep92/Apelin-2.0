// FORK-PERSONALISATION: IDE C5a — ngan sach cho mot viec (owner, 2026-12-15)

/// Why a request to spend more of a work budget was refused. A refusal never
/// changes the limits: the caller must stop or scale the work down itself.
enum WorkBudgetRefusal: String, Equatable, Sendable {
    case callsExhausted
    case retriesExhausted
    case timeExhausted
}

/// The outcome of asking the budget for one call or one retry.
enum WorkBudgetSpendResult: Equatable, Sendable {
    case allowed
    case refused(WorkBudgetRefusal)
}

/// A counter that keeps one piece of work inside a fixed allowance. It is a
/// pure value: no disk, no network and no clock. Time is fed in from outside
/// through `advance(seconds:)`, so the same inputs always give the same answer.
///
/// The three limits are immutable. Once a limit is reached the matching
/// request is refused with a reason and the allowance is never raised on its
/// own — the work stops instead of quietly growing its budget.
struct WorkBudget: Equatable, Sendable {
    let callLimit: Int
    let retryLimit: Int
    let secondLimit: Int

    private(set) var callsUsed: Int
    private(set) var retriesUsed: Int
    private(set) var secondsElapsed: Int

    init(callLimit: Int, retryLimit: Int, secondLimit: Int) {
        self.callLimit = max(0, callLimit)
        self.retryLimit = max(0, retryLimit)
        self.secondLimit = max(0, secondLimit)
        callsUsed = 0
        retriesUsed = 0
        secondsElapsed = 0
    }

    /// A call is allowed only while calls and time both remain.
    var canCall: Bool {
        callsUsed < callLimit && secondsElapsed < secondLimit
    }

    /// A retry is allowed only while retries and time both remain.
    var canRetry: Bool {
        retriesUsed < retryLimit && secondsElapsed < secondLimit
    }

    /// Whether work may begin at all: starting needs room for a call and time
    /// left. A retry limit already reached never stops a job from starting —
    /// work that asks for no retry may still run once.
    var canStart: Bool {
        callsUsed < callLimit && secondsElapsed < secondLimit
    }

    /// True once any of the three limits has been reached. At that point the
    /// work is over: no further call or retry will be granted.
    var isExhausted: Bool {
        secondsElapsed >= secondLimit
            || callsUsed >= callLimit
            || retriesUsed >= retryLimit
    }

    /// Spend one call. Returns `.allowed` and counts it when there is room;
    /// otherwise returns the reason and leaves the counters untouched.
    @discardableResult
    mutating func spendCall() -> WorkBudgetSpendResult {
        // The dimension's own limit is checked first: a budget with no calls
        // left must say "calls", not "time", even when both are at zero.
        guard callsUsed < callLimit else { return .refused(.callsExhausted) }
        guard secondsElapsed < secondLimit else { return .refused(.timeExhausted) }
        callsUsed += 1
        return .allowed
    }

    /// Spend one retry, with the same refusal rules as `spendCall()`.
    @discardableResult
    mutating func spendRetry() -> WorkBudgetSpendResult {
        guard retriesUsed < retryLimit else { return .refused(.retriesExhausted) }
        guard secondsElapsed < secondLimit else { return .refused(.timeExhausted) }
        retriesUsed += 1
        return .allowed
    }

    /// Record time supplied by the caller. Negative values are ignored. This
    /// only measures elapsed time; it never changes a limit.
    mutating func advance(seconds: Int) {
        guard seconds > 0 else { return }
        secondsElapsed += seconds
    }
}
