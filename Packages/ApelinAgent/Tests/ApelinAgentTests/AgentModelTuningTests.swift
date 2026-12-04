@testable import ApelinAgent
import ApelinProtocol
import Foundation
import KWWKAI
import Testing

@Suite("What a model is tuned to use", .serialized)
struct AgentModelTuningTests {
    private static func model(_ id: String) -> Model {
        Model(id: id, api: "openai-completions", provider: "custom", baseURL: "https://llm.example.invalid")
    }

    private static func stored() -> OAuthCredentials {
        OAuthCredentials(access: "key", refresh: "", expires: .max)
    }

    /// A string extra, read the way the worker reads one.
    private static func text(_ credentials: OAuthCredentials, _ name: String) -> String? {
        guard case let .string(value)? = credentials.extras[name] else { return nil }
        return value
    }

    @Test func `a tuning writes over the sign-in's own fields`() {
        var saved = Self.stored()
        saved.extras[AgentSignInField.baseURL.rawValue] = .string("https://words.example.invalid/v1")
        saved.extras[AgentSignInField.imageModel.rawValue] = .string("old-images")
        let tuning = AgentModelTuning(
            contextWindow: 200_000,
            textEndpoint: "https://other.example.invalid/v1",
            imageEndpoint: "https://pics.example.invalid/v1",
            imageModel: "pics-1",
        )
        let tuned = tuning.applying(to: saved)
        #expect(ModelContextWindow.declared(in: tuned) == 200_000)
        #expect(Self.text(tuned, AgentSignInField.baseURL.rawValue) == "https://other.example.invalid/v1")
        #expect(Self.text(tuned, AgentTuningExtra.imageBaseURL) == "https://pics.example.invalid/v1")
        #expect(Self.text(tuned, AgentSignInField.imageModel.rawValue) == "pics-1")
        // The sign-in the reader saved is a value: it keeps what it had.
        #expect(Self.text(saved, AgentSignInField.baseURL.rawValue) == "https://words.example.invalid/v1")
        #expect(ModelContextWindow.declared(in: saved) == nil)
    }

    @Test func `a tuned source answers the window the reader set`() async throws {
        let tuning = AgentModelTuning(contextWindow: 65_536)
        let source = TuningCredentialSource(
            base: DeliveredCredentialSource([CredentialProviderID.openAICompatible: Self.stored()]),
            storeID: CredentialProviderID.openAICompatible,
            tuning: tuning,
        )
        let answer = try await source.credentials(for: CredentialProviderID.openAICompatible)
        let credentials = try #require(answer)
        let applied = ModelContextWindow.applying(to: Self.model("hy4-flash-free"), credentials: credentials)
        #expect(applied.contextWindow == 65_536)
        #expect(ModelContextWindow.source(for: Self.model("hy4-flash-free"), credentials: credentials) == .declared)
    }

    @Test func `a window outside the plausible range is left to the configuration`() {
        let tuning = AgentModelTuning(contextWindow: 12)
        #expect(ModelContextWindow.declared(in: tuning.applying(to: Self.stored())) == nil)
    }

    @Test func `another store id is answered as it was saved`() async throws {
        let source = TuningCredentialSource(
            base: DeliveredCredentialSource([
                CredentialProviderID.openAICompatible: Self.stored(),
                CredentialProviderID.deepSeek: Self.stored(),
            ]),
            storeID: CredentialProviderID.openAICompatible,
            tuning: AgentModelTuning(contextWindow: 65_536),
        )
        let answer = try await source.credentials(for: CredentialProviderID.deepSeek)
        let credentials = try #require(answer)
        #expect(ModelContextWindow.declared(in: credentials) == nil)
    }

    @Test func `nothing tuned changes nothing`() {
        #expect(AgentModelTuning().isEmpty)
        #expect(!AgentModelTuning(contextWindow: 65_536).isEmpty)
        #expect(!AgentModelTuning(imageModel: "pics-1").isEmpty)
    }
}
