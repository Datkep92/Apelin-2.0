// FORK-PERSONALISATION: IDE C6b — lượt chạy CI góp vào phần kiểm chứng (owner, 2026-12-15)
import Foundation

extension ChangeVerification {
    /// The same decision, with the CI run itself read rather than taken on the
    /// word of a run id. A run that was cut from another commit, that is still
    /// going, or whose artifact was refused leaves the change unproven; a run
    /// that ended badly fails it, because a known failure must not hide behind
    /// missing evidence. Only a green run for this commit, publishing the
    /// artifact that hashes to the expected digest, leaves `passed` standing.
    ///
    /// Nothing here can raise a conclusion: the plain `verify` decides first,
    /// and this only lowers it — and never to `passed`.
    static func verify(
        files: [String],
        evidence: ChangeEvidence,
        checksPassed: Bool,
        ci: CiRunRecord?,
        artifact: String,
        artifactDigest: String,
    ) -> ChangeVerification {
        let base = verify(files: files, evidence: evidence, checksPassed: checksPassed)
        guard let ci else {
            return lower(base, to: .insufficientEvidence, because: "no CI run was read")
        }

        let decision = CiRunLedger.decide(
            ci,
            commit: evidence.commit ?? "",
            artifact: artifact,
            expectedDigest: artifactDigest,
        )
        switch decision {
        case .readyToVerify, .runVerified:
            return base
        case .endedWithoutSuccess(let why):
            return lower(base, to: .failed, because: "the run ended without success: \(why)")
        case .anotherCommit(let why), .stillRunning(let why), .artifactRejected(let why):
            return lower(base, to: .insufficientEvidence, because: why)
        }
    }

    /// `base` with its conclusion lowered, and the reason written down. A
    /// conclusion is never lifted: evidence that was insufficient stays so even
    /// when the thing being pointed at is fine.
    private static func lower(
        _ base: ChangeVerification,
        to conclusion: ChangeConclusion,
        because reason: String,
    ) -> ChangeVerification {
        var reasons = base.reasons
        reasons.append(reason)
        let kept = rank(base.conclusion) >= rank(conclusion) ? base.conclusion : conclusion
        return ChangeVerification(conclusion: kept, reasons: reasons, evidenceUsed: base.evidenceUsed)
    }

    /// How much a conclusion says, so the weaker of two can be kept: a known
    /// failure outranks missing evidence, which outranks a pass.
    private static func rank(_ conclusion: ChangeConclusion) -> Int {
        switch conclusion {
        case .failed: return 2
        case .insufficientEvidence: return 1
        case .passed: return 0
        }
    }
}
