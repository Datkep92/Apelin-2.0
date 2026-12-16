// FORK-PERSONALISATION: IDE C6b — theo dõi lượt chạy CI (owner, 2026-12-15)
import Foundation

/// One file a CI run published, with the digest the run recorded for it.
struct CiArtifact: Equatable, Sendable {
    var name: String
    /// sha256 as the run published it, lower or upper case.
    var sha256: String
    var sizeBytes: Int?

    init(name: String, sha256: String, sizeBytes: Int? = nil) {
        self.name = name
        self.sha256 = sha256
        self.sizeBytes = sizeBytes
    }
}

/// What a CI run says about itself. Pure data: nothing here talks to GitHub.
struct CiRunRecord: Equatable, Sendable {
    enum Status: String, Sendable {
        case queued
        case running
        case finished
    }

    enum Conclusion: String, Sendable {
        case success
        case failure
        case cancelled
        case skipped
    }

    var runID: String
    /// The commit the run was cut from, as the run reports it.
    var headSHA: String
    var workflow: String
    var status: Status
    /// Only a finished run has one.
    var conclusion: Conclusion?
    var artifacts: [CiArtifact]

    init(
        runID: String,
        headSHA: String,
        workflow: String = "CI",
        status: Status,
        conclusion: Conclusion? = nil,
        artifacts: [CiArtifact] = [],
    ) {
        self.runID = runID
        self.headSHA = headSHA
        self.workflow = workflow
        self.status = status
        self.conclusion = conclusion
        self.artifacts = artifacts
    }
}

/// What may be said about a run, and whether its artifact may be handed to a
/// verifier. Never an install: a matching digest says the bytes are the ones
/// the run published, not that the build is good.
enum CiRunDecision: Equatable, Sendable {
    /// The run is for another tree, so nothing it says applies here.
    case anotherCommit(String)
    /// It has not ended yet; the answer says which step it is in.
    case stillRunning(String)
    /// It ended without success, so its artifacts are not offered at all.
    case endedWithoutSuccess(String)
    /// The artifact matches the digest the run recorded: ready to verify.
    case readyToVerify(CiArtifact)
    /// The run ended green for this commit. What it published is a separate
    /// question, and nothing about an artifact is claimed here.
    case runVerified
    /// An artifact was looked for and refused, with the reason.
    case artifactRejected(String)
}

enum CiRunLedger {
    /// Decides from the run's own record. A run for a different commit is
    /// answered first, so a green run of someone else's tree is never read as
    /// this tree's. A run that is still going, or that ended without success,
    /// never yields an artifact. When the expected digest is blank there is
    /// nothing to check the bytes against, so the artifact is refused rather
    /// than trusted.
    static func decide(
        _ run: CiRunRecord,
        commit: String,
        artifact named: String,
        expectedDigest: String,
    ) -> CiRunDecision {
        guard sameCommit(run.headSHA, commit) else {
            return .anotherCommit("the run was cut from \(short(run.headSHA)), not \(short(commit))")
        }

        switch run.status {
        case .queued, .running:
            return .stillRunning("the run is \(run.status.rawValue)")
        case .finished:
            break
        }

        guard run.conclusion == .success else {
            let ended = run.conclusion?.rawValue ?? "no conclusion"
            return .endedWithoutSuccess("the run ended \(ended)")
        }

        guard let artifact = run.artifacts.first(where: { $0.name == named }) else {
            let held = run.artifacts.map(\.name).joined(separator: ", ")
            let heldText = held.isEmpty ? "it published none" : "it published \(held)"
            return .artifactRejected("the run has no artifact named \(named); \(heldText)")
        }

        let wanted = expectedDigest.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !wanted.isEmpty else {
            return .artifactRejected("no digest was recorded to check \(named) against")
        }
        let found = artifact.sha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard found == wanted else {
            return .artifactRejected("\(named) hashes to \(found), not \(wanted)")
        }

        return .readyToVerify(artifact)
    }

    /// The same reading, for a caller that asks only whether the run is green
    /// for the commit it names — no artifact, no digest, and so no claim that
    /// one was checked.
    static func decideRun(_ run: CiRunRecord, commit: String) -> CiRunDecision {
        guard sameCommit(run.headSHA, commit) else {
            return .anotherCommit("the run was cut from \(short(run.headSHA)), not \(short(commit))")
        }
        switch run.status {
        case .queued, .running:
            return .stillRunning("the run is \(run.status.rawValue)")
        case .finished:
            break
        }
        guard run.conclusion == .success else {
            let ended = run.conclusion?.rawValue ?? "no conclusion"
            return .endedWithoutSuccess("the run ended \(ended)")
        }
        return .runVerified
    }

    /// Whether two commit ids name the same tree, allowing a short id on
    /// either side — never for a shared prefix shorter than seven characters,
    /// which two unrelated commits could share.
    static func sameCommit(_ one: String, _ other: String) -> Bool {
        let a = one.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let b = other.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b { return true }
        let shortest = min(a.count, b.count)
        guard shortest >= 7 else { return false }
        return a.hasPrefix(b) || b.hasPrefix(a)
    }

    private static func short(_ commit: String) -> String {
        let trimmed = commit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "an unknown commit" }
        return String(trimmed.prefix(7))
    }
}
