@testable import ApelinAgent
import Testing

@Suite("Work plan")
struct WorkPlanTests {
    private func budget(
        callLimit: Int = 3,
        retryLimit: Int = 3,
        secondLimit: Int = 100
    ) -> WorkBudget {
        WorkBudget(callLimit: callLimit, retryLimit: retryLimit, secondLimit: secondLimit)
    }

    @Test
    func `a different writer and reviewer with budget left may start`() {
        let plan = WorkPlan(
            jobID: "job-1",
            writer: "Ana",
            reviewer: "Binh",
            budget: budget()
        )
        #expect(plan.canStart() == .allowed)
    }

    @Test
    func `the same writer and reviewer is refused for being one person`() {
        let plan = WorkPlan(
            jobID: "job-2",
            writer: "Ana",
            reviewer: "Ana",
            budget: budget()
        )
        #expect(plan.canStart() == .refused(.samePerson))
    }

    @Test
    func `an exhausted budget is refused even with two different people`() {
        var spent = budget(callLimit: 1, retryLimit: 1, secondLimit: 1)
        spent.advance(seconds: 1)
        let plan = WorkPlan(
            jobID: "job-3",
            writer: "Ana",
            reviewer: "Binh",
            budget: spent
        )
        #expect(spent.isExhausted)
        #expect(plan.canStart() == .refused(.budgetExhausted))
    }

    @Test
    func `changing role names does not change the budget`() {
        let sharedBudget = budget()
        let first = WorkPlan(
            jobID: "job-4",
            writer: "Ana",
            reviewer: "Binh",
            budget: sharedBudget
        )
        let renamed = WorkPlan(
            jobID: "job-4",
            writer: "Chi",
            reviewer: "Dung",
            budget: sharedBudget
        )
        #expect(first.budget == renamed.budget)
        #expect(first.budget.callLimit == renamed.budget.callLimit)
        #expect(first.budget.retryLimit == renamed.budget.retryLimit)
        #expect(first.budget.secondLimit == renamed.budget.secondLimit)
        #expect(first.canStart() == .allowed)
        #expect(renamed.canStart() == .allowed)
    }
}
