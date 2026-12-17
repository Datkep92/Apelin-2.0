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
    private var beforeProbe: [String: Record] = [:]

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

    /// Mark a model as currently being probed, keeping what it was before so a
    /// test that reaches no verdict can put it back.
    func markProbing(_ retryKey: String) {
        lock.lock()
        if let record = cache[retryKey], record.status != .probing {
            beforeProbe[retryKey] = record
        }
        lock.unlock()
        set(.probing, for: retryKey)
    }

    // FORK-PERSONALISATION: model-families — test không có kết luận thì không bôi đỏ model
    /// A test that never got an answer about the model (the app could not
    /// reach the account worker, say): the model goes back to what it was.
    func discardProbe(_ retryKey: String) {
        lock.lock()
        defer { lock.unlock() }
        guard cache[retryKey]?.status == .probing else { return }
        cache[retryKey] = beforeProbe.removeValue(forKey: retryKey)
        saveInternal()
        writeSharedSnapshot()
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
        failures.removeAll()
        saveInternal()
        saveFailures()
        writeSharedSnapshot()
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

    // MARK: - Private

    private struct Record: Codable {
        var status: ModelHealthStatus
        var lastProbedAt: Date
        var lastError: String?
    }

    private enum ModelHealthStatus: Codable, Equatable {
        case healthy
        case unhealthy(failedAt: Date, error: String?)
        case probing
    }

    private func set(_ status: ModelHealthStatus, for retryKey: String) {
        lock.lock()
        defer { lock.unlock() }
        cache[retryKey] = Record(status: status, lastProbedAt: Date(), lastError: nil)
        switch status {
        case .unhealthy:
            // A model that is unhealthy now has failed at least once, even when
            // the count predates this counter: the choice rule reads it, and a
            // failure counted as none would let a failing model look usable.
            failures[retryKey] = max(1, (failures[retryKey] ?? 0) + 1)
        case .healthy:
            failures[retryKey] = 0
        case .probing:
            // Asking is not an answer: the run of failures stands until one.
            break
        }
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
            // A test cut off by the app closing never ends: read as untested,
            // or its button would refuse to run it ever again.
            cache = decoded.filter { $0.value.status != .probing }
        }
        if let data = defaults.data(forKey: failuresKey),
           let decoded = try? JSONDecoder().decode([String: Int].self, from: data) {
            failures = decoded
        }
    }

    /// Called with `lock` held.
    private func saveInternal() {
        if let encoded = try? JSONEncoder().encode(cache) {
            defaults.set(encoded, forKey: storageKey)
        }
    }
}

// MARK: - Notification

extension Notification.Name {
    /// Posted when a single model health result arrives: userInfo["retryKey": String, "healthy": Bool].
    static let modelHealthDidUpdate = Notification.Name("wiki.qaq.apelin.modelHealthDidUpdate")
    /// Posted when the full health check run finishes.
    static let modelHealthCheckDidFinish = Notification.Name("wiki.qaq.apelin.modelHealthCheckDidFinish")
}
