import Foundation
import KWWKAgent
import KWWKAI

/// kwwk's native compaction, except that a reply with no summary in it
/// falls back to kwwk's own summary instead of failing the compaction.
///
/// Anthropic's compaction can answer 200, stop reason `compaction`, with a
/// `compaction` block whose content is null: its documentation names a tool
/// called in place of the summary. kwwk keeps that an error ("Anthropic
/// compaction returned no summary") and does not summarise itself, so a
/// chat whose context had filled stopped with "context is too large and
/// compaction failed". A route that cannot compact natively answers nil and
/// kwwk summarises; this answers nil for a reply that brought nothing back
/// too. A refusal, a status, a transport failure and a cancellation stay
/// errors, and so does any failure kwwk would try again — except a status
/// whose only complaint is a parameter the native request adds, where the
/// chat itself works and a local summary is a truthful replacement.
enum NativeCompactionFallback {
    static func compact(_ native: @escaping NativeCompactionFn = compactNative) -> NativeCompactionFn {
        { model, context, instructions, options in
            do {
                let result = try await native(model, context, instructions, options)
                // Provider sometimes answers 200 with an empty compaction: kwwk's
                // `valid` summary check is not reached because the payload is not
                // nil. Treating it as "no summary" lets a local summary replace
                // the empty recap instead of leaving an unreadable one.
                if let result, result.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return nil
                }
                return result
            } catch let error where returnedNoSummary(error) {
                return nil
            }
        }
    }

    /// A failure kwwk made of a reply that came back without a summary —
    /// none in it, or not the compaction asked for: no HTTP status, no
    /// transport or provider code, nothing it reads as a refusal or a limit
    /// (its own "Invalid …" wording reads as a bad request), and nothing it
    /// would retry — or a refusal of the parameters the native compaction
    /// itself adds, which says nothing about the chat.
    static func returnedNoSummary(_ error: any Error) -> Bool {
        guard let failure = error as? ProviderFailure else { return false }
        guard !failure.isRetryable, [.unknown, .invalidRequest].contains(failure.category) else { return false }
        if failure.httpStatus == nil, failure.transportDomain == nil, failure.transportCode == nil,
           failure.providerCode == nil {
            return true
        }
        return rejectedCompactionParameter(failure)
    }

    /// A route that compacts natively can refuse a parameter kwwk's own
    /// compaction request carries — a relay answers 400 with
    /// `{"detail":"Unsupported parameter: metadata"}` — while an ordinary
    /// completion on the same route is accepted. The conversation is fine;
    /// only the native path is not, so kwwk's own summary takes over instead
    /// of the whole compaction failing and the session stopping.
    private static func rejectedCompactionParameter(_ failure: ProviderFailure) -> Bool {
        guard let status = failure.httpStatus, (400..<500).contains(status) else { return false }
        return failure.message.lowercased().contains("unsupported parameter")
    }

    /// The compaction a session runs, on its own as the context fills and
    /// when the app asks: kwwk's defaults, with this in front of its native
    /// compaction.
    static var configuration: AgentContextCompactionConfig {
        AgentContextCompactionConfig(
            toolOutputCharacterLimit: 6_000,
            summaryWordTarget: 1_200,
            keepRecentTokens: 16_000,
            messageTextByteLimit: 16_000,
            toolArgumentByteLimit: 6_000,
            recoveryRatio: 0.75,
            nativeCompaction: compact()
        )
    }
}
