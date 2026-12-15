// FORK-PERSONALISATION: IDE C5g — bo chay mot viec: ke hoach, ngan sach, ket qua (owner, 2026-12-15)
@testable import ApelinAgent
import Testing

@Suite("Job runner")
struct JobRunnerTests {
    private func budget(
        callLimit: Int = 3,
        retryLimit: Int = 3,
        secondLimit: Int = 100
    ) -> WorkBudget {
        WorkBudget(callLimit: callLimit, retryLimit: retryLimit, secondLimit: secondLimit)
    }

    private func plan(budget: WorkBudget? = nil) -> WorkPlan {
        WorkPlan(
            jobID: "job-1",
            writer: "ana",
            reviewer: "binh",
            budget: budget ?? self.budget(),
        )
    }

    @Test
    func `every role runs and passes when the executor succeeds`() {
        var invoked: [String] = []
        let runner = JobRunner(
            plan: plan(),
            budget: budget(),
            executor: { role in
                invoked.append(role)
                return .passed
            },
        )

        let result = runner.run()

        #expect(invoked == ["ana", "binh"])
        #expect(result.rolesRun == ["ana", "binh"])
        #expect(result.stopReason == .completed)
        #expect(result.isComplete)
        #expect(result.failedRole == nil)
        #expect(result.remainingBudget.callsUsed == 2)
    }

    @Test
    func `running out of budget stops before the next role with that reason`() {
        var invoked: [String] = []
        let runner = JobRunner(
            plan: plan(),
            budget: budget(callLimit: 1, retryLimit: 3, secondLimit: 100),
            executor: { role in
                invoked.append(role)
                return .passed
            },
        )

        let result = runner.run()

        #expect(invoked == ["ana"])
        #expect(result.rolesRun == ["ana"])
        #expect(result.stopReason == .budgetExhausted)
        #expect(result.failedRole == nil)
        #expect(!result.isComplete)
        #expect(result.remainingBudget.callsUsed == 1)
        #expect(!result.remainingBudget.canCall)
    }

    @Test
    func `a failed role stops the run and later roles are not called`() {
        var invoked: [String] = []
        let runner = JobRunner(
            plan: plan(),
            budget: budget(),
            executor: { role in
                invoked.append(role)
                return role == "ana" ? .failed("writer unavailable") : .passed
            },
        )

        let result = runner.run()

        #expect(invoked == ["ana"])
        #expect(result.rolesRun == ["ana"])
        #expect(result.stopReason == .roleFailed(role: "ana", detail: "writer unavailable"))
        #expect(result.failedRole == "ana")
        #expect(!result.isComplete)
        #expect(result.remainingBudget.callsUsed == 1)
    }

    @Test
    func `the runner never raises a limit or spends more calls than roles run`() {
        let limits = budget(callLimit: 2, retryLimit: 1, secondLimit: 10)
        let runner = JobRunner(
            plan: plan(),
            budget: limits,
            executor: { _ in .passed },
        )

        let result = runner.run()

        var expected = limits
        expected.spendCall()
        expected.spendCall()
        #expect(result.remainingBudget == expected)
        #expect(result.remainingBudget.callLimit == 2)
        #expect(result.remainingBudget.retryLimit == 1)
        #expect(result.remainingBudget.secondLimit == 10)
        #expect(result.remainingBudget.retriesUsed == 0)
    }

    @Test
    func `the result reports the budget actually left including supplied time`() {
        var supplied = budget(callLimit: 4, retryLimit: 2, secondLimit: 100)
        supplied.advance(seconds: 7)
        supplied.spendRetry()
        let runner = JobRunner(plan: plan(), budget: supplied, executor: { _ in .passed })

        let result = runner.run()

        var expected = supplied
        expected.spendCall()
        expected.spendCall()
        #expect(result.remainingBudget == expected)
        #expect(result.remainingBudget.secondsElapsed == 7)
        #expect(result.remainingBudget.retriesUsed == 1)
        #expect(result.remainingBudget.callsUsed == 2)
    }

    @Test
    func `a budget exhausted at the start runs no role`() {
        var invoked: [String] = []
        let runner = JobRunner(
            plan: plan(),
            budget: budget(callLimit: 0, retryLimit: 2, secondLimit: 100),
            executor: { role in
                invoked.append(role)
                return .passed
            },
        )

        let result = runner.run()

        #expect(invoked.isEmpty)
        #expect(result.rolesRun.isEmpty)
        #expect(result.stopReason == .budgetExhausted)
        #expect(result.remainingBudget.callsUsed == 0)
    }

    @Test
    func `an explicit role list is handed to the executor in order`() {
        var invoked: [String] = []
        let runner = JobRunner(
            plan: plan(),
            budget: budget(callLimit: 3, retryLimit: 3, secondLimit: 100),
            roles: ["write", "check", "decide"],
            executor: { role in
                invoked.append(role)
                return .passed
            },
        )

        let result = runner.run()

        #expect(invoked == ["write", "check", "decide"])
        #expect(result.rolesRun == ["write", "check", "decide"])
        #expect(result.remainingBudget.callsUsed == 3)
        #expect(result.isComplete)
    }
}
