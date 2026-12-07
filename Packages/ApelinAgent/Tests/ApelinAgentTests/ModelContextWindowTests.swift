@testable import ApelinAgent
import ApelinProtocol
import Foundation
import KWWKAI
import Testing

@Suite("A model's context window", .serialized)
struct ModelContextWindowTests {
    private static func model(_ id: String) -> Model {
        Model(id: id, api: "openai-completions", provider: "custom", baseURL: "https://llm.example.invalid")
    }

    @Test(arguments: [
        ("1000000", 1_000_000),
        ("1m", 1_000_000),
        ("1M", 1_000_000),
        ("256k", 256_000),
        ("250k tokens", 250_000),
        ("1 000 000", 1_000_000),
        ("1,000,000", 1_000_000),
        ("128000", 128_000),
        (" 200K Context Window ", 200_000),
    ])
    func `a typed window becomes a count of tokens`(typed: String, tokens: Int) {
        #expect(ModelContextWindow.parse(typed) == tokens)
        #expect(ModelContextWindow.valid(tokens))
    }

    @Test(arguments: ["", " ", "plenty", "12", "0", "-5", "1.5m", "1mm", "100000000000", "99999999999k", "1t"])
    func `what is not a plausible count is refused`(typed: String) {
        #expect(ModelContextWindow.parse(typed) == nil)
    }

    @Test
    func `the boundaries are the range itself`() {
        #expect(ModelContextWindow.parse("1024") == 1_024)
        #expect(ModelContextWindow.parse("1023") == nil)
        #expect(ModelContextWindow.parse("20000000") == 20_000_000)
        #expect(ModelContextWindow.parse("20000001") == nil)
    }

    @Test
    func `published windows round-trip through the extra`() throws {
        let json = try #require(ModelContextWindow.encoded(["b-model": 1_000_000, "a-model": 256_000]))
        #expect(json == #"{"a-model":256000,"b-model":1000000}"#)
        let credentials = OAuthCredentials(access: "key", refresh: "", expires: .max, extras: [
            ModelContextWindow.discoveredExtra: .string(json),
        ])
        #expect(ModelContextWindow.windows(in: credentials) == ["a-model": 256_000, "b-model": 1_000_000])
    }

    @Test
    func `nothing worth recording is not recorded`() {
        #expect(ModelContextWindow.encoded([:]) == nil)
        #expect(ModelContextWindow.encoded(["": 1_000_000]) == nil)
        #expect(ModelContextWindow.encoded(["tiny": 12]) == nil)
        let junk = OAuthCredentials(access: "key", refresh: "", expires: .max, extras: [
            ModelContextWindow.discoveredExtra: .string("not json"),
        ])
        #expect(ModelContextWindow.windows(in: junk).isEmpty)
        #expect(ModelContextWindow.declared(in: junk) == nil)
    }

    @Test
    func `the published window wins for its model, the declared one stands in elsewhere`() {
        let credentials = OAuthCredentials(access: "key", refresh: "", expires: .max, extras: [
            ModelContextWindow.discoveredExtra: .string(#"{"published":1000000}"#),
            ModelContextWindow.declaredExtra: .string("250k"),
        ])
        #expect(ModelContextWindow.declared(in: credentials) == 250_000)
        #expect(ModelContextWindow.applying(to: Self.model("published"), credentials: credentials).contextWindow == 1_000_000)
        #expect(ModelContextWindow.applying(to: Self.model("unlisted"), credentials: credentials).contextWindow == 250_000)
        #expect(ModelContextWindow.applying(to: Self.model("unlisted"), credentials:
            OAuthCredentials(access: "key", refresh: "", expires: .max)).contextWindow == Self.model("unlisted").contextWindow)
    }

    @Test
    func `a declared window reaches the resolved model`() async throws {
        let key = OAuthCredentials(access: "key", refresh: "", expires: .max, extras: [
            "baseUrl": .string("https://llm.example.invalid"),
            ModelContextWindow.declaredExtra: .string("1m"),
        ])
        let source = DeliveredCredentialSource([CredentialProviderID.openAICompatible: key])
        let resolved = try await ProviderResolver.resolve(.openAICompatible(model: "hy4-flash-free"), credentials: source)
        #expect(resolved.model.contextWindow == 1_000_000)
        #expect(resolved.model.id == "hy4-flash-free")
    }

    @Test
    func `a published window reaches the resolved model over the declared one`() async throws {
        let key = OAuthCredentials(access: "key", refresh: "", expires: .max, extras: [
            "baseUrl": .string("https://llm.example.invalid"),
            ModelContextWindow.declaredExtra: .string("250k"),
            ModelContextWindow.discoveredExtra: .string(#"{"hy4-flash-free":1000000}"#),
        ])
        let source = DeliveredCredentialSource([CredentialProviderID.openAICompatible: key])
        let resolved = try await ProviderResolver.resolve(.openAICompatible(model: "hy4-flash-free"), credentials: source)
        #expect(resolved.model.contextWindow == 1_000_000)
    }

    @Test
    func `the field name carries the declared window`() {
        #expect(ModelContextWindow.declaredExtra == AgentSignInField.contextWindow.rawValue)
        #expect(ModelContextWindow.declaredExtra == "contextWindow")
    }

    @Test
    func `a learned window round-trips and wins over the published and declared ones`() throws {
        let json = try #require(ModelContextWindow.encoded(["hy4-flash-free": 65_536]))
        let credentials = OAuthCredentials(access: "key", refresh: "", expires: .max, extras: [
            ModelContextWindow.learnedExtra: .string(json),
            ModelContextWindow.discoveredExtra: .string(#"{"hy4-flash-free":1000000}"#),
            ModelContextWindow.declaredExtra: .string("250k"),
        ])
        #expect(ModelContextWindow.learned(in: credentials) == ["hy4-flash-free": 65_536])
        #expect(ModelContextWindow.applying(to: Self.model("hy4-flash-free"), credentials: credentials).contextWindow == 65_536)
        #expect(ModelContextWindow.source(for: Self.model("hy4-flash-free"), credentials: credentials) == .learned)
        // the figure is kept per model: another one still takes the declared
        #expect(ModelContextWindow.applying(to: Self.model("other"), credentials: credentials).contextWindow == 250_000)
    }

    @Test
    func `the figure the reader set for the model wins over the published one`() {
        let credentials = OAuthCredentials(access: "key", refresh: "", expires: .max, extras: [
            ModelContextWindow.tunedExtra: .string("200k"),
            ModelContextWindow.discoveredExtra: .string(#"{"typed":1000000}"#),
            ModelContextWindow.declaredExtra: .string("250k"),
        ])
        #expect(ModelContextWindow.tuned(in: credentials) == 200_000)
        #expect(ModelContextWindow.applying(to: Self.model("typed"), credentials: credentials).contextWindow == 200_000)
        #expect(ModelContextWindow.source(for: Self.model("typed"), credentials: credentials) == .declared)
        // What a refusal taught was paid for in a failed request: it still wins,
        // so a figure typed too large cannot keep overflowing every turn.
        var learned = credentials
        learned.extras[ModelContextWindow.learnedExtra] = .string(#"{"typed":131072}"#)
        #expect(ModelContextWindow.applying(to: Self.model("typed"), credentials: learned).contextWindow == 131_072)
    }

    @Test
    func `the source says whose figure the model carries`() {
        let credentials = OAuthCredentials(access: "key", refresh: "", expires: .max, extras: [
            ModelContextWindow.discoveredExtra: .string(#"{"published":1000000}"#),
            ModelContextWindow.declaredExtra: .string("250k"),
        ])
        #expect(ModelContextWindow.source(for: Self.model("published"), credentials: credentials) == .provider)
        #expect(ModelContextWindow.source(for: Self.model("unlisted"), credentials: credentials) == .declared)
        #expect(ModelContextWindow.source(for: Self.model("unlisted"), credentials: nil) == .fallback)
        #expect(ModelContextWindow.Source.learned.estimated == false)
        #expect(ModelContextWindow.Source.provider.estimated == false)
        #expect(ModelContextWindow.Source.declared.estimated)
        #expect(ModelContextWindow.Source.fallback.estimated)
        #expect(ModelContextWindow.Source.fallback.rawValue == "default")
    }

    @Test
    func `a model kwwk's catalog lists carries its provider's figure`() throws {
        let listed = try #require(ModelsCatalog.model(provider: "deepseek", id: "deepseek-flash"))
        #expect(ModelContextWindow.source(for: listed, credentials: nil) == .provider)
        let aliased = try #require(DeepSeekProvider.catalogModel(for: "deepseek-v4-flash"))
        #expect(ModelContextWindow.source(for: aliased, credentials: nil) == .provider)
    }

    @Test(arguments: [
        ("This model's maximum context length is 131072 tokens.", 131_072),
        ("prompt is too long: 213456 tokens > 200000 maximum", 200_000),
        ("The input exceeds the maximum number of tokens allowed (65536).", 65_536),
        ("This request exceeds the context window of 1,000,000 tokens.", 1_000_000),
    ])
    func `a refusal names the window it enforced`(message: String, tokens: Int) {
        #expect(ModelContextWindow.limit(inMessage: message) == tokens)
    }

    @Test(arguments: [
        "",
        "Rate limit reached for this model.",
        "Your prompt was 213456 tokens long.",
        "The context length is unknown.",
        "Upstream returned 500.",
    ])
    func `what says nothing about a ceiling teaches nothing`(message: String) {
        #expect(ModelContextWindow.limit(inMessage: message) == nil)
    }
}
