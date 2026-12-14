@testable import ApelinAgent
import Testing

@Suite("Work budget")
struct WorkBudgetTests {
    @Test
    func `using exactly the call limit refuses the next call without raising it`() {
        var budget = WorkBudget(callLimit: 2, retryLimit: 3, secondLimit: 100)
        #expect(budget.spendCall() == .allowed)
        #expect(budget.spendCall() == .allowed)
        #expect(budget.callsUsed == 2)

        #expect(budget.spendCall() == .refused(.callsExhausted))
        #expect(budget.callsUsed == 2)
        #expect(budget.callLimit == 2)
        #expect(!budget.canCall)
    }

    @Test
    func `a retry past the limit is refused and does not consume budget`() {
        var budget = WorkBudget(callLimit: 3, retryLimit: 1, secondLimit: 100)
        #expect(budget.spendRetry() == .allowed)
        #expect(budget.retriesUsed == 1)

        #expect(budget.spendRetry() == .refused(.retriesExhausted))
        #expect(budget.retriesUsed == 1)
        #expect(budget.retryLimit == 1)
        #expect(!budget.canRetry)
    }

    @Test
    func `time past the limit reports exhausted and refuses spending`() {
        var budget = WorkBudget(callLimit: 5, retryLimit: 5, secondLimit: 5)
        budget.advance(seconds: 5)
        #expect(budget.secondsElapsed == 5)
        #expect(budget.isExhausted)
        #expect(!budget.canCall)
        #expect(!budget.canRetry)
        #expect(budget.spendCall() == .refused(.timeExhausted))
        #expect(budget.spendRetry() == .refused(.timeExhausted))
        #expect(budget.callsUsed == 0)
    }

    @Test
    func `before any limit is reached spending is allowed`() {
        var budget = WorkBudget(callLimit: 2, retryLimit: 2, secondLimit: 10)
        budget.advance(seconds: 9)
        #expect(!budget.isExhausted)
        #expect(budget.canCall)
        #expect(budget.canRetry)
        #expect(budget.spendCall() == .allowed)
        #expect(budget.spendRetry() == .allowed)
        #expect(budget.callsUsed == 1)
        #expect(budget.retriesUsed == 1)
    }

    @Test
    func `a zero limit refuses immediately and negative limits are clamped`() {
        var none = WorkBudget(callLimit: 0, retryLimit: 0, secondLimit: 0)
        #expect(none.isExhausted)
        #expect(none.spendCall() == .refused(.callsExhausted))
        #expect(none.spendRetry() == .refused(.retriesExhausted))

        let clamped = WorkBudget(callLimit: -1, retryLimit: -1, secondLimit: -1)
        #expect(clamped.callLimit == 0)
        #expect(clamped.retryLimit == 0)
        #expect(clamped.secondLimit == 0)
    }

    @Test
    func `negative time is ignored and elapsed time is tracked`() {
        var budget = WorkBudget(callLimit: 2, retryLimit: 2, secondLimit: 10)
        budget.advance(seconds: -5)
        #expect(budget.secondsElapsed == 0)
        budget.advance(seconds: 3)
        budget.advance(seconds: 4)
        #expect(budget.secondsElapsed == 7)
        #expect(!budget.isExhausted)
    }
}
