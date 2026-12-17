// FORK-PERSONALISATION: model-families — một bộ chạy test model dùng chung (owner, 2026-12-18)
import ApelinProtocol
import UIKit

/// One model sent with one configuration's key.
struct ModelTestTarget: Sendable {
    let account: AgentAccount
    let model: String
}

/// Tests many models at once, each with the key saved in its configuration,
/// for every page that offers it: the picker, Quick Setup, Enable Models, the
/// composer's family menu and the sidebar.
///
/// Configurations run side by side and each one's models in turn, so one key
/// is never asked twice at once and a rate limit does not read as a broken
/// model.
@MainActor
enum ModelHealthRun {
    private(set) static var isRunning = false

    /// How many configurations are tested side by side.
    private static let width = 3

    struct Summary {
        var working = 0
        var failed: [String] = []
        /// Tests that reached no verdict.
        var untested = 0

        var message: String {
            var lines = [String(localized: "\(working) answered, \(failed.count) failed, \(untested) not tested.")]
            if !failed.isEmpty {
                var seen: Set<String> = []
                let names = failed.filter { seen.insert($0).inserted }
                lines.append(names.prefix(12).joined(separator: ", ") + (names.count > 12 ? "…" : ""))
            }
            return lines.joined(separator: "\n\n")
        }
    }

    /// Every enabled model of every signed-in configuration.
    static func targets(of accounts: [AgentAccount]) -> [ModelTestTarget] {
        EnabledModels.accounts(from: accounts).flatMap { account in
            (account.models ?? []).map { ModelTestTarget(account: account, model: $0) }
        }
    }

    /// Nil when a run is already going: a second one would test the same
    /// models twice.
    static func run(_ targets: [ModelTestTarget]) async -> Summary? {
        guard !isRunning else { return nil }
        isRunning = true
        defer {
            isRunning = false
            NotificationCenter.default.post(name: .modelHealthCheckDidFinish, object: nil)
        }
        var order: [String] = []
        var queues: [String: [ModelTestTarget]] = [:]
        for target in targets {
            let id = target.account.id
            if queues[id] == nil { order.append(id) }
            queues[id, default: []].append(target)
        }
        let waiting = order.compactMap { queues[$0] }
        var summary = Summary()
        var next = 0
        while next < waiting.count {
            let batch = waiting[next ..< min(next + width, waiting.count)]
            next += width
            let running = batch.map { queue in Task { @MainActor in await verdicts(of: queue) } }
            for task in running {
                for (model, healthy) in await task.value {
                    switch healthy {
                    case true?: summary.working += 1
                    case false?: summary.failed.append(model)
                    case nil: summary.untested += 1
                    }
                }
            }
        }
        return summary
    }

    private static func verdicts(of queue: [ModelTestTarget]) async -> [(String, Bool?)] {
        var results: [(String, Bool?)] = []
        for target in queue {
            let healthy = await ModelProbe.check(account: target.account, model: target.model)
            results.append((target.model, healthy))
        }
        return results
    }

    /// Runs `targets` and says how it went over `controller`.
    static func report(_ targets: [ModelTestTarget], from controller: UIViewController) {
        Task { @MainActor [weak controller] in
            guard let summary = await run(targets), let controller else { return }
            controller.presentNotice(title: "Check Complete", message: summary.message)
        }
    }
}
