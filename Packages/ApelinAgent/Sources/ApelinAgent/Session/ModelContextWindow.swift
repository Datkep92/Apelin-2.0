import ApelinProtocol
import Foundation
import KWWKAI

/// How many tokens a model may hold when neither kwwk's catalog nor the wire
/// says so.
///
/// kwwk sizes compaction from `Model.contextWindow`, and a model typed into an
/// OpenAI-compatible endpoint used to keep the 128k default however much the
/// endpoint really served. Two extras on the credential carry the answer:
///
/// - `contextWindow` — the sign-in field: what the reader declared for the
///   configuration, in tokens.
/// - `apelinContextWindows` — `{"<model id>": tokens}`, what the endpoint's
///   `/models` published when the model list was last read.
///
/// The published figure is per model and wins for its own model; the declared
/// one stands in for every model the endpoint said nothing about.
public enum ModelContextWindow {
    /// The extra discovery records the published windows under.
    public static let discoveredExtra = "apelinContextWindows"

    /// The extra the sign-in field's value is stored under, which is the
    /// field's own wire name.
    public static var declaredExtra: String {
        AgentSignInField.contextWindow.rawValue
    }

    /// The figures accepted, in tokens: below a few hundred is a typo, and no
    /// endpoint serves more than twenty million.
    public static let validRange = 1_024 ... 20_000_000

    /// A typed figure in tokens: `1000000`, `1m`, `256k`, `1 000 000`,
    /// `250k tokens`. Nil when what is left is not a plausible count.
    public static func parse(_ raw: String) -> Int? {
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
        guard !overflow, validRange.contains(tokens) else { return nil }
        return tokens
    }

    /// Whether a figure is one kwwk can be given.
    public static func valid(_ tokens: Int) -> Bool {
        validRange.contains(tokens)
    }

    /// What the reader declared for this configuration, if anything.
    public static func declared(in credentials: OAuthCredentials) -> Int? {
        guard case let .string(text)? = credentials.extras[declaredExtra] else { return nil }
        return parse(text)
    }

    /// The windows the endpoint published, by model ID.
    public static func windows(in credentials: OAuthCredentials) -> [String: Int] {
        guard case let .string(json)? = credentials.extras[discoveredExtra] else { return [:] }
        return decode(json)
    }

    /// The extras value for a discovery result: compact, keys sorted, so one
    /// unchanged list encodes to one unchanged string. Nil when there is
    /// nothing worth recording.
    public static func encoded(_ windows: [String: Int]) -> String? {
        let kept = windows.filter { !$0.key.isEmpty && $0.key.count <= 256 && valid($0.value) }
        guard !kept.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: kept, options: [.sortedKeys])
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func decode(_ json: String) -> [String: Int] {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        var windows: [String: Int] = [:]
        for (id, value) in object {
            guard let tokens = tokens(in: value) else { continue }
            windows[id] = tokens
        }
        return windows
    }

    /// One entry's figure: a whole number of tokens, or a string like `1m`.
    /// Public because the model list it comes from is read in another module.
    public static func tokens(in value: Any) -> Int? {
        if let number = value as? Int {
            return valid(number) ? number : nil
        }
        if let number = value as? Double {
            guard number.isFinite, number.magnitude < 1e12 else { return nil }
            let rounded = Int(number.rounded())
            return valid(rounded) ? rounded : nil
        }
        if let text = value as? String {
            return parse(text)
        }
        return nil
    }

    /// The model with the window that applies to it: the one published for
    /// its ID, else the one the configuration declares, else its own.
    public static func applying(to model: Model, credentials: OAuthCredentials) -> Model {
        if let tokens = windows(in: credentials)[model.id] {
            return applying(tokens, to: model)
        }
        guard let declared = declared(in: credentials) else { return model }
        return applying(declared, to: model)
    }

    /// The same model with this many tokens instead of the figure it came
    /// with. A model is a value: the resolution keeps its own copy.
    public static func applying(_ tokens: Int, to model: Model) -> Model {
        guard valid(tokens), tokens != model.contextWindow else { return model }
        var updated = model
        updated.contextWindow = tokens
        return updated
    }
}
