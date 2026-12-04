import ApelinProtocol
import Foundation

/// What the reader tuned for one model, kept on this device and sent with
/// every run that model answers: its context window, the endpoints its words
/// and its pictures go to, and the image model. One entry per model, so a
/// figure set for one never reaches another, and nothing is written into the
/// saved sign-in — the key, its configuration and every other model stay as
/// they were.
///
/// Keyed by the provider, the saved configuration and the model, which is
/// what `ComposerModelSelection` names.
enum ModelTuningStore {
    private static let key = "composer.modelTuning"

    static func tuning(for selection: ComposerModelSelection) -> AgentModelTuning? {
        guard let tuned = all()[identity(of: selection)], !tuned.isEmpty else { return nil }
        return tuned
    }

    /// Stores `tuning`, or forgets the model's entry when nothing is set.
    static func set(_ tuning: AgentModelTuning, for selection: ComposerModelSelection) {
        var map = all()
        if tuning.isEmpty {
            map.removeValue(forKey: identity(of: selection))
        } else {
            map[identity(of: selection)] = tuning
        }
        guard let data = try? JSONEncoder().encode(map) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func identity(of selection: ComposerModelSelection) -> String {
        [selection.provider.rawValue, selection.profileID ?? "", selection.model].joined(separator: "|")
    }

    private static func all() -> [String: AgentModelTuning] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let map = try? JSONDecoder().decode([String: AgentModelTuning].self, from: data)
        else { return [:] }
        return map
    }

    /// A context window the reader typed, in tokens: `1000000`, `1m`, `256k`,
    /// `1 000 000`. Nil when what is left is not a plausible count, so a typo
    /// is refused here instead of shrinking the model's window silently.
    static func parseWindow(_ raw: String) -> Int? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return nil }
        for word in ["tokens", "token", "context", "window"] {
            text = text.replacingOccurrences(of: word, with: "")
        }
        text = text.filter { !$0.isWhitespace && $0 != "_" && $0 != "," }
        guard !text.isEmpty else { return nil }
        var multiplier = 1
        if text.last == "k" {
            multiplier = 1_000
            text.removeLast()
        } else if text.last == "m" {
            multiplier = 1_000_000
            text.removeLast()
        }
        guard !text.isEmpty, text.allSatisfy(\.isNumber), let count = Int(text) else { return nil }
        let (tokens, overflow) = count.multipliedReportingOverflow(by: multiplier)
        guard !overflow, (1_024 ... 20_000_000).contains(tokens) else { return nil }
        return tokens
    }
}
