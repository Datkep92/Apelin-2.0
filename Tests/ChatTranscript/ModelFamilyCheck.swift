import ApelinProtocol
import Foundation

/// The family a model id is grouped under, however a provider spells it.
func checkModelFamily() {
    let expected: [(String, String)] = [
        ("claude-sonnet-4-5", "Claude"),
        ("anthropic/claude-3.5-haiku", "Claude"),
        ("us.anthropic.claude-opus-4-v1:0", "Claude"),
        ("deepseek-chat", "DeepSeek"),
        ("deepseek/deepseek-r1:free", "DeepSeek"),
        ("deepseek-r1-distill-llama-70b", "DeepSeek"),
        ("meta-llama/llama-4-scout", "Llama"),
        ("qwen3-coder-plus", "Qwen"),
        ("glm-4.6", "GLM"),
        ("kimi-k2-0905-preview", "Kimi"),
        ("gpt-5.1-codex", "GPT"),
        ("o3-mini", "GPT"),
        ("gemini-2.5-pro", "Gemini"),
        ("models/gemma-3-27b", "Gemma"),
        ("MiniMax-M2", "MiniMax"),
        ("hy4-flash-free", "Hunyuan"),
        ("relay/acme-fast", "Acme"),
        ("acme-large", "Acme"),
        ("1234", ModelFamily.other),
    ]
    for (model, family) in expected {
        let read = ModelFamily.name(of: model)
        precondition(read == family, "\(model) read as \(read), expected \(family)")
    }

    let groups = ModelFamily.grouped(["1234", "gpt-5", "claude-opus-4", "gpt-4o"]) { $0 }
    precondition(groups.map(\.family) == ["Claude", "GPT", ModelFamily.other], "\(groups.map(\.family))")
    precondition(groups[1].items == ["gpt-5", "gpt-4o"], "a group keeps the order it was given")

    func account(_ id: String, _ models: [String]) -> AgentAccount {
        AgentAccount(provider: .openAICompatible, id: id, method: .apiKey, signedIn: true, models: models)
    }
    let choices = ModelFamily.choices(of: "Claude", in: [
        account("a", ["claude-b", "gpt-5", "claude-a"]),
        account("b", ["claude-a", "claude-a"]),
    ])
    precondition(
        choices == [.init(model: "claude-a", servers: [0, 1]), .init(model: "claude-b", servers: [0])],
        "\(choices)",
    )

    print("ok: model ids group by family across providers and spellings")
}
