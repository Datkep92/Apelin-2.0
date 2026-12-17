// FORK-PERSONALISATION: model-families — phân loại model theo họ NCC (owner, 2026-12-18)
import ApelinProtocol
import Foundation

/// Which maker's line a model id belongs to — Claude, DeepSeek, GPT and so on —
/// read from the id alone, so one line served by several providers under
/// several spellings (`claude-sonnet-4`, `anthropic/claude-3.5-haiku`,
/// `us.anthropic.claude-opus-4`) is one group.
///
/// This file is compiled by the transcript tests too, so it imports nothing
/// but ApelinProtocol.
enum ModelFamily {
    /// The group of ids nothing can be read from.
    static let other = "Other"

    /// A family and the words that name it in an id. Order matters: a distil
    /// named after two lines (`deepseek-r1-distill-llama`) belongs to the
    /// first one listed here. A word matches the start of a token of the id,
    /// so `glm` matches `chatglm` only because that is listed too.
    private static let known: [(name: String, words: [String])] = [
        ("Claude", ["claude", "opus", "sonnet", "haiku"]),
        ("DeepSeek", ["deepseek"]),
        ("Gemini", ["gemini"]),
        ("Gemma", ["gemma", "codegemma"]),
        ("Qwen", ["qwen", "qwq", "qvq"]),
        ("GLM", ["glm", "chatglm"]),
        ("Kimi", ["kimi", "moonshot"]),
        ("MiniMax", ["minimax", "abab"]),
        ("Grok", ["grok"]),
        ("Llama", ["llama", "codellama"]),
        ("Mistral", ["mistral", "mixtral", "codestral", "devstral", "magistral", "ministral", "pixtral"]),
        ("GPT", ["gpt", "chatgpt", "codex", "o1", "o3", "o4", "dall"]),
        ("Doubao", ["doubao", "seed"]),
        ("Hunyuan", ["hunyuan", "hy3", "hy4"]),
        ("MiMo", ["mimo"]),
        ("Nemotron", ["nemotron"]),
        ("Phi", ["phi"]),
        ("Command", ["command"]),
    ]

    /// The family `model` belongs to. An id of no known line is grouped by its
    /// own first word, so its variants still sit together.
    static func name(of model: String) -> String {
        let tokens = model.lowercased()
            .split { !($0.isLetter || $0.isNumber) }
            .map(String.init)
        for family in known {
            let named = tokens.contains { token in
                family.words.contains { word in matches(token, word) }
            }
            if named { return family.name }
        }
        // The last path segment, so a router's `vendor/model` reads the model.
        let last = model.split(separator: "/").last.map(String.init) ?? model
        let stem = String(last.prefix { $0.isLetter })
        guard stem.count > 1 else { return other }
        return stem.prefix(1).uppercased() + stem.dropFirst().lowercased()
    }

    /// A token names a word when it is the word, or the word followed by a
    /// version number (`qwen3`, `llama4`). `o1` and its kind must be exact.
    private static func matches(_ token: String, _ word: String) -> Bool {
        if token == word { return true }
        guard token.hasPrefix(word), word.last?.isNumber == false else { return false }
        return token.dropFirst(word.count).first?.isNumber == true
    }

    /// `items` in one group per family: the groups by family name with `Other`
    /// last, each keeping the order its items came in.
    static func grouped<Item>(_ items: [Item], model: (Item) -> String) -> [(family: String, items: [Item])] {
        var groups: [String: [Item]] = [:]
        for item in items {
            groups[name(of: model(item)), default: []].append(item)
        }
        return groups.keys
            .sorted { left, right in
                if (left == other) != (right == other) { return right == other }
                return left.localizedStandardCompare(right) == .orderedAscending
            }
            .map { (family: $0, items: groups[$0] ?? []) }
    }

    /// One model of a family and the configurations that serve it, as indices
    /// into the list it was read from.
    struct Choice: Equatable {
        var model: String
        var servers: [Int]
    }

    /// Every model of `family` the configurations offer, each named once, by
    /// name. `accounts` are the enabled views the composer sends with.
    static func choices(of family: String, in accounts: [AgentAccount]) -> [Choice] {
        var servers: [String: [Int]] = [:]
        for (index, account) in accounts.enumerated() {
            for model in account.models ?? [] where name(of: model) == family {
                if servers[model]?.last != index {
                    servers[model, default: []].append(index)
                }
            }
        }
        return servers.keys
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { Choice(model: $0, servers: servers[$0] ?? []) }
    }
}
