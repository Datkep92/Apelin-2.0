// FORK-PERSONALISATION: IDE C5 — bài kiểm chỗ gặp nhau của việc nhiều chuyên gia, bộ ráp việc, cầu kiểm chứng (owner, 2026-12-16)
@testable import ApelinAgent
import Foundation
import Testing

@Suite("Expert job run")
struct ExpertJobRunTests {
    private let budget = WorkBudget(callLimit: 4, retryLimit: 2, secondLimit: 600)

    private var plan: WorkPlan {
        JobRoster.plan(jobID: "job-1", writer: "model-a", budget: budget)
    }

    private var roster: ExpertRoster {
        JobRoster.roster(writer: "model-a")
    }

    private func request(
        checksPassed: Bool = true,
        evidence: ChangeEvidence = ChangeEvidence(commit: "abc1234", ciRun: "42", version: "0.4.210"),
    ) -> ExpertJobRun.Request {
        ExpertJobRun.Request(
            jobID: "job-1",
            plan: plan,
            roster: roster,
            budget: budget,
            files: ["Sources/Foo.swift"],
            checksPassed: checksPassed,
            evidence: evidence,
        )
    }

    /// The roles the run really handed to the executor, and the order.
    private final class Seen: @unchecked Sendable {
        var roles: [String] = []
    }

    @Test
    func `the two roles go to two different actors and are recorded`() {
        let seen = Seen()
        let result = ExpertJobRun.run(request()) { role in
            seen.roles.append(role)
            return .passed
        }
        guard case let .recorded(assembled, outcome) = result else {
            Issue.record("expected recorded, got \(result)")
            return
        }
        #expect(seen.roles == ["model-a", JobRoster.checkCode])
        #expect(outcome.writer.code == "model-a")
        #expect(outcome.checker.code == JobRoster.checkCode)
        #expect(assembled.assignment.writer.code != assembled.assignment.checker.code)
        #expect(assembled.record.status == .done)
        #expect(assembled.record.id == "job-1")
    }

    @Test
    func `a failed check role makes the record failed, with the reason kept`() {
        let result = ExpertJobRun.run(request()) { role in
            role == JobRoster.checkCode ? .failed("two errors in Sources/Foo.swift") : .passed
        }
        guard let record = result.record else {
            Issue.record("expected a record, got \(result)")
            return
        }
        #expect(record.status == .failed)
        #expect(record.failureReason?.contains("two errors") == true)
    }

    @Test
    func `checks that did not pass are never recorded as done`() {
        let result = ExpertJobRun.run(request(checksPassed: false)) { _ in .passed }
        #expect(result.record?.status == .failed)
    }

    @Test
    func `a run without proof is missing evidence, not a pass`() {
        let result = ExpertJobRun.run(request(evidence: ChangeEvidence())) { _ in .passed }
        guard let record = result.record else {
            Issue.record("expected a record, got \(result)")
            return
        }
        #expect(record.status == .failed)
        #expect(record.failureReason?.isEmpty == false)
    }

    @Test
    func `a roster with no reviewer refuses before anything runs`() {
        let onlyWriter = ExpertRoster(experts: [Expert(code: "model-a", roles: [.write], model: "model-a")])
        let seen = Seen()
        let result = ExpertJobRun.run(
            ExpertJobRun.Request(
                jobID: "job-2",
                plan: plan,
                roster: onlyWriter,
                budget: budget,
                files: ["Sources/Foo.swift"],
                checksPassed: true,
            ),
        ) { role in
            seen.roles.append(role)
            return .passed
        }
        guard case .refused = result else {
            Issue.record("expected refused, got \(result)")
            return
        }
        #expect(seen.roles.isEmpty, "nothing may run when a role cannot be filled")
    }

    @Test
    func `a budget with no calls left refuses before any role runs`() {
        let spent = WorkBudget(callLimit: 0, retryLimit: 2, secondLimit: 0)
        let result = ExpertJobRun.run(
            ExpertJobRun.Request(
                jobID: "job-3",
                plan: WorkPlan(jobID: "job-3", writer: "model-a", reviewer: JobRoster.checkCode, budget: spent),
                roster: roster,
                budget: spent,
                files: ["Sources/Foo.swift"],
                checksPassed: true,
            ),
        ) { _ in .passed }
        guard case let .notAssembled(refusal) = result else {
            Issue.record("expected notAssembled, got \(result)")
            return
        }
        #expect(refusal == .planNotStartable(.budgetExhausted))
        #expect(result.record == nil, "no record is made when the plan may not start")
    }

    @Test
    func `the check role is never the actor that wrote`() {
        let roster = JobRoster.roster(writer: "model-a")
        #expect(roster.experts.contains { $0.code == JobRoster.checkCode && $0.roles == [.check] })
        #expect(JobRoster.plan(jobID: "j", writer: "model-a", budget: budget).writer
            != JobRoster.plan(jobID: "j", writer: "model-a", budget: budget).reviewer)
    }
}
