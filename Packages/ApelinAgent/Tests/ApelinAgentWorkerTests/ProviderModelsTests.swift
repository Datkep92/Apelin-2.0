import ApelinAgent
@testable import ApelinAgentWorker
import ApelinProtocol
import Foundation
import KWWKAI
import Testing

struct ProviderModelsTests {
    @Test
    func `DeepSeek offers its own models and discovery with only an API key`() throws {
        let key = OAuthCredentials(access: "key", refresh: "", expires: .max)
        #expect(ProviderModels.list(.deepSeek, credentials: key) == ["deepseek-flash", "deepseek-v4-pro"])
        #expect(ProviderModels.reasoningEfforts(.deepSeek, credentials: key)["deepseek-flash"]?.contains(.high) == true)
        let request = try #require(ProviderModels.modelRequest(.deepSeek, credentials: key))
        #expect(request.url?.absoluteString == "https://api.deepseek.com/models")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer key")
        #expect(try AgentWorker.provider(.init(provider: .deepSeek)) == .stored(storeID: CredentialProviderID.deepSeek, model: nil))
    }

    @Test
    func `DeepSeek's Anthropic endpoint lists its real models, not Claude aliases`() {
        let credentials = OAuthCredentials(access: "test", refresh: "", expires: .max, extras: [
            "baseUrl": .string("https://api.deepseek.com/anthropic"),
        ])
        #expect(ProviderModels.list(.anthropic, credentials: credentials) == ["deepseek-flash", "deepseek-v4-pro"])
    }

    @Test
    func `DeepSeek reasoning levels come from kwwk, while unknown models have no guessed capability`() {
        let credentials = OAuthCredentials(access: "test", refresh: "", expires: .max, extras: [
            "baseUrl": .string("https://api.deepseek.com/anthropic"),
        ])
        let efforts = ProviderModels.reasoningEfforts(.anthropic, credentials: credentials)
        #expect(efforts["deepseek-v4-pro"]?.contains(.high) == true)
        #expect(efforts["custom-unknown"] == nil)
        // Every model the catalog names has an entry, even one that does not
        // reason: that `off` is what tells it apart from a model the catalog
        // says nothing about, the one Apelin assumes levels for.
        #expect(efforts.values.allSatisfy { !$0.isEmpty }, "\(efforts)")
    }

    @Test
    func `Codex models offer the tiers kwwk's catalog lists, and other providers none`() {
        let subscription = OAuthCredentials(access: "test", refresh: "", expires: .max)
        let tiers = ProviderModels.serviceTiers(.openAICodex, credentials: subscription)
        #expect(tiers["gpt-6.1-sol"] == [.priority, .ultrafast])
        #expect(tiers["gpt-6-sol"] == [.priority])
        let deepSeek = OAuthCredentials(access: "test", refresh: "", expires: .max, extras: [
            "baseUrl": .string("https://api.deepseek.com/anthropic"),
        ])
        #expect(ProviderModels.serviceTiers(.anthropic, credentials: deepSeek).isEmpty)
    }

    @Test
    func `a similarly named host does not receive DeepSeek's mapping`() {
        let credentials = OAuthCredentials(access: "test", refresh: "", expires: .max, extras: [
            "baseUrl": .string("https://api.deepseek.com.example.org/anthropic"),
        ])
        #expect(!ProviderModels.isDeepSeek(credentials))
    }

    @Test
    func `a configured custom model remains selectable`() {
        let credentials = OAuthCredentials(access: "test", refresh: "", expires: .max, extras: [
            "baseUrl": .string("https://example.invalid/v1"), "defaultModel": .string("custom-model"),
        ])
        #expect(ProviderModels.list(.openAICompatible, credentials: credentials) == ["custom-model"])
    }

    @Test
    func `a provider without model discovery keeps the typed ID and still accepts manual entry`() throws {
        let credentials = OAuthCredentials(access: "k", refresh: "", expires: .max, extras: [
            "baseUrl": .string("https://llm.example.invalid/v1"), "defaultModel": .string("my-model"),
        ])
        #expect(ProviderModels.configuredModelIDs(credentials) == ["my-model"])
        #expect(AccountDesk.modelListFallback(for: credentials).discoveryFailed)
        #expect(AccountDesk.modelListFallback(for: credentials).models == ["my-model"])
        let withoutModel = OAuthCredentials(access: "k", refresh: "", expires: .max)
        #expect(ProviderModels.configuredModelIDs(withoutModel).isEmpty)
        #expect(AccountDesk.modelListFallback(for: withoutModel).models.isEmpty)
        let fallback = try JSONDecoder().decode(
            AgentModelListResponse.self,
            from: JSONEncoder().encode(AccountDesk.modelListFallback(for: credentials))
        )
        #expect(fallback.discoveryFailed && fallback.models == ["my-model"])
        let olderReply = try JSONDecoder().decode(
            AgentModelListResponse.self,
            from: Data(#"{"models":["older-model"]}"#.utf8)
        )
        #expect(!olderReply.discoveryFailed && olderReply.models == ["older-model"])
    }

    @Test
    func `model discovery uses the endpoint's list path and keeps the key out of the URL`() throws {
        let credentials = OAuthCredentials(access: "secret", refresh: "", expires: .max, extras: ["baseUrl": .string("https://api.deepseek.com/anthropic")])
        let request = try #require(ProviderModels.modelRequest(.anthropic, credentials: credentials))
        #expect(request.url?.absoluteString == "https://api.deepseek.com/models")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(request.url?.query == nil)
    }

    @Test
    func `a Base URL pasted with its own endpoint still asks for the list, not a doubled path`() throws {
        let bases = [
            "https://example.invalid/v1/models",
            "https://example.invalid/v1/chat/completions",
            "  example.invalid/v1/  ",
            "example.invalid/v1\n",
        ]
        for base in bases {
            let credentials = OAuthCredentials(access: "k", refresh: "", expires: .max, extras: [
                "baseUrl": .string(base),
            ])
            let request = try #require(ProviderModels.modelRequest(.openAICompatible, credentials: credentials))
            #expect(request.url?.absoluteString == "https://example.invalid/v1/models", "\(base.debugDescription)")
        }
    }

    @Test
    func `an unusable Base URL is named instead of leaving the list empty`() {
        #expect(ProviderModels.normalizedBase("   ") == nil)
        #expect(ProviderModels.normalizedBase("/just/a/path") == nil)
        #expect(ProviderModels.normalizedBase("tokenharbor.ai/v1") == "https://tokenharbor.ai/v1")
        let credentials = OAuthCredentials(access: "k", refresh: "", expires: .max, extras: ["baseUrl": .string("?")])
        #expect(ProviderModels.modelRequest(.openAICompatible, credentials: credentials) == nil)
        #expect(ProviderModels.modelRequest(.githubCopilot, credentials: credentials) == nil)
        #expect(!AgentProvider.githubCopilot.hasModelEndpoint)
        #expect(AgentProvider.openAICompatible.hasModelEndpoint)
    }

    @Test
    func `OAuth accounts remain outside API-key configuration`() {
        let credentials = OAuthCredentials(access: "session", refresh: "refresh", expires: 123_456)
        #expect(!ProviderModels.usesAPIKey(.githubCopilot, credentials: credentials))
        #expect(ProviderModels.usesAPIKey(.anthropic, credentials: credentials))
    }

    @Test
    func `the list's published context windows are read under every name they use`() {
        let models: [[String: Any]] = [
            ["id": "a", "context_length": 1_000_000],
            ["id": "b", "max_model_len": 250_000],
            ["id": "models/gemini-x", "inputTokenLimit": 2_000_000],
            ["id": "c", "top_provider": ["context_length": 256_000]],
            ["id": "d", "limit": ["context": 128_000]],
            ["id": "e"],
            ["id": "f", "context_length": 12],
            ["id": "g", "context_length": "1m"],
        ]
        #expect(ProviderModels.windows(in: models) == [
            "a": 1_000_000, "b": 250_000, "gemini-x": 2_000_000,
            "c": 256_000, "d": 128_000, "g": 1_000_000,
        ])
        #expect(ProviderModels.windows(in: [["id": "x", "context_length": 0]]) == [:])
        #expect(ProviderModels.windows(in: [["name": "models/only-name", "context_window": 500_000]])
            == ["only-name": 500_000])
    }
}
