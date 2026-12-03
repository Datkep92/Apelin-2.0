import ApelinAgent
import ApelinProtocol
import Foundation
import KWWKAI

/// The provider has a usable configuration, but its model-list endpoint is
/// not one Apelin can read. Distinct from a transport failure or a bad Base
/// URL: the configuration stays, and only the list needs manual help.
enum ModelDiscoveryUnavailable: Error {
    case unsupported(message: String)
}

/// The endpoint's model family is distinct from its wire format. DeepSeek's
/// Anthropic endpoint accepts Claude aliases but still runs DeepSeek models.
enum ProviderModels {
    /// The extra a sign-in records its method in, where the provider offers more than one.
    static let signInMethodExtra = "apelinSignInMethod"

    static func usesAPIKey(_ provider: AgentProvider, credentials: OAuthCredentials) -> Bool {
        if case let .string(method)? = credentials.extras[signInMethodExtra] {
            return method == AgentSignInMethod.apiKey.rawValue
        }
        return provider.signInMethod == .apiKey
    }

    static func isDeepSeek(_ credentials: OAuthCredentials) -> Bool {
        DeepSeekProvider.isOfficial(credentials)
    }

    /// The kwwk model catalog the account's models come from.
    private static func catalogKey(_ provider: AgentProvider, credentials: OAuthCredentials) -> String? {
        provider == .deepSeek || isDeepSeek(credentials) ? "deepseek" : providerDescriptor(forStoreId: provider.storeID)?.catalogKey
    }

    /// An ID the reader typed at sign-in, when the form was saved without
    /// verifying a model. It is the only one we can offer if discovery fails.
    static func configuredModelIDs(_ credentials: OAuthCredentials) -> [String] {
        guard case let .string(model)? = credentials.extras[AgentSignInField.defaultModel.rawValue], !model.isEmpty else {
            return []
        }
        return [model]
    }

    static func list(_ provider: AgentProvider, credentials: OAuthCredentials) -> [String] {
        let catalog = catalogKey(provider, credentials: credentials)
        var models = catalog.map { ModelsCatalog.models(for: $0).map(\.id) } ?? []
        for model in configuredModelIDs(credentials) {
            models.removeAll { $0 == model }
            models.insert(model, at: 0)
        }
        return models
    }

    /// Every model the catalog lists, with the levels kwwk says it takes. A
    /// model that does not reason at all keeps an entry of `off` alone, which
    /// is how the app tells "the catalog says no" from "the catalog says
    /// nothing" — the second is a model of an endpoint that publishes no
    /// catalog, and those are assumed to take an effort
    /// (`AgentReasoningEffort.assumedLevels`).
    static func reasoningEfforts(
        _ provider: AgentProvider,
        credentials: OAuthCredentials,
    ) -> [String: [AgentReasoningEffort]] {
        guard let catalog = catalogKey(provider, credentials: credentials) else { return [:] }
        var efforts: [String: [AgentReasoningEffort]] = [:]
        for model in ModelsCatalog.models(for: catalog) where efforts[model.id] == nil {
            efforts[model.id] = supportedThinkingLevels(model).compactMap { AgentReasoningEffort(rawValue: $0.rawValue) }
        }
        return efforts
    }

    /// The tiers Apelin offers that the catalog lists for each of the
    /// provider's models (only ChatGPT Codex's, today); a model with none is
    /// left out.
    static func serviceTiers(
        _ provider: AgentProvider,
        credentials: OAuthCredentials,
    ) -> [String: [AgentServiceTier]] {
        guard let catalog = catalogKey(provider, credentials: credentials) else { return [:] }
        return Dictionary(uniqueKeysWithValues: ModelsCatalog.models(for: catalog).compactMap { model in
            let tiers = (model.compat?.serviceTiers ?? []).compactMap { AgentServiceTier(rawValue: $0.rawValue) }
            return tiers.isEmpty ? nil : (model.id, tiers)
        })
    }

    /// What discovery learned: the IDs to offer, and for the models whose
    /// entry says so, how many tokens each holds.
    struct Discovered: Sendable {
        var ids: [String]
        var windows: [String: Int] = [:]
    }

    static func fetch(_ provider: AgentProvider, credentials: OAuthCredentials) async throws -> [String] {
        try await discover(provider, credentials: credentials).ids
    }

    static func discover(_ provider: AgentProvider, credentials: OAuthCredentials) async throws -> Discovered {
        guard usesAPIKey(provider, credentials: credentials) else {
            return Discovered(ids: list(provider, credentials: credentials))
        }
        guard let request = modelRequest(provider, credentials: credentials) else {
            // A provider Apelin asks no endpoint for keeps its catalog; one that
            // takes a Base URL says why the address it holds cannot be used,
            // since an unreadable address used to leave the list silently empty.
            guard provider.hasModelEndpoint else {
                return Discovered(ids: list(provider, credentials: credentials))
            }
            throw ApelinError(
                .badRequest,
                "The Base URL is not an address Apelin can use. Type it as https://host, then try again.",
            )
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse else {
                throw ApelinError(.unavailable, "The provider did not answer.")
            }
            // The status names the failure: a relay that answers 404 is told
            // apart from one that is slow, and from a path Apelin got wrong.
            guard (200 ..< 300).contains(response.statusCode) else {
                // A status naming a missing, hidden or unreadable list means
                // discovery is unsupported; an outage or a rate limit is not
                // that, and still gets its own error.
                let message = "The endpoint answered \(response.statusCode) for \(request.url?.absoluteString ?? "the model list"). Check the Base URL, then try again."
                if [400, 401, 403, 404, 405, 501].contains(response.statusCode) {
                    throw ModelDiscoveryUnavailable.unsupported(message: message)
                }
                throw ApelinError(.unavailable, message)
            }
            guard data.count <= 4 * 1024 * 1024,
                  let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let models = (root["data"] ?? root["models"]) as? [[String: Any]]
            else { throw ModelDiscoveryUnavailable.unsupported(message: "The provider did not return a model list.") }
            let ids = models.compactMap(Self.modelID(in:))
            return Discovered(ids: Array(Set(ids)).sorted(), windows: windows(in: models))
        } catch is CancellationError { throw CancellationError() }
        catch let error as ModelDiscoveryUnavailable { throw error }
        catch let error as ApelinError { throw error }
        catch {
            throw ApelinError(.unavailable, "Unable to fetch models: \(error.localizedDescription) Retry, or sign in with the model ID instead.")
        }
    }

    /// One entry's model ID, without the prefix Google puts in front of it
    /// (`models/gemini-…`) and only when it can be a model ID at all.
    static func modelID(in model: [String: Any]) -> String? {
        guard let raw = (model["id"] ?? model["name"]) as? String else { return nil }
        let id = raw.hasPrefix("models/") ? String(raw.dropFirst(7)) : raw
        return !id.isEmpty && id.count <= 256 ? id : nil
    }

    /// The windows the list published, by model ID: what makes a model typed
    /// into an unknown endpoint keep more than kwwk's 128k default.
    static func windows(in models: [[String: Any]]) -> [String: Int] {
        var windows: [String: Int] = [:]
        for model in models {
            guard let id = modelID(in: model), let tokens = contextWindow(in: model) else { continue }
            windows[id] = tokens
        }
        return windows
    }

    /// How many tokens one model holds, under any of the names the endpoints
    /// publish it: an OpenAI-compatible relay's `context_length` or
    /// `max_model_len`, Anthropic's `context_window`, Google's
    /// `inputTokenLimit`, OpenRouter's `top_provider.context_length` and
    /// `limit.context`. Nil when the entry says nothing usable.
    static func contextWindow(in model: [String: Any]) -> Int? {
        for key in [
            "context_length", "context_window", "max_context_length", "max_model_len",
            "max_input_tokens", "input_token_limit", "inputTokenLimit", "context_size",
        ] {
            if let value = model[key], let tokens = ModelContextWindow.tokens(in: value) {
                return tokens
            }
        }
        for key in ["top_provider", "limit"] {
            guard let nested = model[key] as? [String: Any] else { continue }
            for inner in ["context_length", "context", "input", "max_input_tokens"] {
                if let value = nested[inner], let tokens = ModelContextWindow.tokens(in: value) {
                    return tokens
                }
            }
        }
        return nil
    }

    /// A Base URL as it was typed or pasted, made usable: whitespace and line
    /// breaks dropped, `https://` added when no scheme came with it, and a whole
    /// endpoint (`/chat/completions`, `/models`, `/messages`) shortened back to
    /// the root it belongs to. Pasting the endpoint rather than the root used to
    /// ask for `/v1/models/models`, which answers 404 on a working account. Nil
    /// when what is left cannot be a URL.
    static func normalizedBase(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lowercased = text.lowercased()
        if !lowercased.hasPrefix("http://"), !lowercased.hasPrefix("https://") {
            text = "https://" + text
        }
        for suffix in ["/chat/completions", "/completions", "/models", "/messages"] {
            while text.lowercased().hasSuffix(suffix) {
                text = String(text.dropLast(suffix.count))
            }
        }
        guard var components = URLComponents(string: text), components.host?.isEmpty == false else { return nil }
        while components.path.count > 1, components.path.hasSuffix("/") {
            components.path.removeLast()
        }
        return components.url?.absoluteString
    }

    static func modelRequest(_ provider: AgentProvider, credentials: OAuthCredentials) -> URLRequest? {
        let configured: String? = if case let .string(value)? = credentials.extras[AgentSignInField.baseURL.rawValue] {
            value
        } else {
            nil
        }
        let defaultURL = provider.keyFields.first { $0.field == .baseURL }?.defaultValue
            ?? (provider == .openRouter ? "https://openrouter.ai/api/v1" : nil)
        guard let base = configured ?? defaultURL, let cleaned = normalizedBase(base),
              var url = URLComponents(string: cleaned) else { return nil }
        if url.host?.lowercased() == "api.deepseek.com" {
            url.path = "/models"
        } else if provider == .anthropic {
            let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            url.path = "/" + path + (path.hasSuffix("v1") ? "/models" : "/v1/models")
            url.path = url.path.replacingOccurrences(of: "//", with: "/")
        } else if provider == .openAI || provider == .openAICompatible || provider == .openRouter || provider == .deepSeek {
            let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            url.path = "/" + (path.isEmpty ? "v1" : path) + "/models"
        } else if provider == .google {
            url.path = "/v1beta/models"
        } else {
            return nil
        }
        guard let endpoint = url.url else { return nil }
        // A relay can take a while to answer its first request; the old fifteen
        // seconds reported the slow ones as unreachable.
        var request = URLRequest(url: endpoint, timeoutInterval: 30)
        if provider == .anthropic, !isDeepSeek(credentials) {
            request.setValue(credentials.access, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        } else if provider == .google {
            request.setValue(credentials.access, forHTTPHeaderField: "x-goog-api-key")
        } else {
            request.setValue("Bearer \(credentials.access)", forHTTPHeaderField: "Authorization")
        }
        return request
    }
}

extension AgentProvider {
    /// Whether the model list is asked of the provider's own endpoint, which is
    /// the ones `modelRequest` builds a request for.
    var hasModelEndpoint: Bool {
        switch self {
        case .anthropic, .openAI, .openAICompatible, .openRouter, .deepSeek, .google: true
        default: false
        }
    }
}
