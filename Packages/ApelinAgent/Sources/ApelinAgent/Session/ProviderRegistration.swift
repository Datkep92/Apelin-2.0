import Foundation
import KWWKAI

/// The same registration for account verification and conversation requests.
/// kwwk owns the transports; Apelin adds DeepSeek's separate credential and
/// restores the catalog capabilities its generic Chat Completions login loses.
public enum ProviderRegistration {
    public static func resolve(
        storeID: String,
        manager: OAuthManager,
        modelOverride: String? = nil,
    ) async throws -> ResolvedAuth? {
        guard let credentials = try await manager.credentials(for: storeID) else { return nil }
        if storeID == CredentialProviderID.deepSeek {
            let id = modelOverride ?? DeepSeekProvider.extra("defaultModel", in: credentials) ?? DeepSeekProvider.defaultModel
            let base = DeepSeekProvider.extra("baseUrl", in: credentials) ?? DeepSeekProvider.baseURL
            let fallback = Model(id: id, api: "openai-completions", provider: "deepseek", baseURL: base)
            let model = ModelContextWindow.applying(
                to: DeepSeekProvider.applyingCatalog(to: fallback),
                credentials: credentials,
            )
            await APIRegistry.shared.register(OpenAICompletionsProvider(), scope: model.provider)
            return ResolvedAuth(model: model, modelLabel: "\(model.name) from DeepSeek", authResolver: { _, _ in
                ResolvedProviderAuth(token: credentials.access, scheme: .bearer)
            })
        }
        guard let resolved = try await registerStored(storeId: storeID, manager: manager, modelOverride: modelOverride) else {
            return nil
        }
        guard storeID == CredentialProviderID.openAICompatible else {
            // A catalog model still takes the window this configuration
            // declares or its endpoint published: kwwk sizes compaction from
            // it, and a session starts without asking the network anything.
            return windowed(resolved, credentials: credentials)
        }
        let official = DeepSeekProvider.isOfficial(credentials)
        var model = official
            ? DeepSeekProvider.applyingCatalog(to: resolved.model)
            : assumedReasoning(resolved.model)
        // Uncatalogued endpoints register as text-only. Their model decides
        // whether images work; do not drop them before the request is sent.
        if !official && !model.input.contains(.image) {
            model.input.append(.image)
        }
        model = ModelContextWindow.applying(to: model, credentials: credentials)
        // The registry's transport is shared. Bind the key to this resolution
        // so another account verification cannot replace an in-flight key.
        return ResolvedAuth(
            model: model,
            modelLabel: resolved.modelLabel,
            authResolver: { _, _ in ResolvedProviderAuth(token: credentials.access, scheme: .bearer) },
            providerSlots: resolved.providerSlots,
            authResolvers: resolved.authResolvers,
        )
    }

    /// The same resolution with the window that applies to its model, and
    /// untouched when none does: kwwk sizes compaction from the figure, so a
    /// model whose endpoint published one must carry it.
    static func windowed(_ resolved: ResolvedAuth, credentials: OAuthCredentials) -> ResolvedAuth {
        let model = ModelContextWindow.applying(to: resolved.model, credentials: credentials)
        guard model.contextWindow != resolved.model.contextWindow else { return resolved }
        return ResolvedAuth(
            model: model,
            modelLabel: resolved.modelLabel,
            authResolver: resolved.authResolver,
            providerSlots: resolved.providerSlots,
            authResolvers: resolved.authResolvers,
        )
    }

    /// A model on an endpoint that is not the provider's own and is in no
    /// catalog: kwwk's generic Chat Completions login registers it as not
    /// reasoning at all, which leaves the reader's effort unreachable — the
    /// control is hidden and nothing is ever sent. Mark it as taking an
    /// effort, with `off` mapped to an explicit null: the level Apelin sends
    /// until the reader picks one puts no field on the wire, so the request
    /// stays exactly what it was, and only a level the reader chooses adds
    /// `reasoning_effort` (or whatever shape their endpoint's format names).
    static func assumedReasoning(_ model: Model) -> Model {
        guard !model.reasoning else { return model }
        var model = model
        model.reasoning = true
        // An explicit null keeps the key with no level: kwwk reads that as
        // "this model has no off switch", so `off` sends no field at all
        // rather than a disabled-thinking flag a relay may reject.
        var levels = model.thinkingLevelMap ?? [:]
        levels["off"] = .some(nil)
        model.thinkingLevelMap = levels
        return model
    }
}

public enum DeepSeekProvider {
    public static let baseURL = "https://api.deepseek.com"
    public static let defaultModel = "deepseek-flash"

    public static func isOfficial(_ credentials: OAuthCredentials) -> Bool {
        guard let base = extra("baseUrl", in: credentials) else { return false }
        return URLComponents(string: base)?.host?.lowercased() == "api.deepseek.com"
    }

    /// Only documented aliases inherit Flash's capabilities. Unknown IDs keep
    /// their original configuration, and the selected wire ID is never renamed.
    static func applyingCatalog(to original: Model) -> Model {
        guard var model = catalogModel(for: original.id) else { return original }
        model.id = original.id
        model.api = original.api
        model.provider = original.provider
        model.baseURL = original.baseURL
        model.headers = original.headers
        return model
    }

    /// The catalog model an identifier stands for: a documented alias maps to
    /// Flash, and any other ID only when the catalog lists it.
    static func catalogModel(for id: String) -> Model? {
        let catalogID: String = switch id {
        case "deepseek-v4-flash", "deepseek-v4-flash-vision-exp": defaultModel
        default: id
        }
        return ModelsCatalog.model(provider: "deepseek", id: catalogID)
    }

    static func extra(_ key: String, in credentials: OAuthCredentials) -> String? {
        guard case let .string(value)? = credentials.extras[key], !value.isEmpty else { return nil }
        return value
    }
}
