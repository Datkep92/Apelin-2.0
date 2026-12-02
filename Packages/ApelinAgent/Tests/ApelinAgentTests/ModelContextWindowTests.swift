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
}
