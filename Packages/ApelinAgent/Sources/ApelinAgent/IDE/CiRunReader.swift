// FORK-PERSONALISATION: IDE C6b — đọc lượt chạy CI thật thay vì tin lời khai (owner, 2026-12-16)
import Foundation

/// Why a CI run could not be read, or why what came back is not proof.
enum CiRunReadFailure: Error, Equatable, Sendable {
    /// The repository was not named as `owner/name`.
    case badRepository(String)
    /// The address or the answer was not usable; the reason is safe to show.
    case notRead(String)
    /// A run id was named but GitHub has no such run.
    case noSuchRun(String)
}

/// Reads one workflow run from GitHub's public API, so a run id the model
/// names is checked against what really happened rather than believed. It
/// reads only: no token, no write, and nothing of the user's is sent beyond
/// the repository and run ids they already named.
struct CiRunReader: Sendable {
    /// Where a request goes and what comes back, so a test needs no network.
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    var transport: Transport
    var session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
        transport = { request in try await session.data(for: request) }
    }

    init(transport: @escaping Transport) {
        session = .shared
        self.transport = transport
    }

    /// The run as GitHub reports it: which commit it was cut from, whether it
    /// has ended and how. Its `artifacts` are left empty: what a run published
    /// is a separate question, and the ledger refuses a digest it was not
    /// given, so nothing is claimed here that was not read.
    func run(repository: String, runID: String) async throws -> CiRunRecord {
        let parts = repository.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 2 else { throw CiRunReadFailure.badRepository(repository) }
        let trimmed = runID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.allSatisfy(\.isNumber) else {
            throw CiRunReadFailure.noSuchRun(runID)
        }
        guard let url = URL(string: "https://api.github.com/repos/\(parts[0])/\(parts[1])/actions/runs/\(trimmed)")
        else { throw CiRunReadFailure.notRead("the address would not form") }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch {
            throw CiRunReadFailure.notRead("the request failed")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { throw CiRunReadFailure.noSuchRun(trimmed) }
        guard status == 200 else { throw CiRunReadFailure.notRead("GitHub answered \(status)") }

        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let head = object["head_sha"] as? String,
            !head.isEmpty
        else { throw CiRunReadFailure.notRead("the answer names no commit") }

        let rawStatus = (object["status"] as? String) ?? ""
        let runStatus: CiRunRecord.Status
        switch rawStatus {
        case "queued", "requested", "pending", "waiting":
            runStatus = .queued
        case "in_progress":
            runStatus = .running
        case "completed":
            runStatus = .finished
        default:
            throw CiRunReadFailure.notRead("the answer names no status")
        }

        let conclusion: CiRunRecord.Conclusion?
        switch (object["conclusion"] as? String) ?? "" {
        case "success": conclusion = .success
        case "failure", "timed_out", "startup_failure", "action_required": conclusion = .failure
        case "cancelled": conclusion = .cancelled
        case "skipped", "neutral", "stale": conclusion = .skipped
        default: conclusion = nil
        }

        return CiRunRecord(
            runID: trimmed,
            headSHA: head,
            workflow: (object["name"] as? String) ?? "",
            status: runStatus,
            conclusion: runStatus == .finished ? conclusion : nil,
        )
    }
}
