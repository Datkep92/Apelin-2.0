import ApelinCore
import ApelinProtocol
import Foundation

/// What a model's test button shows, without exposing the private record.
enum ModelProbeState: Equatable {
    case idle, probing, healthy, unhealthy
}

/// Tracks per-model health: the last time a saved key answered for a model.
///
/// Each model (identified by `ComposerModelSelection.retryKey`) has a status:
/// - `.healthy` — the last probe with the saved key succeeded
/// - `.unhealthy` — the last probe failed (bad key, timeout, HTTP error)
/// - `.probing` — probe in progress
///
/// Results survive app restarts (UserDefaults JSON).
final class ModelHealth: @unchecked Sendable {
    static let shared = ModelHealth()

    private let defaults = UserDefaults.standard
    private let storageKey = "wiki.qaq.apelin.modelHealth"
    private let lock = NSLock()

    /// Cache: key = retryKey, value = record
    private var cache: [String: Record] = [:]
    /// Consecutive failed probes per model. The agent's own choice rule reads
    /// this: a model that keeps failing is ruled out rather than tried again.
    // FORK-PERSONALISATION: IDE C5c — mạch thất bại liên tiếp (owner, 2026-12-16)
    private var failures: [String: Int] = [:]
    private let failuresKey = "wiki.qaq.apelin.modelHealthFailures"
    private var isDirty = false

    /// The folder the app and the agent worker share, set once by the app at
    /// launch from `DataFolder.app.root`. A build that compiles this file
    /// without the app's service layer leaves it unset, and then no snapshot is
    /// written: health stays in the app alone and no path is guessed.
    // FORK-PERSONALISATION: IDE C5c — bản chụp sức khoẻ model dùng chung (owner, 2026-12-16)
    nonisolated(unsafe) static var sharedRoot: URL?

    /// Where the agent reads health from, in that shared folder.
    static var sharedSnapshotURL: URL? {
        sharedRoot?
            .appendingPathComponent("Settings", isDirectory: true)
            .appendingPathComponent("model-health.json", isDirectory: false)
    }

    private init() { load() }

    // MARK: - Public API

    /// Shared key for a (provider, profileID, model) triple.
    static func makeRetryKey(provider: AgentProvider, profileID: String?, model: String) -> String {
        "\(provider.rawValue)|\(profileID ?? "")|\(model)"
    }

    /// Save a single probe result.
    func mark(healthy: Bool, retryKey: String, error: String?) {
        if healthy {
            markHealthy(retryKey)
        } else {
            markUnhealthy(retryKey, error: error)
        }
    }

    /// Current status of a model. nil = never probed.
    private func status(for retryKey: String) -> ModelHealthStatus? {
        lock.lock()
        defer { lock.unlock() }
        return cache[retryKey]?.status
    }

    /// Current status of a model, in a form the interface can draw.
    func state(for retryKey: String) -> ModelProbeState {
        switch status(for: retryKey) {
        case nil: .idle
        case .probing: .probing
        case .healthy: .healthy
        case .unhealthy: .unhealthy
        }
    }

    /// Whether a model is excluded from automatic fallback lists.
    func isExcluded(_ retryKey: String) -> Bool {
        guard let s = status(for: retryKey) else { return false }
        if case .unhealthy = s { return true }
        return false
    }

    /// Mark a model as currently being probed.
    func markProbing(_ retryKey: String) {
        set(.probing, for: retryKey)
    }

    /// Mark healthy and save.
    func markHealthy(_ retryKey: String) {
        set(.healthy, for: retryKey)
    }

    /// Mark unhealthy with error description and save.
    func markUnhealthy(_ retryKey: String, error: String?) {
        set(.unhealthy(failedAt: Date(), error: error), for: retryKey)
    }

    /// Clear all health records.
    func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        cache.removeAll()
        isDirty = true
        saveInternal()
    }

    /// Clear records for accounts whose id starts with accountID.
    func clear(accountIDs: [String]) {
        lock.lock()
        defer { lock.unlock() }
        for id in accountIDs {
            let prefix = "\(id)|"
            cache.keys.filter { $0.hasPrefix(prefix) }.forEach { cache.removeValue(forKey: $0) }
        }
        isDirty = true
        saveInternal()
    }

    /// All retryKeys that are currently unhealthy.
    var excludedKeys: [String] {
        lock.lock()
        defer { lock.unlock() }
        return cache.filter { _, rec in
            if case .unhealthy = rec.status { return true }
            return false
        }.map(\.key)
    }

    // MARK: - Health Check Run

    /// Probe all models from all accounts in the background.
    /// `onProgress` called on main with (retryKey, isHealthy, error) for each result.
    /// Runs entirely off-main using Task.detached.
    func runHealthCheck(
        accounts: [AgentAccount],
        onProgress: @escaping @MainActor (String, Bool, String?) -> Void,
        completion: @escaping @MainActor () -> Void
    ) {
        runHealthCheck(accounts: accounts, models: nil, onProgress: onProgress, completion: completion)
    }

    /// Probe the models of `accounts` in the background. When `models` is given,
    /// only those names are probed — and only for the accounts that serve them;
    /// when it is nil, every enabled model of every account is probed.
    func runHealthCheck(
        accounts: [AgentAccount],
        models: [String]?,
        onProgress: @escaping @MainActor (String, Bool, String?) -> Void,
        completion: @escaping @MainActor () -> Void
    ) {
        Task.detached { [weak self] in
            guard let self else { return }
            let candidates = self.buildCandidates(from: accounts, models: models)

            for (index, (account, model)) in candidates.enumerated() {
                let retryKey = Self.makeRetryKey(
                    provider: account.provider,
                    profileID: account.profileID,
                    model: model
                )

                // Mark probing
                await MainActor.run {
                    self.markProbing(retryKey)
                    onProgress(retryKey, true, nil)
                }

                let (healthy, error) = await self.probe(account: account, model: model)

                await MainActor.run {
                    if healthy {
                        self.markHealthy(retryKey)
                    } else {
                        self.markUnhealthy(retryKey, error: error)
                    }
                    onProgress(retryKey, healthy, error)
                }
            }

            await MainActor.run {
                NotificationCenter.default.post(
                    name: .modelHealthCheckDidFinish,
                    object: nil
                )
                completion()
            }
        }
    }

    /// Run a health check and post a notification when done.
    func runHealthCheck(accounts: [AgentAccount]) {
        runHealthCheck(accounts: accounts, models: nil)
    }

    /// Run a health check over the named models of `accounts` and post a
    /// notification when done.
    func runHealthCheck(accounts: [AgentAccount], models: [String]?) {
        Task.detached { [weak self] in
            guard let self else { return }
            let candidates = self.buildCandidates(from: accounts, models: models)

            for (account, model) in candidates {
                let retryKey = Self.makeRetryKey(
                    provider: account.provider,
                    profileID: account.profileID,
                    model: model
                )
                self.markProbing(retryKey)
                let (healthy, error) = await self.probe(account: account, model: model)
                if healthy {
                    self.markHealthy(retryKey)
                } else {
                    self.markUnhealthy(retryKey, error: error)
                }
            }

            await MainActor.run {
                NotificationCenter.default.post(
                    name: .modelHealthCheckDidFinish,
                    object: nil
                )
            }
        }
    }

    // MARK: - Private

    private struct Record: Codable {
        var status: ModelHealthStatus
        var lastProbedAt: Date
        var lastError: String?
    }

    private enum ModelHealthStatus: Codable {
        case healthy
        case unhealthy(failedAt: Date, error: String?)
        case probing
    }

    /// The (account, model) pairs to probe. When `models` is given, only those
    /// names appear — and only for the accounts that list them, so a key that
    /// does not serve a selected model is skipped rather than probed with a
    /// model id it does not know.
    private func buildCandidates(from accounts: [AgentAccount], models: [String]?) -> [(AgentAccount, String)] {
        let enabled = EnabledModels.accounts(from: accounts)
        guard let models, !models.isEmpty else {
            return enabled.flatMap { account in
                (account.models ?? []).map { model in (account, model) }
            }
        }
        let wanted = Set(models)
        return enabled.compactMap { account in
            let hit = (account.models ?? []).filter { wanted.contains($0) }
            return hit.isEmpty ? nil : hit.map { model in (account, model) }
        }.flatMap { $0 }
    }

    /// Send a lightweight probe request. Healthy = got any HTTP response.
    private func probe(account: AgentAccount, model: String) async -> (Bool, String?) {
        guard let baseURL = account.baseURL,
              let url = URL(string: "\(baseURL)/chat/completions")
        else {
            return (false, "Invalid base URL")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let body: [String: Any] = [
            "model": model,
            "max_tokens": 1,
            "messages": [],
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 5

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return (false, "Invalid response")
            }
            // Got a response — endpoint is reachable
            let healthy = (200..<300).contains(http.statusCode)
            if healthy {
                return (true, nil)
            } else {
                // Server responded but with error code: still reachable
                return (false, "HTTP \(http.statusCode)")
            }
        } catch let error as NSError {
            if error.domain == NSURLErrorDomain {
                switch error.code {
                case NSURLErrorTimedOut:
                    return (false, "Timeout")
                case NSURLErrorNotConnectedToInternet:
                    return (false, "No internet")
                case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost:
                    return (false, "Cannot connect")
                default:
                    return (false, "Network error")
                }
            }
            return (false, error.localizedDescription)
        }
    }

    // makeRetryKey is defined above (public static)

    private func set(_ status: ModelHealthStatus, for retryKey: String) {
        lock.lock()
        defer { lock.unlock() }
        cache[retryKey] = Record(status: status, lastProbedAt: Date(), lastError: nil)
        if case .unhealthy = status {
            // A model that is unhealthy now has failed at least once, even when
            // the count predates this counter: the choice rule reads it, and a
            // failure counted as none would let a failing model look usable.
            failures[retryKey] = max(1, (failures[retryKey] ?? 0) + 1)
        } else {
            failures[retryKey] = 0
        }
        isDirty = true
        saveInternal()
        saveFailures()
        writeSharedSnapshot()
    }

    private func saveFailures() {
        guard let data = try? JSONEncoder().encode(failures) else { return }
        defaults.set(data, forKey: failuresKey)
    }

    /// Writes what the agent may read about model health: the state of each
    /// model and how many times in a row it failed. Nothing else leaves the
    /// app — no key, no error text — and a write that fails only leaves the
    /// snapshot a little older.
    private func writeSharedSnapshot() {
        var models: [String: [String: Any]] = [:]
        for (key, record) in cache {
            let state: String
            switch record.status {
            case .healthy: state = "healthy"
            case .probing: state = "probing"
            case .unhealthy: state = "unhealthy"
            }
            models[key] = ["state": state, "failures": failures[key] ?? 0]
        }
        let snapshot: [String: Any] = [
            "updated": ISO8601DateFormatter().string(from: Date()),
            "models": models,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys]),
              let url = Self.sharedSnapshotURL
        else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true,
        )
        try? data.write(to: url, options: .atomic)
    }

    private func load() {
        lock.lock()
        defer { lock.unlock() }
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([String: Record].self, from: data) {
            cache = decoded
        }
        if let data = defaults.data(forKey: failuresKey),
           let decoded = try? JSONDecoder().decode([String: Int].self, from: data) {
            failures = decoded
        }
    }

    private func saveInternal() {
        let snapshot = cache
        lock.unlock()
        // Already unlocked; snapshot captured at lock time
        lock.lock()
        if let encoded = try? JSONEncoder().encode(snapshot) {
            defaults.set(encoded, forKey: storageKey)
        }
        isDirty = false
    }
}

// MARK: - Notification

extension Notification.Name {
    /// Posted when a single model health result arrives: userInfo["retryKey": String, "healthy": Bool].
    static let modelHealthDidUpdate = Notification.Name("wiki.qaq.apelin.modelHealthDidUpdate")
    /// Posted when the full health check run finishes.
    static let modelHealthCheckDidFinish = Notification.Name("wiki.qaq.apelin.modelHealthCheckDidFinish")
}
