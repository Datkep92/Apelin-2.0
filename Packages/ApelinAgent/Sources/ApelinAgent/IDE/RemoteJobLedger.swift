// FORK-PERSONALISATION: IDE C6a — so viec gui sang may khac (owner, 2026-12-15)
import Foundation

/// One job handed to another machine — the Windows companion today — kept
/// with everything needed to say later which tree it was cut from and what it
/// actually returned. Pure data: nothing here reads disk or a network.
struct RemoteJobEntry: Codable, Equatable, Sendable {
    /// Where a job has got to, as far as this machine has been told.
    enum Phase: String, Codable, Sendable, CaseIterable {
        /// Handed over; the far end has not said it started.
        case sent
        /// The far end said it started.
        case running
        /// An answer came back: an exit code and, when there was one, a log.
        case finished
        /// The connection dropped. What the far end did meanwhile is not
        /// known and must never be read as a success.
        case unknown

        /// Reads a phase written by another build. A word this build does not
        /// know is `unknown` — something happened that is not understood here,
        /// and that is never read as finished or as a success.
        init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = Self(rawValue: raw) ?? .unknown
        }
    }

    /// The id the far end gave the job.
    var id: String
    /// The project whose files the job touched.
    var project: String
    /// The commit or release the job was cut from.
    var revision: String
    /// sha256 of exactly what was sent, so a result can be tied to it.
    var inputDigest: String
    var phase: Phase
    var exitCode: Int?
    var logPath: String?
    var artifactDigest: String?

    init(
        id: String,
        project: String,
        revision: String,
        inputDigest: String,
        phase: Phase = .sent,
        exitCode: Int? = nil,
        logPath: String? = nil,
        artifactDigest: String? = nil,
    ) {
        self.id = id
        self.project = project
        self.revision = revision
        self.inputDigest = inputDigest
        self.phase = phase
        self.exitCode = exitCode
        self.logPath = logPath
        self.artifactDigest = artifactDigest
    }
}

/// What may be done about a job after the connection came back.
enum RemoteJobDecision: Equatable, Sendable {
    /// An exit code of zero came back with its log: the job really finished.
    case succeeded
    /// It finished and failed. `exitCode` is nil when the far end gave none.
    case failed(exitCode: Int?)
    /// Nothing was changed on the far end, so sending it again is allowed —
    /// after the user is asked, because it is their machine and their time.
    case askBeforeReplaying(String)
    /// It may already have happened. Ask the far end what it did; never send
    /// it again on this machine's own decision.
    case reconcileOnly(String)
}

enum RemoteJobLedger {
    /// Decides from the record alone. `readOnly` says what the job does on the
    /// far end: a check or a test run changes nothing there, so it can be sent
    /// again once the connection is back; anything else may already have run
    /// and is only reconciled.
    ///
    /// A blank revision or input digest makes the record useless for tying a
    /// result to a tree, so it is reconciled rather than trusted. A finished
    /// job with an exit code of zero and no log is not called a success: the
    /// log is what proves the far end ran it.
    static func decide(_ entry: RemoteJobEntry, readOnly: Bool) -> RemoteJobDecision {
        guard present(entry.revision), present(entry.inputDigest) else {
            return .reconcileOnly("the job's record does not say which tree it was cut from")
        }

        switch entry.phase {
        case .finished:
            guard let code = entry.exitCode else {
                return .reconcileOnly("it finished without an exit code")
            }
            guard code != 0 else {
                guard present(entry.logPath) else {
                    return .reconcileOnly("it finished without a log to show it ran")
                }
                return .succeeded
            }
            return .failed(exitCode: code)
        case .sent:
            return readOnly
                ? .askBeforeReplaying("it had not started, and it changes nothing on the far end")
                : .reconcileOnly("it had not started, but it may change the far end")
        case .running:
            return readOnly
                ? .askBeforeReplaying("it only reads, so running it again is safe")
                : .reconcileOnly("it was running and may already have changed the far end")
        case .unknown:
            return readOnly
                ? .askBeforeReplaying("nothing is known about it, but it only reads")
                : .reconcileOnly("nothing is known about it; it may already have run")
        }
    }

    /// Whether an answer that came back belongs to `entry`. A result from
    /// another run, another tree or another hand-over is refused rather than
    /// written into this record.
    static func accepts(id: String, revision: String, inputDigest: String, for entry: RemoteJobEntry) -> Bool {
        present(id) && present(revision) && present(inputDigest)
            && id == entry.id
            && revision == entry.revision
            && inputDigest == entry.inputDigest
    }

    private static func present(_ value: String?) -> Bool {
        guard let value else { return false }
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
