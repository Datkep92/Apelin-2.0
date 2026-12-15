// FORK-PERSONALISATION: IDE C5c — chon model theo bang chung (owner, 2026-12-15)

/// One candidate model and the evidence the caller gathered about it. This is a
/// pure value: no provider, network, clock or disk. Everything the choice needs
/// is fed in by the caller, so the same candidates always give the same answer.
struct ModelCandidate: Equatable, Sendable {
    let name: String
    /// Whether this model answered successfully in its most recent attempt.
    let answeredMostRecently: Bool
    /// Number of consecutive failed attempts. Negative counts are clamped to 0.
    let consecutiveFailures: Int

    init(name: String, answeredMostRecently: Bool, consecutiveFailures: Int) {
        self.name = name
        self.answeredMostRecently = answeredMostRecently
        self.consecutiveFailures = max(0, consecutiveFailures)
    }
}

/// Why no candidate could be chosen.
enum ModelChoiceRefusal: String, Equatable, Sendable {
    case emptyList
    case allEliminated
}

/// A structured explanation attached to every outcome, chosen or not.
enum ModelChoiceReason: Equatable, Sendable {
    case noCandidates
    case failuresAtOrAboveThreshold
    case neverFailed
    case bestAmongEligible
}

/// The result of a model choice. A name is only ever taken from the candidates
/// passed in; a failure to choose is a value with a reason, never a thrown error.
enum ModelChoice: Equatable, Sendable {
    case chosen(name: String, reason: ModelChoiceReason)
    case notChosen(refusal: ModelChoiceRefusal, reason: ModelChoiceReason)

    /// A streak of this many consecutive failures or more rules a model out.
    static let failureThreshold = 2

    /// Pick the best usable candidate from the given list, with a reason.
    ///
    /// A model is usable while its failure streak is below `failureThreshold`.
    /// Among usable models, one that has never failed wins; ties are broken by
    /// which model answered most recently, then by input order, so the result
    /// is deterministic and always a model from the input list.
    static func choose(_ candidates: [ModelCandidate]) -> ModelChoice {
        guard !candidates.isEmpty else {
            return .notChosen(refusal: .emptyList, reason: .noCandidates)
        }

        let eligible = candidates.filter { $0.consecutiveFailures < failureThreshold }
        guard !eligible.isEmpty else {
            return .notChosen(refusal: .allEliminated, reason: .failuresAtOrAboveThreshold)
        }

        func isBetter(_ a: ModelCandidate, than b: ModelCandidate) -> Bool {
            if a.consecutiveFailures != b.consecutiveFailures {
                return a.consecutiveFailures < b.consecutiveFailures
            }
            if a.answeredMostRecently != b.answeredMostRecently {
                return a.answeredMostRecently
            }
            return false
        }

        var best = eligible[0]
        for candidate in eligible.dropFirst() where isBetter(candidate, than: best) {
            best = candidate
        }

        let reason: ModelChoiceReason = best.consecutiveFailures == 0
            ? .neverFailed
            : .bestAmongEligible
        return .chosen(name: best.name, reason: reason)
    }
}
