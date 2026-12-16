// FORK-PERSONALISATION: việc nền cho lệnh dài (owner, 2026-12-10)
@testable import ApelinAgent
import enum ApelinProtocol.AgentToolName
import Foundation
import KWWKAgent
import KWWKAI
import Testing

/// The background queue one session runs long commands in, and the tool the
/// model reads their answers with. The turn is not held while a job runs, a
/// finished job's answer waits to be collected, and a job the host refused is
/// reported rather than run.
@Suite("Background jobs")
struct BackgroundJobsTests {
    /// A job runs off the turn: `start` answers before it has finished, its
    /// answer waits to be collected, and collecting it forgets the job.
    @Test
    func `a job runs off the turn and its answer waits to be collected`() async throws {
        let jobs = BackgroundJobs()
        let job = try await jobs.start(tool: .shellRun, label: "make") {
            try await Task.sleep(nanoseconds: 40_000_000)
            return RunCodeResponse(exitCode: 0, stdout: "built\n", stderr: "")
        }
        #expect(job.running, "start answers at once")
        let running = await jobs.runningCount
        #expect(running == 1)

        let early = await jobs.collect(job.id)
        #expect(early?.running == true, "nothing to collect while it runs")

        let done = await jobs.waitFor(job.id, seconds: 5, cancelled: { false })
        #expect(done?.outcome?.stdout == "built\n")
        #expect(done?.outcome?.exitCode == 0)

        let read = await jobs.collect(job.id)
        #expect(read?.outcome?.stdout == "built\n", "a finished job is handed over")
        let again = await jobs.collect(job.id)
        #expect(again == nil, "read once: the job is forgotten")
        let idle = await jobs.runningCount
        #expect(idle == 0)
    }

    /// A job the host refused as a preset never ran: its answer says why, so
    /// the model starts it again in the foreground where the user is asked.
    @Test
    func `a job the host refused is reported as failed, not run`() async throws {
        let jobs = BackgroundJobs()
        let job = try await jobs.start(tool: .shellRun, label: "curl x") {
            throw HostRefusedPresetError(message: "the host does not recognise this command as a preset")
        }
        let done = await jobs.waitFor(job.id, seconds: 5, cancelled: { false })
        #expect(done?.running == false)
        #expect(done?.outcome?.failure?.contains("as a preset") == true)
        #expect(done?.outcome?.stdout == "")
    }

    /// The number running at once is bounded: over it, `start` is refused
    /// with the limit named, and no job is started.
    @Test
    func `the number of jobs running at once is bounded`() async throws {
        let jobs = BackgroundJobs()
        var started: [BackgroundJobs.Job] = []
        for _ in 0 ..< BackgroundJobs.maximumRunning {
            started.append(try await jobs.start(tool: .shellRun, label: "sleep") {
                try await Task.sleep(nanoseconds: 300_000_000)
                return RunCodeResponse(exitCode: 0, stdout: "", stderr: "")
            })
        }
        let full = await jobs.runningCount
        #expect(full == BackgroundJobs.maximumRunning)
        await #expect(throws: BackgroundJobs.TooManyRunning.self) {
            _ = try await jobs.start(tool: .shellRun, label: "one more") {
                RunCodeResponse(exitCode: 0, stdout: "", stderr: "")
            }
        }
        let listed = await jobs.all()
        #expect(listed.count == BackgroundJobs.maximumRunning, "the refused one was not started: \(listed.count)")
        await jobs.cancelAll()
    }

    /// Closing the session cancels what is still running: the job is marked
    /// failed and nothing is left running.
    @Test
    func `closing the session cancels what is still running`() async throws {
        let jobs = BackgroundJobs()
        let job = try await jobs.start(tool: .codeRun, label: "python3 -c") {
            try await Task.sleep(nanoseconds: 5_000_000_000)
            return RunCodeResponse(exitCode: 0, stdout: "late", stderr: "")
        }
        await jobs.cancelAll()
        let after = await jobs.waitFor(job.id, seconds: 2, cancelled: { false })
        #expect(after?.running == false)
        #expect(after?.outcome?.failure != nil, "the reason is recorded")
        let idle = await jobs.runningCount
        #expect(idle == 0)
    }
}

/// The tools from the runner's side: `background: true` answers at once with
/// a job id and the call runs on its own; without it, the call waits as it
/// always did.
@Suite("shell_run background")
struct ShellRunBackgroundTests {
    /// With no `background`, the call is the one that was always there: it
    /// waits and answers the host's own response.
    @Test
    func `without background the call still waits and answers the host`() async throws {
        let harness = try DigestApprovalTests.Harness(mode: .relaxed)
        defer { harness.home.remove() }
        let (result, asked) = try await harness.run(.shellRun, ["argv": ["make"]])
        #expect(asked.isEmpty)
        #expect(result.text.contains("\"stdout\" : \"ok\""), Comment(rawValue: result.text))
        let sent = await harness.backend.runCodeRequests
        #expect(sent.count == 1)
    }

    /// With `background: true`, the tool answers at once with a job id, the
    /// call is made off the turn, and the answer is read later.
    @Test
    func `background answers at once with a job id read later`() async throws {
        let harness = try DigestApprovalTests.Harness(mode: .relaxed)
        defer { harness.home.remove() }
        let (started, asked) = try await harness.run(.shellRun, ["argv": ["make"], "background": true])
        #expect(asked.isEmpty)
        // A job id carries a per-session tag so two sessions never share a
        // record, so it is read from the answer rather than assumed.
        guard let id = Self.jobID(in: started.text) else {
            Issue.record("the answer names no job id: \(started.text)")
            return
        }
        #expect(id.hasPrefix("bg1"), Comment(rawValue: started.text))

        let (listed, _) = try await harness.run(.backgroundResult, [:])
        #expect(listed.text.contains(id), Comment(rawValue: listed.text))

        let (answer, _) = try await harness.run(.backgroundResult, ["job_id": .string(id), "wait_seconds": 5])
        #expect(answer.text.contains("\"state\" : \"finished\""), Comment(rawValue: answer.text))
        #expect(answer.text.contains("\"stdout\" : \"ok\""), Comment(rawValue: answer.text))

        let sent = await harness.backend.runCodeRequests
        #expect(sent.count == 1)
        #expect(sent.first?.invocation == .argv(["make"]))
    }

    /// The job id read from the answer the tool gives. A background start is
    /// answered as a sentence a person reads, so the id is taken out of that
    /// sentence rather than out of a JSON body.
    private static func jobID(in text: String) -> String? {
        guard let found = text.range(of: #"bg[0-9]+-[0-9A-Za-z]+"#, options: .regularExpression)
        else { return nil }
        return String(text[found])
    }

    /// A job id this conversation never started is answered plainly, not
    /// invented.
    @Test
    func `an unknown job id is reported`() async throws {
        let harness = try DigestApprovalTests.Harness(mode: .relaxed)
        defer { harness.home.remove() }
        let (none, _) = try await harness.run(.backgroundResult, [:])
        #expect(none.text.contains("no background job"), Comment(rawValue: none.text))
        let (missing, _) = try await harness.run(.backgroundResult, ["job_id": "bg9"])
        #expect(missing.text.contains("No background job bg9"), Comment(rawValue: missing.text))
    }
}

/// `AgentToolResult`'s text, as the model reads it.
private extension AgentToolResult {
    var text: String {
        content.compactMap { block -> String? in
            if case let .text(text) = block {
                return text.text
            }
            return nil
        }.joined(separator: "\n")
    }
}
