// FORK-PERSONALISATION: IDE C5 — bài kiểm công cụ apelin_job_run (owner, 2026-12-16)
@testable import ApelinAgent
import enum ApelinProtocol.AgentToolName
import Foundation
import Testing

@Suite("Job run tool")
struct JobRunToolTests {
    private let budget = WorkBudget(callLimit: 4, retryLimit: 2, secondLimit: 600)

    private var request: ExpertJobRun.Request {
        ExpertJobRun.Request(
            jobID: "job-tool",
            plan: JobRoster.plan(jobID: "job-tool", writer: "model-a", budget: budget),
            roster: JobRoster.roster(writer: "model-a"),
            budget: budget,
            files: ["Sources/Foo.swift"],
            checksPassed: true,
            evidence: ChangeEvidence(commit: "abc1234", ciRun: "9", version: "0.4.211"),
        )
    }

    @Test
    func `the tool is offered with a description and a schema that needs the files`() {
        #expect(AgentToolName.jobRun.summary.contains("record"))
        let schema = AgentToolName.jobRun.parameters
        guard case let .object(top) = schema,
              case let .object(properties)? = top["properties"],
              case let .array(required)? = top["required"]
        else {
            Issue.record("the schema is not shaped as a tool schema: \(schema)")
            return
        }
        #expect(properties["files"] != nil)
        let named = required.compactMap { value -> String? in
            if case let .string(text) = value { return text }
            return nil
        }
        #expect(named.contains("files"))
    }

    @Test
    func `a recorded run reports who filled each role and that the record was kept`() {
        let result = ExpertJobRun.run(request) { _ in .passed }
        let report = JobRunReport(jobID: "job-tool", result: result, keptRecord: true)
        #expect(report.ran)
        #expect(report.writer == "model-a")
        #expect(report.checker == JobRoster.checkCode)
        #expect(report.rolesRun == ["model-a", JobRoster.checkCode])
        #expect(report.stopReason == "completed")
        #expect(report.status == "done")
        #expect(report.keptRecord)
        #expect(report.refusal == nil)
    }

    @Test
    func `a run that could not be set up says why and kept nothing`() {
        let onlyWriter = ExpertRoster(experts: [Expert(code: "model-a", roles: [.write], model: "model-a")])
        let result = ExpertJobRun.run(
            ExpertJobRun.Request(
                jobID: "job-tool",
                plan: request.plan,
                roster: onlyWriter,
                budget: budget,
                files: ["Sources/Foo.swift"],
                checksPassed: true,
            ),
        ) { _ in .passed }
        let report = JobRunReport(jobID: "job-tool", result: result, keptRecord: false)
        #expect(!report.ran)
        #expect(report.refusal?.contains("check") == true)
        #expect(!report.keptRecord)
    }

    @Test
    func `a failed check role is reported as a failed job with its reason`() {
        let result = ExpertJobRun.run(request) { role in
            role == JobRoster.checkCode ? .failed("Sources/Foo.swift:12 two errors") : .passed
        }
        let report = JobRunReport(jobID: "job-tool", result: result, keptRecord: true)
        #expect(report.ran)
        #expect(report.status == "failed")
        #expect(report.failureReason?.contains("two errors") == true)
        #expect(report.stopReason?.contains("roleFailed") == true)
    }
}
