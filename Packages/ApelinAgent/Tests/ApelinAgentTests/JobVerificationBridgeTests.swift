// FORK-PERSONALISATION: IDE C6d — cau noi ban ghi viec voi kiem chung (owner, 2026-12-15)
@testable import ApelinAgent
import Testing

@Suite("Job verification bridge")
struct JobVerificationBridgeTests {
    private static let files = ["Apelin/Interface/Chat.swift"]

    private static let fullEvidence = BackgroundJobRecord.Evidence(
        commit: "abc1234",
        ciRun: "ci-98765",
        version: "0.4.148",
    )

    private func record(
        status: BackgroundJobRecord.Status = .done,
        evidence: BackgroundJobRecord.Evidence = JobVerificationBridgeTests.fullEvidence,
    ) -> BackgroundJobRecord {
        BackgroundJobRecord(status: status, evidence: evidence)
    }

    @Test
    func `a done record with full evidence and passing checks is passed`() {
        let result = JobVerificationBridge.verify(
            record: record(),
            files: Self.files,
            checksPassed: true,
        )
        #expect(result.conclusion == .passed)
        #expect(result.reasons.isEmpty)
        #expect(result.evidenceUsed == ChangeEvidence(commit: "abc1234", ciRun: "ci-98765", version: "0.4.148"))
    }

    @Test
    func `a failed record is not passed even with full evidence`() {
        let result = JobVerificationBridge.verify(
            record: record(status: .failed),
            files: Self.files,
            checksPassed: true,
        )
        #expect(result.conclusion == .failed)
        #expect(result.reasons.contains { $0.contains("status is failed") })
    }

    @Test
    func `a record missing the CI run is insufficient evidence`() {
        let result = JobVerificationBridge.verify(
            record: record(
                evidence: BackgroundJobRecord.Evidence(commit: "abc1234", ciRun: nil, version: "0.4.148"),
            ),
            files: Self.files,
            checksPassed: true,
        )
        #expect(result.conclusion == .insufficientEvidence)
        #expect(result.reasons.contains { $0.contains("CI run") })
    }

    @Test
    func `a done record with a failed check is failed`() {
        let result = JobVerificationBridge.verify(
            record: record(),
            files: Self.files,
            checksPassed: false,
        )
        #expect(result.conclusion == .failed)
        #expect(result.reasons.contains { $0.contains("checks failed") })
    }

    @Test
    func `a record missing the commit is insufficient evidence`() {
        let result = JobVerificationBridge.verify(
            record: record(
                evidence: BackgroundJobRecord.Evidence(commit: nil, ciRun: "ci-98765", version: "0.4.148"),
            ),
            files: Self.files,
            checksPassed: true,
        )
        #expect(result.conclusion == .insufficientEvidence)
        #expect(result.reasons.contains { $0.contains("commit") })
    }

    @Test
    func `a record missing the version is insufficient evidence`() {
        let result = JobVerificationBridge.verify(
            record: record(
                evidence: BackgroundJobRecord.Evidence(commit: "abc1234", ciRun: "ci-98765", version: nil),
            ),
            files: Self.files,
            checksPassed: true,
        )
        #expect(result.conclusion == .insufficientEvidence)
        #expect(result.reasons.contains { $0.contains("version") })
    }

    @Test
    func `a failed record wins over missing evidence`() {
        let result = JobVerificationBridge.verify(
            record: record(status: .failed, evidence: BackgroundJobRecord.Evidence()),
            files: Self.files,
            checksPassed: true,
        )
        #expect(result.conclusion == .failed)
        #expect(result.reasons.contains { $0.contains("status is failed") })
    }
}
