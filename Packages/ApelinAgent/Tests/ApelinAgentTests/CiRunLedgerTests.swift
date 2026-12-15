// FORK-PERSONALISATION: IDE C6b — bài kiểm theo dõi lượt chạy CI (owner, 2026-12-15)
@testable import ApelinAgent
import Testing

@Suite("CI run ledger")
struct CiRunLedgerTests {
    private let commit = "8009a0b7d743d40808f31468f2aa960e510bc53c"

    private func run(
        headSHA: String? = nil,
        status: CiRunRecord.Status = .finished,
        conclusion: CiRunRecord.Conclusion? = .success,
        artifacts: [CiArtifact] = [CiArtifact(name: "apelin.deb", sha256: "ABC123")],
    ) -> CiRunRecord {
        CiRunRecord(
            runID: "49568536092",
            headSHA: headSHA ?? commit,
            status: status,
            conclusion: conclusion,
            artifacts: artifacts,
        )
    }

    @Test
    func `a green run for this commit offers an artifact whose digest matches`() {
        let result = CiRunLedger.decide(
            run(),
            commit: commit,
            artifact: "apelin.deb",
            expectedDigest: "abc123",
        )
        #expect(result == .readyToVerify(CiArtifact(name: "apelin.deb", sha256: "ABC123")))
    }

    @Test
    func `a run cut from another commit is never read as this tree's`() {
        let result = CiRunLedger.decide(
            run(headSHA: "1111111111111111111111111111111111111111"),
            commit: commit,
            artifact: "apelin.deb",
            expectedDigest: "abc123",
        )
        guard case .anotherCommit = result else {
            Issue.record("expected anotherCommit, got \(result)")
            return
        }
    }

    @Test
    func `a run still going offers nothing`() {
        let result = CiRunLedger.decide(
            run(status: .running, conclusion: nil),
            commit: commit,
            artifact: "apelin.deb",
            expectedDigest: "abc123",
        )
        guard case .stillRunning = result else {
            Issue.record("expected stillRunning, got \(result)")
            return
        }
    }

    @Test
    func `a run that failed offers nothing, even with a matching artifact`() {
        let result = CiRunLedger.decide(
            run(conclusion: .failure),
            commit: commit,
            artifact: "apelin.deb",
            expectedDigest: "abc123",
        )
        guard case .endedWithoutSuccess = result else {
            Issue.record("expected endedWithoutSuccess, got \(result)")
            return
        }
    }

    @Test
    func `an artifact whose digest differs is refused and named`() {
        let result = CiRunLedger.decide(
            run(),
            commit: commit,
            artifact: "apelin.deb",
            expectedDigest: "deadbeef",
        )
        guard case .artifactRejected(let why) = result else {
            Issue.record("expected artifactRejected, got \(result)")
            return
        }
        #expect(why.contains("apelin.deb"))
    }

    @Test
    func `an artifact the run does not hold is refused, listing what it does hold`() {
        let result = CiRunLedger.decide(
            run(),
            commit: commit,
            artifact: "other.deb",
            expectedDigest: "abc123",
        )
        guard case .artifactRejected(let why) = result else {
            Issue.record("expected artifactRejected, got \(result)")
            return
        }
        #expect(why.contains("apelin.deb"))
    }

    @Test
    func `a blank digest has nothing to check the bytes against`() {
        let result = CiRunLedger.decide(
            run(),
            commit: commit,
            artifact: "apelin.deb",
            expectedDigest: "   ",
        )
        guard case .artifactRejected = result else {
            Issue.record("expected artifactRejected, got \(result)")
            return
        }
    }

    @Test
    func `a short commit id names the same tree as the full one`() {
        #expect(CiRunLedger.sameCommit("8009a0b", commit))
        #expect(CiRunLedger.sameCommit(commit, "8009a0b"))
    }

    @Test
    func `a prefix shorter than seven characters is not taken as the same commit`() {
        #expect(!CiRunLedger.sameCommit("8009a0", commit))
    }

    @Test
    func `a blank commit matches nothing`() {
        #expect(!CiRunLedger.sameCommit("", commit))
        #expect(!CiRunLedger.sameCommit("   ", "   "))
    }
}
