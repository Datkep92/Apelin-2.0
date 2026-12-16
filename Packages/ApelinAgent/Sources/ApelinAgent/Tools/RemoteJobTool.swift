// FORK-PERSONALISATION: IDE C6a — cong cu ghi va doc so viec gui sang may khac (owner, 2026-12-16)
import Foundation

/// What `apelin_remote_jobs` answers with: the entries it holds, and what may
/// be done about one of them.
struct RemoteJobReport: Encodable {
    var action: String
    var entries: [RemoteJobEntry]?
    var decision: String?
    var reason: String?
    var note: String?
}

/// The store the session keeps remote jobs in: one file beside the background
/// jobs, so a job handed to another machine is still accounted for after the
/// app is restarted.
enum RemoteJobTool {
    static var store: RemoteJobStore {
        RemoteJobStore(directory: ApelinDataRoot.current.url.appendingPathComponent("remote-jobs", isDirectory: true))
    }

    /// Reads one of the words a caller may name for a phase.
    static func phase(_ raw: String?) -> RemoteJobEntry.Phase? {
        guard let raw else { return nil }
        return RemoteJobEntry.Phase(rawValue: raw)
    }

    /// Decides what may be done about an entry, from the record alone. `readOnly`
    /// says whether the job changes nothing on the far end, which is what makes
    /// sending it again safe.
    static func decide(_ entry: RemoteJobEntry, readOnly: Bool) -> (word: String, reason: String) {
        let decision = RemoteJobLedger.decide(entry, readOnly: readOnly)
        switch decision {
        case .succeeded:
            return ("succeeded", "an exit code of zero came back with its log")
        case let .failed(exitCode):
            return ("failed", exitCode.map { "it finished with exit code \($0)" } ?? "it finished without an exit code")
        case let .askBeforeReplaying(why):
            return ("ask-before-replaying", why)
        case let .reconcileOnly(why):
            return ("reconcile-only", why)
        }
    }
}
