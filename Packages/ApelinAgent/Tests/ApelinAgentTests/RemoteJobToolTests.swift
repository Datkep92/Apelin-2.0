// FORK-PERSONALISATION: IDE C6a — bài kiểm công cụ sổ việc máy khác (owner, 2026-12-16)
@testable import ApelinAgent
import enum ApelinProtocol.AgentToolName
import Foundation
import Testing

@Suite("Remote job tool")
struct RemoteJobToolTests {
    private func entry(
        phase: RemoteJobEntry.Phase,
        exitCode: Int? = nil,
        logPath: String? = "/tmp/job.log",
        revision: String = "abc1234",
    ) -> RemoteJobEntry {
        RemoteJobEntry(
            id: "job-1",
            project: "Apelin",
            revision: revision,
            inputDigest: "digest-1",
            phase: phase,
            exitCode: exitCode,
            logPath: logPath,
        )
    }

    @Test
    func `the tool is offered and its schema needs an action`() {
        #expect(AgentToolName.remoteJobs.summary.contains("another machine"))
        guard case let .object(top) = AgentToolName.remoteJobs.parameters,
              case let .array(required)? = top["required"]
        else {
            Issue.record("the schema is not shaped as a tool schema")
            return
        }
        let named = required.compactMap { value -> String? in
            if case let .string(text) = value { return text }
            return nil
        }
        #expect(named == ["action"])
    }

    @Test
    func `a finished read-only job with zero exit and a log may be replayed`() {
        let decided = RemoteJobTool.decide(entry(phase: .finished, exitCode: 0), readOnly: true)
        #expect(decided.word == "succeeded")
    }

    @Test
    func `a job that was running when the connection dropped is only reconciled`() {
        let decided = RemoteJobTool.decide(entry(phase: .running), readOnly: false)
        #expect(decided.word == "reconcile-only")
        #expect(!decided.reason.isEmpty)
    }

    @Test
    func `a read-only job that had not started may be sent again after asking`() {
        #expect(RemoteJobTool.decide(entry(phase: .sent), readOnly: true).word == "ask-before-replaying")
    }

    @Test
    func `a finished job with a non-zero exit is a failure naming the code`() {
        let decided = RemoteJobTool.decide(entry(phase: .finished, exitCode: 2), readOnly: true)
        #expect(decided.word == "failed")
        #expect(decided.reason.contains("2"))
    }

    @Test
    func `a record that says nothing about its tree is never trusted`() {
        let decided = RemoteJobTool.decide(entry(phase: .finished, exitCode: 0, revision: ""), readOnly: true)
        #expect(decided.word == "reconcile-only")
    }

    @Test
    func `only the four words of a phase are accepted`() {
        #expect(RemoteJobTool.phase("running") == .running)
        #expect(RemoteJobTool.phase("paused") == nil)
        #expect(RemoteJobTool.phase(nil) == nil)
    }
}
