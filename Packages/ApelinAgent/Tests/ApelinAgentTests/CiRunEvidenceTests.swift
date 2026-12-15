// FORK-PERSONALISATION: IDE C6b — bài kiểm lượt chạy CI trong phần kiểm chứng (owner, 2026-12-15)
@testable import ApelinAgent
import Testing

@Suite("CI run as evidence")
struct CiRunEvidenceTests {
    private let commit = "8009a0b7d743d40808f31468f2aa960e510bc53c"

    private var evidence: ChangeEvidence {
        ChangeEvidence(commit: "8009a0b7d743d40808f31468f2aa960e510bc53c", ciRun: "49568536092", version: "0.4.203")
    }

    private func run(
        headSHA: String? = nil,
        status: CiRunRecord.Status = .finished,
        conclusion: CiRunRecord.Conclusion? = .success,
        artifactDigest: String = "abc123",
    ) -> CiRunRecord {
        CiRunRecord(
            runID: "49568536092",
            headSHA: headSHA ?? "8009a0b7d743d40808f31468f2aa960e510bc53c",
            status: status,
            conclusion: conclusion,
            artifacts: [CiArtifact(name: "apelin.deb", sha256: artifactDigest)],
        )
    }

    private func verify(checks: Bool = true, ci: CiRunRecord?, digest: String = "abc123") -> ChangeVerification {
        ChangeVerification.verify(
            files: ["Sources/Foo.swift"],
            evidence: evidence,
            checksPassed: checks,
            ci: ci,
            artifact: "apelin.deb",
            artifactDigest: digest,
        )
    }

    @Test
    func `a green run for this commit keeps a pass`() {
        #expect(verify(ci: run()).conclusion == .passed)
    }

    @Test
    func `no run read at all leaves the change unproven`() {
        let result = verify(ci: nil)
        #expect(result.conclusion == .insufficientEvidence)
        #expect(result.reasons.contains { $0.contains("no CI run") })
    }

    @Test
    func `a run cut from another commit proves nothing here`() {
        let result = verify(ci: run(headSHA: "1111111111111111111111111111111111111111"))
        #expect(result.conclusion == .insufficientEvidence)
    }

    @Test
    func `a run that failed fails the change and says so`() {
        let result = verify(ci: run(conclusion: .failure))
        #expect(result.conclusion == .failed)
        #expect(result.reasons.contains { $0.contains("without success") })
    }

    @Test
    func `a run still going proves nothing yet`() {
        #expect(verify(ci: run(status: .running, conclusion: nil)).conclusion == .insufficientEvidence)
    }

    @Test
    func `an artifact whose digest differs is not evidence`() {
        #expect(verify(ci: run(), digest: "deadbeef").conclusion == .insufficientEvidence)
    }

    @Test
    func `failing checks stay failed whatever the run says`() {
        #expect(verify(checks: false, ci: run()).conclusion == .failed)
    }

    @Test
    func `missing version is not lifted by a green run`() {
        let thin = ChangeEvidence(commit: commit, ciRun: "1", version: "")
        let result = ChangeVerification.verify(
            files: ["Sources/Foo.swift"],
            evidence: thin,
            checksPassed: true,
            ci: run(),
            artifact: "apelin.deb",
            artifactDigest: "abc123",
        )
        #expect(result.conclusion == .insufficientEvidence)
    }
}
