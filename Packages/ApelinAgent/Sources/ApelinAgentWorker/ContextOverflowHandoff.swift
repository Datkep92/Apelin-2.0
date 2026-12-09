import ApelinAgent
import ApelinProtocol
import Foundation

/// A conversation that cannot go on because its context filled up opens a
/// new one from the state that survived outside the model's context: the
/// plan in the log and the message whose turn was cut short. This is the
/// worker's own handoff; the app is not asked to notice the failure.
///
/// Only the compaction/context-too-large failure qualifies. A refusal, a
/// transport or HTTP error, a cancellation or an empty summary is a
/// different problem, and opening a new chat for those would hide it.
enum ContextOverflowHandoff {
    static let title = "Continuation after context overflow"

    /// The handoff prompt never becomes a second context overflow: the old
    /// failure, request and plan are carried only as far as they are useful.
    static let maximumFailureLength = 1200
    static let maximumRequestLength = 2000
    static let maximumPlanLength = 4000

    /// The failure text carried by an event that really is a context overflow.
    static func message(in event: AgentSessionEvent) -> String? {
        switch event {
        case let .error(message) where isContextOverflow(message):
            return message
        case let .compactionFinished(result) where result.outcome == .failed:
            guard let message = result.message, isContextOverflow(message) else { return nil }
            return message
        default:
            return nil
        }
    }

    static func isContextOverflow(_ message: String) -> Bool {
        let text = message.lowercased()
        guard has("context is too large", in: text),
              has("compaction failed", in: text),
              has("compaction left\\s+\\d+\\s+tokens", in: text),
              has("recovery target(?: of)?\\s+\\d+", in: text)
        else { return false }
        let otherFailures = [
            "no summary", "http", "transport", "refusal", "refused",
            "cancel", "quota", "rate limit", "unauthorized",
        ]
        return !otherFailures.contains { has($0, in: text) }
    }

    /// The message the new conversation receives. It starts from the plan
    /// and the unfinished request, not from the old transcript, which is
    /// what filled the context in the first place.
    static func prompt(failure: String, plan: AgentPlan?, lastRequest: String?) -> String {
        """
        The previous chat stopped because its context was too large and compaction failed. This is a new chat; continue the work from the state below. Do not ask the user to repeat the request, and do not reread the old transcript — it is what filled the context.

        Failure:
        \(bounded(failure, limit: maximumFailureLength))

        Task still in progress:
        \(bounded(lastRequest ?? "(none recorded)", limit: maximumRequestLength))

        Plan from the previous chat:
        \(bounded(plan?.promptBlock ?? "(no plan was recorded)", limit: maximumPlanLength))

        Continue from the first step the plan has not marked done. Keep the done steps done, and check a step's evidence before repeating it. If the text above is all that is known, say what is missing in one short question.
        """
    }

    /// The open the worker sends to its own host. The host fills in the
    /// session, takes its own child slot and rewrites the mode and screen
    /// consent from the opener's entry, whatever is sent here.
    static func request(
        projectID: String,
        projectName: String,
        choice: SessionModelChoice.Choice,
        approvalMode: ApelinProtocol.ApprovalMode,
        asksBeforeScreen: Bool?,
        // FORK-PERSONALISATION: chế độ tự nhận sửa tệp và chỉ bàn (owner, 09/12/2026)
        proposeOnly: Bool? = nil,
        autoAcceptFileEdits: Bool? = nil,
        failure: String,
        plan: AgentPlan?,
        lastRequest: String?,
    ) -> AgentOpenRequest {
        AgentOpenRequest(
            projectID: projectID,
            projectName: projectName,
            provider: choice.provider,
            model: choice.model,
            profileID: choice.profileID,
            approvalMode: approvalMode,
            asksBeforeScreen: asksBeforeScreen,
            // FORK-PERSONALISATION: chế độ tự nhận sửa tệp và chỉ bàn (owner, 09/12/2026)
            proposeOnly: proposeOnly,
            autoAcceptFileEdits: autoAcceptFileEdits,
            reasoningEffort: choice.reasoningEffort,
            serviceTier: choice.serviceTier,
            prompt: prompt(failure: failure, plan: plan, lastRequest: lastRequest),
            title: title,
        )
    }

    private static func has(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func bounded(_ text: String, limit: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "(none recorded)" }
        guard trimmed.count > limit else { return trimmed }
        return String(trimmed.prefix(limit)) + "\n… (truncated)"
    }
}
