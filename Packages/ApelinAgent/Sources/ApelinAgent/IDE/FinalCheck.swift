// FORK-PERSONALISATION: IDE C4d — lượt kiểm cuối quyết định bằng ca niêm phong (owner, 2026-12-16)
import Foundation

/// What the sealed cases said when the final check ran.
///
/// A run is only done when this says `passed`: the development checks a writer
/// may run while repairing prove nothing about a case it never saw.
enum FinalDecision: Equatable, Sendable {
    /// Every sealed case ran, and every one passed.
    case passed(checked: Int)
    /// At least one sealed case failed. The names are the ones that failed, so
    /// a report can say which, without saying what the case held.
    case failed(checked: Int, failed: [String])
    /// Nothing could be decided: no sealed case is left, so no case may judge.
    /// The run is not done, whatever the development checks said.
    case undecided(SealedCases.Refusal)
}

/// The last check a job passes before it is called done: it runs the sealed
/// cases, and only those. Development checks are not consulted here — either
/// the cases the writer never saw pass, or the run is not done.
///
/// No disk, no clock, no network: the same set and the same answers always
/// give the same decision.
enum FinalCheck {
    /// Runs every sealed case the set still holds, in its order — all of them,
    /// not up to the first failure, so a caller learns every case that failed.
    /// A case whose check has no answer is failed with its name, never passed
    /// by default.
    static func run(
        _ cases: SealedCases,
        check: (SealedCases.Case) -> Bool,
    ) -> FinalDecision {
        guard cases.canDecide else { return .undecided(.noSealedCase) }
        var checked = 0
        var failed: [String] = []
        for sealed in cases.sealed {
            checked += 1
            if !check(sealed) {
                failed.append(sealed.id)
            }
        }
        return failed.isEmpty ? .passed(checked: checked) : .failed(checked: checked, failed: failed)
    }

    /// What a run that did not pass may do next: repair again while the budget
    /// allows, or stop with the reason. A decision that passed needs no repair,
    /// so nothing is answered — nil is "nothing to do", not a refusal.
    ///
    /// The policy counts rounds, not which kind of check spoke: a sealed case
    /// that failed and a development check that failed both take one round.
    static func repairDecision(
        for decision: FinalDecision,
        attemptsAlready: Int,
        budget: WorkBudget,
    ) -> RepairDecision? {
        switch decision {
        case .passed:
            return nil
        case .failed, .undecided:
            return RepairPolicy(attemptsAlready: attemptsAlready, budget: budget).decide()
        }
    }
}
