@testable import ApelinAgent
import Testing

@Suite("Job assembly")
struct JobAssemblyTests {
    private static let evidence = ChangeEvidence(
        commit: "abc1234",
        ciRun: "ci-98765",
        version: "0.4.148",
    )
    private static let files = ["Apelin/Interface/Chat.swift"]

    private func budget(
        callLimit: Int = 3,
        retryLimit: Int = 3,
        secondLimit: Int = 100
    ) -> WorkBudget {
        WorkBudget(callLimit: callLimit, retryLimit: retryLimit, secondLimit: secondLimit)
    }

    private func plan(
        jobID: String = "job-1",
        writer: String = "ana",
        reviewer: String = "binh",
        budget: WorkBudget? = nil
    ) -> WorkPlan {
        WorkPlan(
            jobID: jobID,
            writer: writer,
            reviewer: reviewer,
            budget: budget ?? self.budget(),
        )
    }

    private func expert(
        _ code: String,
        _ roles: Set<ExpertRole>,
        model: String = "test-model"
    ) -> Expert {
        Expert(code: code, roles: roles, model: model)
    }

    private func fullRoster() -> ExpertRoster {
        ExpertRoster(experts: [
            expert("ana", [.write, .decide]),
            expert("binh", [.check]),
        ])
    }

    private func passingVerification() -> ChangeVerification {
        ChangeVerification.verify(
            files: Self.files,
            evidence: Self.evidence,
            checksPassed: true,
        )
    }

    private func failedVerification() -> ChangeVerification {
        ChangeVerification.verify(
            files: Self.files,
            evidence: Self.evidence,
            checksPassed: false,
        )
    }

    private func underEvidencedVerification() -> ChangeVerification {
        ChangeVerification.verify(
            files: [],
            evidence: ChangeEvidence(),
            checksPassed: true,
        )
    }

    @Test
    func `a valid plan, roster and passing verification assemble a done job`() {
        let result = JobAssembly.assemble(
            jobID: "job-1",
            plan: plan(),
            roster: fullRoster(),
            verification: passingVerification(),
        )

        guard case let .assembled(assembled) = result else {
            Issue.record("expected an assembled job")
            return
        }
        #expect(assembled.record.id == "job-1")
        #expect(assembled.record.status == .done)
        #expect(assembled.record.evidence.commit == Self.evidence.commit)
        #expect(assembled.record.evidence.ciRun == Self.evidence.ciRun)
        #expect(assembled.record.evidence.version == Self.evidence.version)
        #expect(assembled.record.failureReason == nil)
    }

    @Test
    func `a writer who is also the reviewer is refused with no record`() {
        let result = JobAssembly.assemble(
            jobID: "job-2",
            plan: plan(writer: "ana", reviewer: "ana"),
            roster: fullRoster(),
            verification: passingVerification(),
        )

        #expect(result == .refused(.planNotStartable(.samePerson)))
    }

    @Test
    func `an exhausted budget is refused with no record`() {
        var spent = budget(callLimit: 1, retryLimit: 1, secondLimit: 1)
        spent.advance(seconds: 1)

        let result = JobAssembly.assemble(
            jobID: "job-3",
            plan: plan(budget: spent),
            roster: fullRoster(),
            verification: passingVerification(),
        )

        #expect(result == .refused(.planNotStartable(.budgetExhausted)))
    }

    @Test
    func `a roster missing roles is refused with no record`() {
        let roster = ExpertRoster(experts: [expert("ana", [.write])])

        let result = JobAssembly.assemble(
            jobID: "job-4",
            plan: plan(),
            roster: roster,
            verification: passingVerification(),
        )

        #expect(
            result
                == .refused(.rolesNotAssignable(.missingRoles([.check, .decide])))
        )
    }

    @Test
    func `a failed verification assembles a failed record with the reason`() {
        let result = JobAssembly.assemble(
            jobID: "job-5",
            plan: plan(),
            roster: fullRoster(),
            verification: failedVerification(),
        )

        guard case let .assembled(assembled) = result else {
            Issue.record("expected an assembled job")
            return
        }
        #expect(assembled.record.status == .failed)
        #expect(assembled.record.failureReason?.contains("verification failed") == true)
        #expect(assembled.record.failureReason?.contains("checks failed") == true)
    }

    @Test
    func `missing evidence also fails but with a different reason`() {
        let known = JobAssembly.assemble(
            jobID: "job-6",
            plan: plan(),
            roster: fullRoster(),
            verification: failedVerification(),
        )
        let unknown = JobAssembly.assemble(
            jobID: "job-6",
            plan: plan(),
            roster: fullRoster(),
            verification: underEvidencedVerification(),
        )

        guard case let .assembled(failed) = known,
              case let .assembled(insufficient) = unknown
        else {
            Issue.record("expected both jobs to be assembled")
            return
        }
        #expect(failed.record.status == .failed)
        #expect(insufficient.record.status == .failed)
        #expect(insufficient.record.failureReason?.contains("insufficient evidence") == true)
        #expect(failed.record.failureReason != insufficient.record.failureReason)
    }

    @Test
    func `the record keeps the codes of who writes, checks and decides`() {
        let result = JobAssembly.assemble(
            jobID: "job-7",
            plan: plan(),
            roster: fullRoster(),
            verification: passingVerification(),
        )

        guard case let .assembled(assembled) = result else {
            Issue.record("expected an assembled job")
            return
        }
        #expect(assembled.assignment.writer.code == "ana")
        #expect(assembled.assignment.checker.code == "binh")
        #expect(assembled.assignment.decider.code == "ana")
        #expect(assembled.assignment.writer.code != assembled.assignment.checker.code)
        #expect(assembled.record.owner == assembled.assignment.writer.code)
    }

    @Test
    func `agreement alone never becomes a passing record`() {
        let verification = ChangeVerification.verify(
            files: Self.files,
            evidence: ChangeEvidence(agreements: ["another person agreed"]),
            checksPassed: true,
        )
        #expect(verification.conclusion == .insufficientEvidence)

        let result = JobAssembly.assemble(
            jobID: "job-8",
            plan: plan(),
            roster: fullRoster(),
            verification: verification,
        )

        guard case let .assembled(assembled) = result else {
            Issue.record("expected an assembled job")
            return
        }
        #expect(assembled.record.status == .failed)
        #expect(assembled.record.failureReason?.contains("insufficient evidence") == true)
    }

    @Test
    func `the same inputs always assemble the same record`() {
        let first = JobAssembly.assemble(
            jobID: "job-9",
            plan: plan(),
            roster: fullRoster(),
            verification: passingVerification(),
        )
        let second = JobAssembly.assemble(
            jobID: "job-9",
            plan: plan(),
            roster: fullRoster(),
            verification: passingVerification(),
        )

        #expect(first == second)
    }
}
