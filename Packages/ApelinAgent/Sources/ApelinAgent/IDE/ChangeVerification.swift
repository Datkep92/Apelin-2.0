// FORK-PERSONALISATION: IDE C4a — kiem chung doc lap: quyet dinh bang bang chung, khong tin loi khai (owner, 2026-12-15)
import Foundation

/// The proof a change is done. Every field must be present for the change to
/// be called `passed`. `agreements` records claims that another person or
/// another model agreed; those are kept only so the reader can see them and
/// are never counted as evidence.
struct ChangeEvidence: Equatable, Sendable {
    var commit: String?
    var ciRun: String?
    var version: String?
    var agreements: [String]

    init(
        commit: String? = nil,
        ciRun: String? = nil,
        version: String? = nil,
        agreements: [String] = [],
    ) {
        self.commit = commit
        self.ciRun = ciRun
        self.version = version
        self.agreements = agreements
    }
}

/// How sure we are that a change is done.
enum ChangeConclusion: String, Equatable, Sendable {
    case passed
    case failed
    case insufficientEvidence
}

/// A decision with the reasons behind it and the evidence it actually used.
struct ChangeVerification: Equatable, Sendable {
    var conclusion: ChangeConclusion
    var reasons: [String]
    var evidenceUsed: ChangeEvidence
}

extension ChangeVerification {
    /// A pure decision: no disk, no network. A missing or blank piece of
    /// evidence, or an empty file list, always gives `insufficientEvidence`
    /// whatever the checks said. Agreement by another person or model is
    /// noted but never counted, so a change backed by that alone is still
    /// `insufficientEvidence`. A failing check is `failed` even when evidence
    /// is missing: a known error must never hide behind missing data.
    static func verify(
        files: [String],
        evidence: ChangeEvidence,
        checksPassed: Bool,
    ) -> ChangeVerification {
        func present(_ value: String?) -> Bool {
            guard let value else { return false }
            return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        var reasons: [String] = []
        var sufficient = true

        if files.isEmpty {
            reasons.append("no changed files were named")
            sufficient = false
        }
        if !present(evidence.commit) {
            reasons.append("no commit hash")
            sufficient = false
        }
        if !present(evidence.ciRun) {
            reasons.append("no CI run id")
            sufficient = false
        }
        if !present(evidence.version) {
            reasons.append("no version")
            sufficient = false
        }
        if !evidence.agreements.isEmpty {
            reasons.append("agreement by another person or model is not evidence")
        }

        let conclusion: ChangeConclusion
        if !checksPassed {
            // Mot loi da biet thi phai bao la khong dat, du bang chung con thieu:
            // noi "khong du bang chung" trong khi da co loi la che mat loi.
            reasons.append("verification checks failed")
            conclusion = .failed
        } else if !sufficient {
            conclusion = .insufficientEvidence
        } else {
            conclusion = .passed
        }

        return ChangeVerification(
            conclusion: conclusion,
            reasons: reasons,
            evidenceUsed: evidence,
        )
    }
}
