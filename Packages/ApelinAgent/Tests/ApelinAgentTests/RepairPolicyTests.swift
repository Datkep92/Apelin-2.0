@testable import ApelinAgent
import Testing

@Suite("Repair policy")
struct RepairPolicyTests {
    @Test
    func `attempts and budget left allow another repair`() {
        let budget = WorkBudget(callLimit: 5, retryLimit: 3, secondLimit: 100)
        let policy = RepairPolicy(attemptsAlready: 0, budget: budget)
        #expect(policy.decide() == .repair(attempt: 1))
    }

    @Test
    func `at the retry limit repair stops with the retry reason`() {
        let budget = WorkBudget(callLimit: 5, retryLimit: 2, secondLimit: 100)
        let policy = RepairPolicy(attemptsAlready: 2, budget: budget)
        #expect(policy.decide() == .stop(.retriesExhausted))
    }

    @Test
    func `an exhausted budget stops repair with the budget reason`() {
        var budget = WorkBudget(callLimit: 5, retryLimit: 3, secondLimit: 1)
        budget.advance(seconds: 1)
        let policy = RepairPolicy(attemptsAlready: 0, budget: budget)
        #expect(policy.decide() == .stop(.budgetExhausted))
    }

    @Test
    func `the allowed attempt number grows with attempts already made`() {
        let budget = WorkBudget(callLimit: 5, retryLimit: 5, secondLimit: 100)
        #expect(RepairPolicy(attemptsAlready: 0, budget: budget).decide() == .repair(attempt: 1))
        #expect(RepairPolicy(attemptsAlready: 1, budget: budget).decide() == .repair(attempt: 2))
        #expect(RepairPolicy(attemptsAlready: 2, budget: budget).decide() == .repair(attempt: 3))
    }

    @Test
    func `the policy is pure and does not change the budget`() {
        var budget = WorkBudget(callLimit: 5, retryLimit: 3, secondLimit: 100)
        let before = budget
        let policy = RepairPolicy(attemptsAlready: 1, budget: budget)
        #expect(policy.decide() == .repair(attempt: 2))
        #expect(policy.decide() == policy.decide())
        #expect(budget == before)
    }
}
