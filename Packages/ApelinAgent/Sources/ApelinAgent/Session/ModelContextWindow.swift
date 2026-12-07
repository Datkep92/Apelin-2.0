import ApelinProtocol
import Foundation
import KWWKAI

/// How many tokens a model may hold when neither kwwk's catalog, the wire nor
/// the endpoint's own refusal says so.
///
/// kwwk sizes compaction from `Model.contextWindow`, and a model typed into an
/// OpenAI-compatible endpoint used to keep the 128k default however much the
/// endpoint really served. Three extras on the credential carry the answer:
///
/// - `apelinLearnedWindows` — `{"<model id>": tokens}`, what the endpoint's own
///   refusal named when the conversation was too long for the real window. The
///   figure was paid for in a failed request, so it wins.
/// - `apelinTunedWindow` — the figure the reader set for this model under
///   Model Settings, which the app sends with the run. It stands above what the
///   endpoint published, which is often stale or generic, and below what a
///   refusal taught, which is what this endpoint really answers within.
/// - `apelinContextWindows` — `{"<model id>": tokens}`, what the endpoint's
///   `/models` published when the model list was last read.
/// - `contextWindow` — the sign-in field: what the reader declared for the
///   configuration, in tokens.
///
/// A figure is per model where it can be, and the declared one stands in for
/// every model nothing said anything about: learned, then published, then
/// declared, then the model's own stand-in. `source(for:)` says which of them
/// answered, so the app can mark a guess as one.
public enum ModelContextWindow {
    /// The extra the windows an endpoint's own refusal taught are kept under.
    public static let learnedExtra = "apelinLearnedWindows"

    /// The extra the figure the reader set for this model is kept under, on
    /// the copy of the sign-in one run reads: `AgentModelTuning` writes it,
    /// and nothing writes it back into the saved configuration.
    public static let tunedExtra = "apelinTunedWindow"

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

    /// Where a model's figure came from. The wire names are the cases' own
    /// strings, and a log line written before the source travelled reads as
    /// none of them.
    public enum Source: String, Sendable, Hashable, Codable {
        /// The endpoint's own refusal taught it (`limit(inMessage:)`).
        case learned
        /// The endpoint published it for the model's ID, or kwwk's catalog
        /// lists the model, whose figure is then its provider's.
        case provider
        /// The reader typed it for the configuration.
        case declared
        /// The model's own stand-in: nobody said what the window is.
        case fallback = "default"

        /// Whether the figure is a guess the footer marks with `~`.
        public var estimated: Bool {
            self == .declared || self == .fallback
        }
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

    /// The windows an endpoint's own refusal taught, by model ID.
    public static func learned(in credentials: OAuthCredentials) -> [String: Int] {
        guard case let .string(json)? = credentials.extras[learnedExtra] else { return [:] }
        return decode(json)
    }

    /// The window the reader set for the model this run carries, if any: one
    /// figure for the run, since the tuning travels with the model it was set
    /// for (`AgentModelTuning`).
    public static func tuned(in credentials: OAuthCredentials) -> Int? {
        guard case let .string(text)? = credentials.extras[tunedExtra] else { return nil }
        return parse(text)
    }

    /// The extras value for a discovery result or a learned figure: compact,
    /// keys sorted, so one unchanged list encodes to one unchanged string. Nil
    /// when there is nothing worth recording.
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

    /// The model with the window that applies to it: the one its own refusal
    /// taught, else the one the reader set for it, else the one published for
    /// its ID, else the one the configuration declares, else its own.
    public static func applying(to model: Model, credentials: OAuthCredentials) -> Model {
        if let tokens = learned(in: credentials)[model.id] {
            return applying(tokens, to: model)
        }
        if let tokens = tuned(in: credentials) {
            return applying(tokens, to: model)
        }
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

    /// Which of the figures `applying(to:credentials:)` used for this model,
    /// in the same order it looks. A model kwwk's catalog knows carries the
    /// catalog's own figure, which is its provider's and so not a guess.
    public static func source(for model: Model, credentials: OAuthCredentials?) -> Source {
        if let credentials {
            if learned(in: credentials)[model.id] != nil { return .learned }
            // The reader's own figure is a guess as much as one typed into the
            // sign-in, and is marked as one.
            if tuned(in: credentials) != nil { return .declared }
            if windows(in: credentials)[model.id] != nil { return .provider }
            if declared(in: credentials) != nil { return .declared }
        }
        return catalogLists(model) ? .provider : .fallback
    }

    /// Whether kwwk's catalog knows this model: its own registration's list, or
    /// a documented DeepSeek ID.
    static func catalogLists(_ model: Model) -> Bool {
        if ModelsCatalog.model(provider: model.provider, id: model.id) != nil { return true }
        guard model.provider == "deepseek" else { return false }
        return DeepSeekProvider.catalogModel(for: model.id) != nil
    }

    /// The window an endpoint's own refusal named — the figure the prompt
    /// exceeded, never the size of the prompt itself.
    ///
    /// The same words come back for other failures, so the rule is two-fold:
    /// the message has to read as a refusal to send something that long, and
    /// the number kept has to be the ceiling. A figure a provider means as
    /// "your prompt was this big" is never captured: a window learned from it
    /// would compact on every message and never grow again. Anything
    /// unrecognised answers nil and is left to the reader.
    public static func limit(inMessage message: String) -> Int? {
        let text = message.lowercased()
        guard refusalWords.contains(where: { text.contains($0) }) else { return nil }
        for pattern in limitPatterns {
            guard let captured = firstCapture(pattern, in: text) else { continue }
            let digits = captured.filter(\.isNumber)
            guard !digits.isEmpty, let tokens = Int(digits), valid(tokens) else { continue }
            return tokens
        }
        return nil
    }

    /// What providers say when the prompt is longer than the window.
    private static let refusalWords = [
        "context length", "context window", "context_length",
        "prompt is too long", "input is too long", "prompt too long",
        "input too long", "too many tokens", "maximum number of tokens",
        "exceeds the maximum", "reduce the length", "context size",
    ]

    /// Each pattern captures the ceiling a refusal named, in tokens.
    private static let limitPatterns = [
        // Anthropic: "prompt is too long: 213456 tokens > 200000 maximum"
        #"tokens\s*>\s*([0-9][0-9, _]*)\s*(?:maximum|max\b|tokens)"#,
        // OpenAI, OpenRouter, Groq: "maximum context length is 128000 tokens"
        #"maximum context length (?:is |of )?([0-9][0-9, _]*)"#,
        // Gemini: "exceeds the maximum number of tokens allowed (1048575)"
        #"maximum number of tokens(?: allowed)?\s*\(?([0-9][0-9, _]*)"#,
        // "context window of 200000" / "context length: 128000 tokens"
        #"(?:context length|context window|context size)\s*(?:is |of |: )?\s*([0-9][0-9, _]*)"#,
    ]

    /// The text the first capture group of `pattern` matched, if any.
    private static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex ..< text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1,
              let found = Range(match.range(at: 1), in: text)
        else { return nil }
        return String(text[found])
    }
}
