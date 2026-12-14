@testable import ApelinAgent
import Testing

@Suite("Change verification")
struct ChangeVerificationTests {
    private static let files = ["Apelin/Interface/Chat.swift"]
    private static let evidence = ChangeEvidence(
        commit: "abc1234",
        ciRun: "ci-98765",
        version: "0.4.148",
    )

    @Test
    func `complete evidence with passing checks is passed`() {
        let result = ChangeVerification.verify(
            files: Self.files,
            evidence: Self.evidence,
            checksPassed: true,
        )
        #expect(result.conclusion == .passed)
        #expect(result.reasons.isEmpty)
        #expect(result.evidenceUsed == Self.evidence)
    }

    @Test
    func `a missing CI run id is insufficient evidence`() {
        let result = ChangeVerification.verify(
            files: Self.files,
            evidence: ChangeEvidence(commit: "abc1234", ciRun: nil, version: "0.4.148"),
            checksPassed: true,
        )
        #expect(result.conclusion == .insufficientEvidence)
        #expect(result.reasons.contains { $0.contains("CI run") })
    }

    @Test
    func `complete evidence with a failed check is failed`() {
        let result = ChangeVerification.verify(
            files: Self.files,
            evidence: Self.evidence,
            checksPassed: false,
        )
        #expect(result.conclusion == .failed)
        #expect(result.reasons.contains { $0.contains("checks failed") })
    }

    @Test
    func `an empty file list is insufficient evidence`() {
        let result = ChangeVerification.verify(
            files: [],
            evidence: Self.evidence,
            checksPassed: true,
        )
        #expect(result.conclusion == .insufficientEvidence)
        #expect(result.reasons.contains { $0.contains("no changed files") })
    }

    @Test
    func `insufficient evidence wins over a failed check`() {
        let result = ChangeVerification.verify(
            files: Self.files,
            evidence: ChangeEvidence(commit: "abc1234"),
            checksPassed: false,
        )
        #expect(result.conclusion == .insufficientEvidence)
    }

    @Test
    func `agreement alone never passes`() {
        let result = ChangeVerification.verify(
            files: Self.files,
            evidence: ChangeEvidence(agreements: ["another person agreed", "another model agreed"]),
            checksPassed: true,
        )
        #expect(result.conclusion == .insufficientEvidence)
        #expect(result.reasons.contains { $0.contains("not evidence") })
    }

    @Test
    func `a blank evidence field is treated as missing`() {
        let result = ChangeVerification.verify(
            files: Self.files,
            evidence: ChangeEvidence(commit: "  ", ciRun: "ci-98765", version: "0.4.148"),
            checksPassed: true,
        )
        #expect(result.conclusion == .insufficientEvidence)
    }
}

extension ChangeVerificationTests {
    @Test
    func `a failed check is failed even when evidence is missing`() {
        let result = ChangeVerification.verify(
            files: ["Apelin/Interface/Chat.swift"],
            evidence: ChangeEvidence(commit: "abc1234", ciRun: nil, version: "0.4.148"),
            checksPassed: false,
        )
        #expect(result.conclusion == .failed)
        #expect(result.reasons.contains { $0.contains("checks failed") })
    }
}
