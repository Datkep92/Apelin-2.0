import ApelinProtocol
import Foundation
import KWWKAI

/// The extra the Base URL an image request goes to is kept under, when it is
/// not the one chat requests use (`baseUrl`). Read where the image tool
/// builds its credential; absent means images go where the words go.
public enum AgentTuningExtra {
    public static let imageBaseURL = "imageBaseUrl"
}

extension AgentModelTuning {
    /// The saved sign-in as this model is tuned to use it: the reader's
    /// figure for the window, the endpoints and the image model written over
    /// the configuration's own extras, on a copy that lives no longer than
    /// the run it is resolved for.
    ///
    /// Nothing is written back: the configuration, its key and every other
    /// model of it keep what they had, and the reader's tuning is the app's
    /// to keep and send again with the next message.
    public func applying(to credentials: OAuthCredentials) -> OAuthCredentials {
        var tuned = credentials
        if let contextWindow, ModelContextWindow.valid(contextWindow) {
            tuned.extras[ModelContextWindow.declaredExtra] = .string(String(contextWindow))
        }
        if let textEndpoint, !textEndpoint.isEmpty {
            tuned.extras[AgentSignInField.baseURL.rawValue] = .string(textEndpoint)
        }
        if let imageEndpoint, !imageEndpoint.isEmpty {
            tuned.extras[AgentTuningExtra.imageBaseURL] = .string(imageEndpoint)
        }
        if let imageModel, !imageModel.isEmpty {
            tuned.extras[AgentSignInField.imageModel.rawValue] = .string(imageModel)
        }
        return tuned
    }
}

/// One saved sign-in as a single model is tuned to use it: every read of the
/// credential named by `storeID` answers a copy with the tuning applied, so
/// kwwk's own registration, the context window and the image tool all see the
/// same figure without knowing a tuning exists.
///
/// A store id the wrapper does not name is answered as it was stored, so a
/// source holding several sign-ins keeps the rest untouched.
public struct TuningCredentialSource: CredentialSource {
    public let base: any CredentialSource
    /// The kwwk store id the tuned model is sent with.
    public let storeID: String
    public let tuning: AgentModelTuning

    public init(base: any CredentialSource, storeID: String, tuning: AgentModelTuning) {
        self.base = base
        self.storeID = storeID
        self.tuning = tuning
    }

    public func providerIds() async -> [String] {
        await base.providerIds()
    }

    public func credentials(for providerId: String) async throws -> OAuthCredentials? {
        guard let stored = try await base.credentials(for: providerId) else { return nil }
        guard providerId == storeID, !tuning.isEmpty else { return stored }
        return tuning.applying(to: stored)
    }

    /// Writes reach the store as they are: a tuning never changes what is
    /// saved.
    public func store(_ credentials: OAuthCredentials, for providerID: String) async throws {
        try await base.store(credentials, for: providerID)
    }

    public func remove(_ providerID: String) async throws {
        try await base.remove(providerID)
    }
}
