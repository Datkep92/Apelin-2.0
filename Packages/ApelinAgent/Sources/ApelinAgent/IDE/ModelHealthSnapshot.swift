// FORK-PERSONALISATION: IDE C5c — đọc sức khoẻ model app ghi ra chỗ dùng chung (owner, 2026-12-16)
import Foundation

/// What the app knows about model health, read from the snapshot it writes
/// into the folder both processes share. Reads only: the agent never writes
/// this file and never probes a model through it.
enum ModelHealthSnapshot {
    /// The file the app writes: `<data root>/Settings/model-health.json`.
    static var url: URL {
        ApelinDataRoot.current.url
            .appendingPathComponent("Settings", isDirectory: true)
            .appendingPathComponent("model-health.json", isDirectory: false)
    }

    private struct Snapshot: Decodable {
        struct Entry: Decodable {
            var state: String
            var failures: Int?
        }

        var models: [String: Entry]?
    }

    /// The candidates the choice rule reads, in a stable order so the same
    /// snapshot always gives the same answer. No snapshot yet reads as none:
    /// an unprobed model is not evidence, and nothing is invented.
    static func candidates(at file: URL? = nil) -> [ModelCandidate] {
        let source = file ?? url
        guard
            let data = try? Data(contentsOf: source),
            let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
            let models = snapshot.models
        else { return [] }
        return models.keys.sorted().map { key in
            let entry = models[key]
            return ModelCandidate(
                name: key,
                answeredMostRecently: entry?.state == "healthy",
                consecutiveFailures: entry?.failures ?? 0,
            )
        }
    }
}

extension ModelHealthSnapshot {
    /// A short sentence for why a model was chosen, for a report the user reads.
    static func word(_ reason: ModelChoiceReason) -> String {
        switch reason {
        case .noCandidates: return "no model has been tested yet"
        case .failuresAtOrAboveThreshold: return "every model has failed too many times in a row"
        case .neverFailed: return "the model that has never failed"
        case .bestAmongEligible: return "the best of the models still usable"
        }
    }

    /// A short sentence for why no model could be chosen.
    static func word(_ refusal: ModelChoiceRefusal) -> String {
        switch refusal {
        case .emptyList: return "no model has been tested yet"
        case .allEliminated: return "every model has failed too many times in a row"
        }
    }
}
