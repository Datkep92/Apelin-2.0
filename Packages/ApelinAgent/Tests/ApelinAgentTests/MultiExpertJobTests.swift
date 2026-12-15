// FORK-PERSONALISATION: IDE C5i — mot viec nhieu chuyen gia: chon vai roi chay (owner, 2026-12-15)
@testable import ApelinAgent
import Testing

@Suite("Multi-expert job")
struct MultiExpertJobTests {
    private func expert(_ code: String, _ roles: Set<ExpertRole>) -> Expert {
        Expert(code: code, roles: roles, model: "test-model")
    }

    private func budget(
        callLimit: Int = 3,
        retryLimit: Int = 3,
        secondLimit: Int = 100
    ) -> WorkBudget {
        WorkBudget(callLimit: callLimit, retryLimit: retryLimit, secondLimit: secondLimit)
    }

    /// The plan's own names are deliberately not the chosen experts: the job
    /// must pick from the roster, not trust the plan.
    private func plan(budget: WorkBudget? = nil) -> WorkPlan {
        WorkPlan(
            jobID: "job-1",
            writer: "plan-writer",
            reviewer: "plan-reviewer",
            budget: budget ?? self.budget(),
        )
    }

    private func fullRoster() -> ExpertRoster {
        ExpertRoster(experts: [
            expert("ana", [.write]),
            expert("binh", [.check]),
            expert("chi", [.decide]),
        ])
    }

    @Test
    func `a full roster picks two different experts and runs both roles`() {
        var invoked: [String] = []
        let job = MultiExpertJob(
            roster: fullRoster(),
            plan: plan(),
            budget: budget(),
            executor: { role in
                invoked.append(role)
                return .passed
            },
        )

        guard case let .ran(outcome) = job.run() else {
            Issue.record("expected the job to run")
            return
        }

        #expect(outcome.writer.code == "ana")
        #expect(outcome.checker.code == "binh")
        #expect(outcome.writer.code != outcome.checker.code)
        #expect(invoked == ["ana", "binh"])
        #expect(outcome.run.rolesRun == ["ana", "binh"])
        #expect(outcome.run.stopReason == .completed)
        #expect(outcome.run.remainingBudget.callsUsed == 2)
    }

    @Test
    func `a roster with no checker is refused and names the missing role`() {
        let roster = ExpertRoster(experts: [expert("ana", [.write, .decide])])
        var invoked: [String] = []
        let job = MultiExpertJob(
            roster: roster,
            plan: plan(),
            budget: budget(),
            executor: { role in
                invoked.append(role)
                return .passed
            },
        )

        let result = job.run()

        #expect(result.refusal == .missingRoles([.check]))
        #expect(result.outcome == nil)
        #expect(invoked.isEmpty)
    }

    @Test
    func `one expert who can write and check is refused without doubling up`() {
        let roster = ExpertRoster(experts: [expert("ana", [.write, .check, .decide])])
        var invoked: [String] = []
        let job = MultiExpertJob(
            roster: roster,
            plan: plan(),
            budget: budget(),
            executor: { role in
                invoked.append(role)
                return .passed
            },
        )

        let result = job.run()

        #expect(result.refusal == .singleWriterAndChecker(code: "ana"))
        #expect(result.outcome == nil)
        #expect(invoked.isEmpty)
    }

    @Test
    func `an exhausted budget stops before the checker role`() {
        var invoked: [String] = []
        let job = MultiExpertJob(
            roster: fullRoster(),
            plan: plan(),
            budget: budget(callLimit: 1),
            executor: { role in
                invoked.append(role)
                return .passed
            },
        )

        guard case let .ran(outcome) = job.run() else {
            Issue.record("expected the job to run")
            return
        }

        #expect(invoked == ["ana"])
        #expect(outcome.run.rolesRun == ["ana"])
        #expect(outcome.run.stopReason == .budgetExhausted)
        #expect(outcome.checker.code == "binh")
        #expect(
            outcome.dispatch
                == ExpertDispatchRecord(
                    task: "job-1",
                    role: "write",
                    expert: "ana",
                    outcome: .passed,
                ),
        )
    }

    @Test
    func `a failed writer stops before the checker and records that failure`() {
        var invoked: [String] = []
        let job = MultiExpertJob(
            roster: fullRoster(),
            plan: plan(),
            budget: budget(),
            executor: { role in
                invoked.append(role)
                return role == "ana" ? .failed("writer offline") : .passed
            },
        )

        guard case let .ran(outcome) = job.run() else {
            Issue.record("expected the job to run")
            return
        }

        #expect(invoked == ["ana"])
        #expect(outcome.run.rolesRun == ["ana"])
        #expect(outcome.run.stopReason == .roleFailed(role: "ana", detail: "writer offline"))
        #expect(
            outcome.dispatch
                == ExpertDispatchRecord(
                    task: "job-1",
                    role: "write",
                    expert: "ana",
                    outcome: .failed,
                ),
        )
    }

    @Test
    func `a failed checker is recorded under the check role`() {
        var invoked: [String] = []
        let job = MultiExpertJob(
            roster: fullRoster(),
            plan: plan(),
            budget: budget(),
            executor: { role in
                invoked.append(role)
                return role == "binh" ? .failed("review rejected") : .passed
            },
        )

        guard case let .ran(outcome) = job.run() else {
            Issue.record("expected the job to run")
            return
        }

        #expect(invoked == ["ana", "binh"])
        #expect(outcome.run.stopReason == .roleFailed(role: "binh", detail: "review rejected"))
        #expect(
            outcome.dispatch
                == ExpertDispatchRecord(
                    task: "job-1",
                    role: "check",
                    expert: "binh",
                    outcome: .failed,
                ),
        )
    }

    @Test
    func `a completed run records the checker who filled the check role`() {
        let job = MultiExpertJob(
            roster: fullRoster(),
            plan: plan(),
            budget: budget(),
            executor: { _ in .passed },
        )

        guard case let .ran(outcome) = job.run() else {
            Issue.record("expected the job to run")
            return
        }

        #expect(outcome.run.isComplete)
        #expect(
            outcome.dispatch
                == ExpertDispatchRecord(
                    task: "job-1",
                    role: "check",
                    expert: "binh",
                    outcome: .passed,
                ),
        )
    }

    @Test
    func `no dispatch is recorded when the budget grants no role`() {
        let job = MultiExpertJob(
            roster: fullRoster(),
            plan: plan(),
            budget: budget(callLimit: 0),
            executor: { _ in .passed },
        )

        guard case let .ran(outcome) = job.run() else {
            Issue.record("expected the job to run")
            return
        }

        #expect(outcome.run.rolesRun.isEmpty)
        #expect(outcome.run.stopReason == .budgetExhausted)
        #expect(outcome.dispatch == nil)
    }
}
