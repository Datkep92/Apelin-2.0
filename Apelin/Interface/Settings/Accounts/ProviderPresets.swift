import ApelinProtocol
import Foundation

/// A service `+` offers by name: an OpenAI-compatible endpoint whose address
/// is already known, so one tap puts it in the list instead of asking the
/// reader for a name and an address they would have to look up.
///
/// It is not a provider of its own. Everything below the name — the keys, the
/// models, the address that groups them — is the OpenAI-compatible
/// configuration the app already keeps, so a preset needs no case in
/// `AgentProvider`, no imageset and no sign-in path of its own. Two keys at
/// one preset address join one configuration, and a hand-typed address that
/// canonicalises to the same place joins it too.
struct ProviderPreset: Hashable {
    /// The name the configuration is given the first time the preset is
    /// tapped. Renaming it afterwards is the reader's, and tapping the preset
    /// again does not take the new name back.
    let name: String
    /// The address as it reads on the service's own documentation page.
    let address: String

    /// The address as the app stores it, canonicalised once here so that the
    /// two spellings of one endpoint are one configuration.
    var baseURL: String { AgentEndpoint.canonical(address) ?? address }

    var configuration: ModelConfiguration {
        ModelConfiguration(provider: .openAICompatible, baseURL: baseURL)
    }
}

enum ProviderPresets {
    /// In the order `+` shows them. Each address is the one the service
    /// publishes for OpenAI-compatible clients, checked against the live
    /// service on 2026-12-08: its `/models` answers 401 (a key is wanted)
    /// rather than 404, so the path is the documented one and not a guess.
    static let all: [ProviderPreset] = [
        ProviderPreset(name: String(localized: "Groq"), address: "https://api.groq.com/openai/v1"),
        ProviderPreset(name: String(localized: "Mistral"), address: "https://api.mistral.ai/v1"),
        ProviderPreset(name: String(localized: "Kilo"), address: "https://ai-gateway.kilo.ai/api/v1"),
    ]
}