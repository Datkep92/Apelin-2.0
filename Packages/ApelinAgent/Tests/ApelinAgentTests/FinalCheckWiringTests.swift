// FORK-PERSONALISATION: IDE C4e — ca kiểm chỗ lượt kiểm cuối quyết định việc (owner, 2026-12-16)
@testable import ApelinAgent
import Foundation
import Testing

/// A job is only done when the cases the writer never saw pass. A sealed
/// failure, and an empty sealed set, both leave it not done — and a sealed
/// decision never lifts a caller's own failed check.
@Suite("Final check decides the job")
struct FinalCheckWiringTests {
    private let budget = WorkBudget(callLimit: 4, retryLimit: 2, secondLimit: 600)

    private func request(checksPassed: Bool = true) -> ExpertJobRun.Request {
        ExpertJobRun.Request(
            jobID: "job-1",
            plan: JobRoster.plan(jobID: "job-1", writer: "model-a", budget: budget),
            roster: JobRoster.roster(writer: "model-a"),
            budget: budget,
            files: ["Sources/Foo.swift"],
            checksPassed: checksPassed,
            evidence: ChangeEvidence(commit: "abc1234", ciRun: "42", version: "0.4.227"),
        )
    }

    private func sealed(_ development: [String] = ["dev-1"], _ closed: [String] = ["final-1", "final-2"]) throws -> SealedCases {
        try SealedCases(
            development: development.map(SealedCases.Case.init),
            sealed: closed.map(SealedCases.Case.init),
        )
    }

    @Test
    func `the sealed cases passing leaves a complete run done`() throws {
        let (result, decision) = ExpertJobRun.runAndDecide(
            request(),
            executor: { _ in .passed },
            sealed: try sealed(),
            check: { _ in true },
        )
        #expect(decision == .passed(checked: 2))
        #expect(result.record?.status == .done)
    }

    @Test
    func `a failed sealed case makes the job not done, and is named`() throws {
        let (result, decision) = ExpertJobRun.runAndDecide(
            request(),
            executor: { _ in .passed },
            sealed: try sealed(),
            check: { $0.id != "final-2" },
        )
        #expect(decision == .failed(checked: 2, failed: ["final-2"]))
        guard let record = result.record else {
            Issue.record("expected a record, got \(result)")
            return
        }
        #expect(record.status == .failed)
        // The record says a check did not pass, not what the sealed case held.
        #expect(record.failureReason?.contains("final-2") != true)
    }

    @Test
    func `a set with nothing sealed left leaves the job not done`() throws {
        var cases = try sealed(["dev-1"], ["final-1"])
        cases.retire(["final-1"])
        let (result, decision) = ExpertJobRun.runAndDecide(
            request(),
            executor: { _ in .passed },
            sealed: cases,
            check: { _ in true },
        )
        #expect(decision == .undecided(.noSealedCase))
        #expect(result.record?.status == .failed)
    }

    @Test
    func `a sealed pass never lifts a caller's failed check`() throws {
        let (result, decision) = ExpertJobRun.runAndDecide(
            request(checksPassed: false),
            executor: { _ in .passed },
            sealed: try sealed(),
            check: { _ in true },
        )
        #expect(decision == .passed(checked: 2))
        #expect(result.record?.status == .failed)
    }
}
