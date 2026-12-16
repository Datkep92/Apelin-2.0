// FORK-PERSONALISATION: IDE C6b — bài kiểm đọc lượt chạy CI thật (owner, 2026-12-16)
@testable import ApelinAgent
import Foundation
import Testing

@Suite("CI run reader")
struct CiRunReaderTests {
    private let commit = "8009a0b7d743d40808f31468f2aa960e510bc53c"

    private func reader(
        status: Int = 200,
        json: String,
    ) -> CiRunReader {
        CiRunReader { request in
            let response = HTTPURLResponse(
                url: request.url ?? URL(string: "https://api.github.com")!,
                statusCode: status,
                httpVersion: nil,
                headerFields: nil,
            )!
            return (Data(json.utf8), response)
        }
    }

    @Test
    func `a finished green run is read with its commit and conclusion`() async throws {
        let json = """
        {"head_sha":"\(commit)","status":"completed","conclusion":"success","name":"CI"}
        """
        let run = try await reader(json: json).run(repository: "Datkep92/Apelin-2.0", runID: "42")
        #expect(run.headSHA == commit)
        #expect(run.status == .finished)
        #expect(run.conclusion == .success)
        #expect(run.runID == "42")
        #expect(run.artifacts.isEmpty, "what a run published is not claimed here")
        #expect(CiRunLedger.decideRun(run, commit: commit) == .runVerified)
    }

    @Test
    func `a run still going carries no conclusion`() async throws {
        let json = """
        {"head_sha":"\(commit)","status":"in_progress","conclusion":null}
        """
        let run = try await reader(json: json).run(repository: "Datkep92/Apelin-2.0", runID: "43")
        #expect(run.status == .running)
        #expect(run.conclusion == nil)
        guard case .stillRunning = CiRunLedger.decideRun(run, commit: commit) else {
            Issue.record("expected stillRunning")
            return
        }
    }

    @Test
    func `a run that failed is read as a failure, not skipped`() async throws {
        let json = """
        {"head_sha":"\(commit)","status":"completed","conclusion":"failure"}
        """
        let run = try await reader(json: json).run(repository: "Datkep92/Apelin-2.0", runID: "44")
        #expect(run.conclusion == .failure)
        guard case .endedWithoutSuccess = CiRunLedger.decideRun(run, commit: commit) else {
            Issue.record("expected endedWithoutSuccess")
            return
        }
    }

    @Test
    func `a run GitHub does not have is refused as such`() async {
        let missing = reader(status: 404, json: "{}")
        var refusal: CiRunReadFailure?
        do {
            _ = try await missing.run(repository: "Datkep92/Apelin-2.0", runID: "999")
        } catch let failure as CiRunReadFailure {
            refusal = failure
        } catch {
            Issue.record("expected a CiRunReadFailure, got \(error)")
        }
        #expect(refusal == .noSuchRun("999"))
    }

    @Test
    func `a repository not named owner/name is refused before any request`() async {
        let unused = reader(json: "{}")
        var refusal: CiRunReadFailure?
        do {
            _ = try await unused.run(repository: "Apelin-2.0", runID: "1")
        } catch let failure as CiRunReadFailure {
            refusal = failure
        } catch {
            Issue.record("expected a CiRunReadFailure, got \(error)")
        }
        #expect(refusal == .badRepository("Apelin-2.0"))
    }

    @Test
    func `an answer naming no commit is refused rather than guessed`() async {
        let empty = reader(json: #"{"status":"completed","conclusion":"success"}"#)
        var refusal: CiRunReadFailure?
        do {
            _ = try await empty.run(repository: "Datkep92/Apelin-2.0", runID: "45")
        } catch let failure as CiRunReadFailure {
            refusal = failure
        } catch {
            Issue.record("expected a CiRunReadFailure, got \(error)")
        }
        #expect(refusal == .notRead("the answer names no commit"))
    }

    @Test
    func `a run of another commit proves nothing for this one`() {
        let run = CiRunRecord(
            runID: "46",
            headSHA: "1111111111111111111111111111111111111111",
            status: .finished,
            conclusion: .success,
        )
        guard case .anotherCommit = CiRunLedger.decideRun(run, commit: commit) else {
            Issue.record("expected anotherCommit")
            return
        }
    }
}
