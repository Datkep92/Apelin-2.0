@testable import ApelinAgent
import Testing

@Suite("Model choice")
struct ModelChoiceTests {
    @Test
    func `one healthy model is chosen`() {
        let result = ModelChoice.choose([
            ModelCandidate(name: "good", answeredMostRecently: true, consecutiveFailures: 0),
        ])
        #expect(result == .chosen(name: "good", reason: .neverFailed))
    }

    @Test
    func `a model with two consecutive failures is eliminated in favour of a usable one`() {
        let result = ModelChoice.choose([
            ModelCandidate(name: "broken", answeredMostRecently: false, consecutiveFailures: 2),
            ModelCandidate(name: "healthy", answeredMostRecently: true, consecutiveFailures: 0),
        ])
        #expect(result == .chosen(name: "healthy", reason: .neverFailed))
    }

    @Test
    func `all models eliminated returns not chosen with a reason instead of throwing`() {
        let result = ModelChoice.choose([
            ModelCandidate(name: "a", answeredMostRecently: true, consecutiveFailures: 2),
            ModelCandidate(name: "b", answeredMostRecently: false, consecutiveFailures: 3),
        ])
        #expect(result == .notChosen(refusal: .allEliminated, reason: .failuresAtOrAboveThreshold))
    }

    @Test
    func `an empty list returns not chosen with a reason`() {
        #expect(
            ModelChoice.choose([])
                == .notChosen(refusal: .emptyList, reason: .noCandidates)
        )
    }

    @Test
    func `a never-failed model is preferred over one with a single failure`() {
        let result = ModelChoice.choose([
            ModelCandidate(name: "one-failure", answeredMostRecently: true, consecutiveFailures: 1),
            ModelCandidate(name: "never-failed", answeredMostRecently: false, consecutiveFailures: 0),
        ])
        #expect(result == .chosen(name: "never-failed", reason: .neverFailed))
    }

    @Test
    func `a single-failure model can still be chosen as best among eligible`() {
        let result = ModelChoice.choose([
            ModelCandidate(name: "one-failure", answeredMostRecently: true, consecutiveFailures: 1),
            ModelCandidate(name: "two-failures", answeredMostRecently: true, consecutiveFailures: 2),
        ])
        #expect(result == .chosen(name: "one-failure", reason: .bestAmongEligible))
    }

    @Test
    func `recent answer breaks ties and input order breaks the remaining tie`() {
        let byRecency = ModelChoice.choose([
            ModelCandidate(name: "silent", answeredMostRecently: false, consecutiveFailures: 0),
            ModelCandidate(name: "answered", answeredMostRecently: true, consecutiveFailures: 0),
        ])
        #expect(byRecency == .chosen(name: "answered", reason: .neverFailed))

        let byOrder = ModelChoice.choose([
            ModelCandidate(name: "first", answeredMostRecently: false, consecutiveFailures: 0),
            ModelCandidate(name: "second", answeredMostRecently: false, consecutiveFailures: 0),
        ])
        #expect(byOrder == .chosen(name: "first", reason: .neverFailed))
    }

    @Test
    func `the chosen name is always drawn from the input list`() {
        let candidates = [
            ModelCandidate(name: "alpha", answeredMostRecently: false, consecutiveFailures: 1),
            ModelCandidate(name: "beta", answeredMostRecently: false, consecutiveFailures: 1),
        ]
        let result = ModelChoice.choose(candidates)
        let names = Set(candidates.map(\.name))
        switch result {
        case let .chosen(name, _):
            #expect(names.contains(name))
        case .notChosen:
            Issue.record("expected a usable candidate to be chosen")
        }
    }

    @Test
    func `negative failure counts are clamped to zero`() {
        let candidate = ModelCandidate(name: "x", answeredMostRecently: true, consecutiveFailures: -5)
        #expect(candidate.consecutiveFailures == 0)
        #expect(
            ModelChoice.choose([candidate])
                == .chosen(name: "x", reason: .neverFailed)
        )
    }
}
