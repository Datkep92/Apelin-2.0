import Foundation

// Agent: one apelin-agent process per session (KWWKAgent), spawned by the
// session host as mobile; the session is a task of kind `agent` whose events
// are the agent's structured output (`message`, `toolCall`, `toolResult`,
// `approvalRequested` {approvalID, tool, arguments}, `state`). The full list
// is in Documents/Guides/DECISIONS.md ▸ Agent sessions.
// Served by apelin-agent (Workers/Agent; Packages/ApelinAgent) through the host.

public enum ApprovalMode: String, Codable, Sendable {
    /// Everything runs, except a shell_run as root, which asks every time.
    case relaxed
    /// Project edits and the preset list run; anything else is confirmed.
    case confirm
    /// Everything Relaxed runs, and shell_run as root too, without asking.
    case full

    /// Whether the session asks before the risky steps Relaxed and Full
    /// let through: only Strict (`confirm`) does.
    public var asks: Bool {
        self == .confirm
    }
}

public enum ApprovalDecision: String, Codable, Sendable {
    case approve
    case deny
}

/// How far an approval reaches.
public enum ApprovalScope: String, Codable, Sendable {
    /// The call that asked, once.
    case once
    /// Identical calls for the rest of the session, where the request
    /// offered it (`allowsSessionScope`); for shell_run the host records a
    /// grant for that command in that working directory.
    case session
}

public struct AgentSessionSummary: Codable, Sendable, Equatable {
    public var sessionID: String
    public var task: TaskHandle
    public var projectID: String?
    /// The project's folder under `Projects/`; nil for a temporary chat.
    public var projectName: String?
    public var title: String?
    public var state: TaskState
    public var updatedAt: Date
    /// The session whose agent opened this one (`agentOpen` from an agent);
    /// nil for one the app opened.
    public var parentSessionID: String?

    public init(
        sessionID: String,
        task: TaskHandle,
        projectID: String? = nil,
        projectName: String? = nil,
        title: String? = nil,
        state: TaskState,
        updatedAt: Date,
        parentSessionID: String? = nil,
    ) {
        self.sessionID = sessionID
        self.task = task
        self.projectID = projectID
        self.projectName = projectName
        self.title = title
        self.state = state
        self.updatedAt = updatedAt
        self.parentSessionID = parentSessionID
    }
}

/// Conversations an agent opens and talks to (2026-10-22).
///
/// An agent may call `agentOpen`, `agentPrompt`, `agentList` and
/// `agentAttach`, and `agentAbort` and `agentClose` for the sessions it
/// opened. The host decides what it may not: a new session is in the
/// caller's own project, or in another one the request names (never a
/// temporary one), under the caller's current approval mode, with a first
/// prompt; a prompt goes to another session as the user's message marked
/// `fromSessionID`, with no approval mode, provider, model or attachment of
/// the caller's; a list names one project's sessions and an attach reads
/// only a session's of a project the caller may reach. Under Confirm,
/// reaching another project takes the user's approval: an open or a prompt
/// one the app gave for exactly it, a list or an attach one the app gave
/// this session for that project. `agentApprove`, `agentSteer` and
/// the host's ceilings are protective limits, not a fan-out target: at most
/// `maximumOpenChildren` sessions an agent opened run in a project at once,
/// and a chain of openings is at most `maximumDepth` deep. An agent decides
/// how much to open from the work and device load; at a ceiling it reuses or
/// finishes a child, or works in its own chat.
public enum AgentConversations {
    /// Host-enforced ceiling, not a required number of children.
    public static let maximumOpenChildren = 6
    /// A conversation the app opened is depth 0; one it opens is 1.
    public static let maximumDepth = 2
    /// The event the host appends to the opener's task when an agent opens
    /// a session: {sessionID, task: {taskID, kind}, title?, prompt,
    /// projectID, projectName}. The app adopts it as a conversation of that
    /// project, which may be another than the opener's.
    public static let openedEventKind = "conversationOpened"
}

/// Links the app opens (`apelin://`), which an agent hands the user beside
/// a conversation or project it opened or points to.
public enum ApelinLink {
    public static let scheme = "apelin"

    /// `apelin://conversation/<session ID>`: that conversation, its project selected.
    public static func conversation(_ sessionID: String) -> String {
        "\(scheme)://conversation/\(sessionID)"
    }

    /// `apelin://project/<projectID>`: that project.
    public static func project(_ projectID: String) -> String {
        "\(scheme)://project/\(projectID)"
    }
}

/// Which provider a session talks to, and what Settings ▸ Model Providers
/// signs in to: every login kwwk offers, each kept under one kwwk store id
/// (in brackets). Credentials are never part of a request: the agent reads
/// them from the keychain by that id. The first four are the original
/// names; a case is never renamed on the wire.
public enum AgentProvider: String, Codable, Sendable {
    /// GitHub Copilot (kwwk's `github-copilot` credential).
    case githubCopilot
    /// Anthropic's Messages API with an API key (`anthropic-api-key`).
    case anthropic
    /// Anthropic with an OAuth sign-in (`anthropic`).
    case anthropicOAuth
    /// An OpenAI-compatible endpoint (`openai-compatible`; the base URL is
    /// stored with the key).
    case openAICompatible

    // Subscriptions kwwk signs in to (`OAuthSubscriptions.providers`).

    /// ChatGPT Plus or Pro through Codex (`openai-codex`).
    case openAICodex
    /// Cursor (`cursor`).
    case cursor
    /// Devin, Windsurf's and Cognition's (`devin`).
    case devin
    /// Kiro, through AWS Builder ID, Google or GitHub (`kiro`).
    case kiro
    /// Qoder, qoder.com (`qoder`).
    case qoder
    /// Qoder CN, qoder.cn (`qoder-cn`).
    case qoderCN
    /// WorkBuddy, Tencent's CodeBuddy plan, China build (`workbuddy`).
    case workBuddy
    /// WorkBuddy AI, the international build (`workbuddy-ai`).
    case workBuddyAI
    /// Kimi For Coding, Moonshot's coding plan (`kimi-coding`).
    case kimiCoding
    /// xAI Grok, SuperGrok or X Premium (`xai`).
    case xai
    /// Z.ai's GLM Coding Plan (`zai`).
    case zai
    /// BigModel's GLM Coding Plan, bigmodel.cn (`zai-coding-cn`).
    case zaiCodingCN
    /// OpenRouter, by a browser sign-in that mints a key or by a typed key
    /// (`openrouter`).
    case openRouter

    // Keys kwwk keeps in its API-key shape.

    /// OpenAI's API with an API key (`openai-api-key`).
    case openAI
    /// Google AI Studio's Gemini API with an API key (`google-api-key`).
    case google
    /// DeepSeek's API with its own API key (`deepseek-api-key`).
    case deepSeek
}

extension AgentProvider: CaseIterable {}

public enum AgentReasoningEffort: String, Codable, Sendable, CaseIterable {
    case off, minimal, low, medium, high, xhigh, max
}

extension AgentReasoningEffort {
    /// What the effort control offers for a model no catalog lists, on a
    /// provider whose wire takes the level anyway
    /// (`AgentProvider.offersAssumedReasoningEfforts`): the ordinary OpenAI
    /// names, `minimal` through `high`. `off` is left out on purpose — the
    /// model's own default is what the control sends as nothing at all until
    /// the reader picks a level, so an endpoint that does not take the field
    /// is never sent one.
    public static let assumedLevels: [AgentReasoningEffort] = [.minimal, .low, .medium, .high]
}

extension AgentProvider {
    /// Whether a model this provider serves that no catalog lists still takes
    /// a reasoning effort. OpenAI's own API and an OpenAI-compatible endpoint
    /// both read `reasoning_effort`, so their uncatalogued models are offered
    /// the effort control (`AgentReasoningEffort.assumedLevels`) instead of
    /// being left without one.
    public var offersAssumedReasoningEfforts: Bool {
        switch self {
        case .openAI, .openAICompatible: true
        default: false
        }
    }
}

/// The processing tiers Apelin offers above the provider's standard one,
/// by kwwk's `ServiceTier` names: `priority` (Codex's Fast) and
/// `ultrafast`. A model is offered only those its provider's catalog lists
/// for it (`AgentAccount.serviceTiers`); absent is the standard tier.
public enum AgentServiceTier: String, Codable, Sendable, CaseIterable {
    case priority, ultrafast
}

/// What the reader tuned for the model in use, sent with every run that
/// model answers: the window its context is sized from, and the endpoints
/// and image model of its own, where the saved configuration's are not what
/// this model should use.
///
/// It travels with `agentOpen` and `agentPrompt` instead of being written
/// into the saved sign-in, so a figure the reader tries applies from the
/// next message on, and leaves the configuration, its key and every other
/// model of it exactly as they were. A field left nil keeps what the
/// configuration says, which is the state before the reader tuned anything.
public struct AgentModelTuning: Codable, Sendable, Equatable {
    /// The context window in tokens, within `ModelContextWindow.validRange`.
    public var contextWindow: Int?
    /// The Base URL this model's chat requests go to.
    public var textEndpoint: String?
    /// The Base URL this model's image requests go to.
    public var imageEndpoint: String?
    /// The model images are generated with in this conversation.
    public var imageModel: String?

    public init(
        contextWindow: Int? = nil,
        textEndpoint: String? = nil,
        imageEndpoint: String? = nil,
        imageModel: String? = nil,
    ) {
        self.contextWindow = contextWindow
        self.textEndpoint = textEndpoint
        self.imageEndpoint = imageEndpoint
        self.imageModel = imageModel
    }

    /// Nothing tuned: the saved configuration's own values are used, as
    /// they were before the control existed.
    public var isEmpty: Bool {
        contextWindow == nil && textEndpoint == nil && imageEndpoint == nil && imageModel == nil
    }
}

// FORK-PERSONALISATION: gửi ngay mở phiên con (owner, 12/12/2026)
/// The conversation a new one was opened from: the app's Send Now, which takes
/// a message out of a conversation in the middle of a turn and starts another
/// one beside it in the same project, leaving that turn to run on untouched.
/// The new conversation is told in its system-state block where it came from,
/// so the reader's own words cross over whole. Nil for a conversation the
/// reader started; an agent's open never carries one (its lineage is the
/// host's to record).
public struct AgentOpenedFrom: Codable, Sendable, Equatable {
    /// The conversation's session ID: apelin://conversation/<id> opens it.
    public var sessionID: String
    /// Its name as the app showed it when the new conversation started.
    public var title: String?

    public init(sessionID: String, title: String? = nil) {
        self.sessionID = sessionID
        self.title = title
    }
}

public struct AgentOpenRequest: OperationRequest {
    public typealias Response = AgentOpenResponse
    public static let operation = AppOperation.agentOpen
    /// The project's `projectID`; or name it with `projectName`.
    public var projectID: String?
    /// `Projects/<name>`, when the caller knows the name rather than the id.
    public var projectName: String?
    /// A UUID-named workspace under Temporary, when this chat has no project.
    public var temporaryID: String?
    /// Reopen the same persisted conversation after its worker has ended.
    public var sessionID: String?
    /// The provider; nil is GitHub Copilot.
    public var provider: AgentProvider?
    /// A model identifier from the app's model settings; nil is the default.
    public var model: String?
    /// The saved configuration of `provider` the app picked
    /// (`AgentProfileID`); nil is the provider's own, first one.
    public var profileID: String?
    public var approvalMode: ApprovalMode
    /// Ask Before Using the Screen (`ScreenConsent`): nil is on. An agent's
    /// open takes its opener's, whatever it sends.
    public var asksBeforeScreen: Bool?
    // FORK-PERSONALISATION: chế độ tự nhận sửa tệp và chỉ bàn (owner, 09/12/2026)
    /// Propose-only: the session reads and talks and changes nothing. Every
    /// tool that would change the device is refused in the worker
    /// (`ApprovalPolicy.evaluate`), so the agent presents a plan instead of
    /// carrying it out; nil is off. An agent's open takes its opener's.
    public var proposeOnly: Bool?
    /// A file change inside the project goes ahead without the diff card:
    /// `apelin_file_write`, `apelin_file_create`, `apelin_file_edit` and
    /// `apelin_file_revert`. It says nothing about any other tool, and
    /// nothing in Full mode, which already asks nothing; nil is off.
    public var autoAcceptFileEdits: Bool?
    public var reasoningEffort: AgentReasoningEffort?
    public var serviceTier: AgentServiceTier?
    /// What the reader tuned for this model; nil keeps the configuration's.
    public var tuning: AgentModelTuning?
    /// A first prompt, submitted as soon as the session is open.
    public var prompt: String?
    /// End the session (its task) when the first run finishes: `succeeded`
    /// when it completed, `failed` or `cancelled` otherwise. For headless
    /// runs that follow the session task until it ends.
    public var closeWhenFinished: Bool?
    /// A name for the conversation, from an agent's apelin_conversation_create;
    /// the host keeps it as the session's title and puts it on
    /// `conversationOpened`.
    public var title: String?
    // FORK-PERSONALISATION: gửi ngay mở phiên con (owner, 12/12/2026)
    /// The conversation the app opened this one from, when it started it
    /// beside a turn that was still running: the new conversation's
    /// `<system-state>` block says so, and the host records it as its opener
    /// for the sidebar's tree. Nil for a conversation the reader started.
    public var openedFrom: AgentOpenedFrom?
    /// Written by the host, never the caller's (it drops what a caller
    /// sends): the app is continuing a conversation no message has reached
    /// since this session host started, so the device may have rebooted and
    /// roothide may have renamed the bootstrap's root since it last ran. The
    /// worker says so in the next message's `<system-state>` when the
    /// conversation has history.
    public var hostRestarted: Bool?

    public init(
        projectID: String? = nil,
        projectName: String? = nil,
        temporaryID: String? = nil,
        sessionID: String? = nil,
        provider: AgentProvider? = nil,
        model: String? = nil,
        profileID: String? = nil,
        approvalMode: ApprovalMode = .confirm,
        asksBeforeScreen: Bool? = nil,
        proposeOnly: Bool? = nil,
        autoAcceptFileEdits: Bool? = nil,
        reasoningEffort: AgentReasoningEffort? = nil,
        serviceTier: AgentServiceTier? = nil,
        tuning: AgentModelTuning? = nil,
        prompt: String? = nil,
        closeWhenFinished: Bool? = nil,
        title: String? = nil,
        openedFrom: AgentOpenedFrom? = nil,
        hostRestarted: Bool? = nil,
    ) {
        self.projectID = projectID
        self.projectName = projectName
        self.temporaryID = temporaryID
        self.sessionID = sessionID
        self.provider = provider
        self.model = model
        self.profileID = profileID
        self.approvalMode = approvalMode
        self.asksBeforeScreen = asksBeforeScreen
        self.proposeOnly = proposeOnly
        self.autoAcceptFileEdits = autoAcceptFileEdits
        self.reasoningEffort = reasoningEffort
        self.serviceTier = serviceTier
        self.tuning = tuning
        self.prompt = prompt
        self.closeWhenFinished = closeWhenFinished
        self.title = title
        self.openedFrom = openedFrom
        self.hostRestarted = hostRestarted
    }
}

public struct AgentOpenResponse: Codable, Sendable, Equatable {
    public var sessionID: String
    public var task: TaskHandle

    public init(sessionID: String, task: TaskHandle) {
        self.sessionID = sessionID
        self.task = task
    }
}

/// Input files travel as descriptors; names are display metadata, never paths.
public struct AgentInputAttachment: Codable, Sendable, Equatable {
    public var descriptor: DescriptorSlot
    public var name: String
    public var mimeType: String
    public init(descriptor: DescriptorSlot, name: String, mimeType: String) {
        self.descriptor = descriptor
        self.name = name
        self.mimeType = mimeType
    }
}

/// A saved file relative to the session workspace, usable after replay.
public struct AgentAttachment: Codable, Sendable, Hashable {
    public var path: String
    public var name: String
    public var mimeType: String
    public init(path: String, name: String, mimeType: String) {
        self.path = path
        self.name = name
        self.mimeType = mimeType
    }
}

public struct AgentPromptRequest: OperationRequest {
    public typealias Response = Acknowledged
    public static let operation = AppOperation.agentPrompt
    public var sessionID: String
    public var text: String
    public var messageID: UUID?
    public var provider: AgentProvider?
    public var model: String?
    /// The saved configuration of `provider` this run uses
    /// (`AgentProfileID`); nil is the provider's own, first one.
    public var profileID: String?
    public var reasoningEffort: AgentReasoningEffort?
    public var serviceTier: AgentServiceTier?
    /// What the reader tuned for this model; nil keeps the configuration's.
    /// Sent with every message, so a change applies to the next one.
    public var tuning: AgentModelTuning?
    public var attachments: [AgentInputAttachment]?
    public var approvalMode: ApprovalMode?
    /// Ask Before Using the Screen (`ScreenConsent`), as the app has it now;
    /// nil leaves the session's as it is, as a nil `approvalMode` does. The
    /// host drops it from an agent's prompt.
    public var asksBeforeScreen: Bool?
    // FORK-PERSONALISATION: chế độ tự nhận sửa tệp và chỉ bàn (owner, 09/12/2026)
    /// Propose-only and auto-accept a file change, as the app has them now;
    /// nil leaves the session's as it is, and the host drops both from an
    /// agent's prompt, as it does `asksBeforeScreen`.
    public var proposeOnly: Bool?
    public var autoAcceptFileEdits: Bool?
    /// The session whose agent sent this, written by the host for an
    /// agent's prompt and cleared for the app's; the worker records it on
    /// the `prompt` event as `from`.
    public var fromSessionID: String?
    /// The message this one is sent again in place of, when a model failed
    /// to answer it and another candidate answers the same request
    /// (`ChatRuntime`): the worker records it on the `prompt` event as
    /// `retryOf`, and the app keeps one row for both messages.
    public var retryOf: UUID?

    public init(
        sessionID: String,
        text: String,
        messageID: UUID? = nil,
        attachments: [AgentInputAttachment]? = nil,
        provider: AgentProvider? = nil,
        model: String? = nil,
        profileID: String? = nil,
        reasoningEffort: AgentReasoningEffort? = nil,
        serviceTier: AgentServiceTier? = nil,
        tuning: AgentModelTuning? = nil,
        approvalMode: ApprovalMode? = nil,
        asksBeforeScreen: Bool? = nil,
        proposeOnly: Bool? = nil,
        autoAcceptFileEdits: Bool? = nil,
        fromSessionID: String? = nil,
        retryOf: UUID? = nil,
    ) {
        self.sessionID = sessionID
        self.text = text
        self.messageID = messageID
        self.provider = provider
        self.model = model
        self.profileID = profileID
        self.reasoningEffort = reasoningEffort
        self.serviceTier = serviceTier
        self.tuning = tuning
        self.attachments = attachments
        self.approvalMode = approvalMode
        self.asksBeforeScreen = asksBeforeScreen
        self.proposeOnly = proposeOnly
        self.autoAcceptFileEdits = autoAcceptFileEdits
        self.fromSessionID = fromSessionID
        self.retryOf = retryOf
    }
}

public struct AgentSteerRequest: OperationRequest {
    public typealias Response = Acknowledged
    public static let operation = AppOperation.agentSteer
    public var sessionID: String
    public var text: String

    public init(sessionID: String, text: String) {
        self.sessionID = sessionID
        self.text = text
    }
}

public struct AgentAbortRequest: OperationRequest {
    public typealias Response = Acknowledged
    public static let operation = AppOperation.agentAbort
    public var sessionID: String
    public init(sessionID: String) {
        self.sessionID = sessionID
    }
}

// FORK-PERSONALISATION: gửi ngay trên tin đang chờ (owner, 12/12/2026)
/// Takes one message out of a running turn's queue by id, so that turn never
/// reads it: the session records `queuedMessagesDropped` naming that one id,
/// and the app's faded row goes. `withdrawn` is false when the turn has
/// already taken the message — or nothing was queued under that id — and it
/// then stays in the conversation where it is.
public struct AgentWithdrawRequest: OperationRequest {
    public typealias Response = AgentWithdrawResponse
    public static let operation = AppOperation.agentWithdraw
    public var sessionID: String
    public var messageID: UUID

    public init(sessionID: String, messageID: UUID) {
        self.sessionID = sessionID
        self.messageID = messageID
    }
}

/// Whether the message was still waiting: false means the run had taken it.
public struct AgentWithdrawResponse: Codable, Sendable, Hashable {
    public var withdrawn: Bool

    public init(withdrawn: Bool) {
        self.withdrawn = withdrawn
    }
}

public struct AgentRewindRequest: OperationRequest {
    public typealias Response = AgentRewindResponse
    public static let operation = AppOperation.agentRewind
    public var sessionID: String
    /// The user message the conversation goes back to. It and everything
    /// before it stays; its answer and every later message go.
    public var messageID: UUID

    public init(sessionID: String, messageID: UUID) {
        self.sessionID = sessionID
        self.messageID = messageID
    }
}

/// What a rewind put back: the files it restored from the copies the turn
/// kept, and the last event number still in the session's log.
public struct AgentRewindResponse: Codable, Sendable, Hashable {
    public var restoredFiles: Int
    public var lastSeq: UInt64

    public init(restoredFiles: Int, lastSeq: UInt64) {
        self.restoredFiles = restoredFiles
        self.lastSeq = lastSeq
    }
}

/// Compacts the conversation now, as the session does on its own when its
/// context fills: the earlier messages become a summary the model reads,
/// natively where the provider can, and the recent ones stay as they are.
/// The app's alone, between runs: refused `conflict` while a run goes or
/// another compaction does. The answer comes once it has started; the
/// session's task says how it went, `compactionStarted` then
/// `compactionFinished` {outcome, messagesCompacted?, message?, summary?},
/// and `agentAbort` stops it.
public struct AgentCompactRequest: OperationRequest {
    public typealias Response = Acknowledged
    public static let operation = AppOperation.agentCompact
    public var sessionID: String
    public init(sessionID: String) {
        self.sessionID = sessionID
    }
}

/// How a compaction ended: the payload of `compactionFinished`.
public struct AgentCompactionResult: Codable, Sendable, Hashable {
    public enum Outcome: String, Codable, Sendable, Hashable {
        /// The earlier messages are a summary now.
        case compacted
        /// Everything is still recent enough to be kept as it is.
        case tooShort
        case cancelled
        case failed
    }

    public var outcome: Outcome
    /// How many messages the summary took the place of, when compacted.
    public var messagesCompacted: Int?
    /// Why it failed, in the provider's words where it gave any.
    public var message: String?
    /// When compacted, the summary the conversation now goes on from, as
    /// the reader sees it: kwwk's recap without its markup. Bounded by the
    /// recap's own budget, about 1,800 tokens. Absent from events recorded
    /// before it was kept.
    public var summary: String?

    public init(outcome: Outcome, messagesCompacted: Int? = nil, message: String? = nil, summary: String? = nil) {
        self.outcome = outcome
        self.messagesCompacted = messagesCompacted
        self.message = message
        self.summary = summary
    }
}

public struct AgentApproveRequest: OperationRequest {
    public typealias Response = Acknowledged
    public static let operation = AppOperation.agentApprove
    public var sessionID: String
    public var approvalID: String
    public var decision: ApprovalDecision
    /// Absent is `.once`.
    public var scope: ApprovalScope?
    /// The app checked the device owner for this decision (Face ID, Touch
    /// ID or the passcode, or the device has no passcode). The host takes
    /// an approval of a shell_run as root only with it; the console never
    /// sends it, so a script file cannot approve one.
    public var ownerVerified: Bool?

    public init(
        sessionID: String,
        approvalID: String,
        decision: ApprovalDecision,
        scope: ApprovalScope? = nil,
        ownerVerified: Bool? = nil,
    ) {
        self.sessionID = sessionID
        self.approvalID = approvalID
        self.decision = decision
        self.scope = scope
        self.ownerVerified = ownerVerified
    }
}

public struct AgentAttachRequest: TaskAttachRequest {
    public static let operation = AppOperation.agentAttach
    public var taskID: TaskID
    public var afterSeq: EventSeq
    public var waitMilliseconds: Int

    public init(taskID: TaskID, afterSeq: EventSeq = .start, waitMilliseconds: Int = Self.defaultWaitMilliseconds) {
        self.taskID = taskID
        self.afterSeq = afterSeq
        self.waitMilliseconds = waitMilliseconds
    }
}

public struct AgentListRequest: OperationRequest {
    public typealias Response = AgentListResponse
    public static let operation = AppOperation.agentList
    /// Only this project's sessions, named by its `projectID` or its folder;
    /// absent, every project's for the app, the caller's own for an agent in
    /// a project, and every project's it may reach for one in General Chat.
    public var projectID: String?
    public var projectName: String?

    public init(projectID: String? = nil, projectName: String? = nil) {
        self.projectID = projectID
        self.projectName = projectName
    }
}

public struct AgentListResponse: Codable, Sendable, Equatable {
    /// For an agent, the sessions that have not run since the session host
    /// started too, each by its newest task, which has ended.
    public var sessions: [AgentSessionSummary]
    /// How many projects an agent in General Chat may not list without the
    /// user's approval (Strict), left out of a list that named none; absent
    /// when none was.
    public var unreachedProjects: Int?
    public init(sessions: [AgentSessionSummary] = [], unreachedProjects: Int? = nil) {
        self.sessions = sessions
        self.unreachedProjects = unreachedProjects
    }
}

public struct AgentCloseRequest: OperationRequest {
    public typealias Response = Acknowledged
    public static let operation = AppOperation.agentClose
    public var sessionID: String
    public init(sessionID: String) {
        self.sessionID = sessionID
    }
}

public extension ApelinService {
    func agentOpen(_ request: AgentOpenRequest = AgentOpenRequest()) async throws -> AgentOpenResponse {
        try await send(request)
    }

    func agentPrompt(sessionID: String, text: String) async throws {
        _ = try await send(AgentPromptRequest(sessionID: sessionID, text: text))
    }

    func agentSteer(sessionID: String, text: String) async throws {
        _ = try await send(AgentSteerRequest(sessionID: sessionID, text: text))
    }

    func agentAbort(sessionID: String) async throws {
        _ = try await send(AgentAbortRequest(sessionID: sessionID))
    }

    // FORK-PERSONALISATION: gửi ngay trên tin đang chờ (owner, 12/12/2026)
    /// Whether the message was still queued and is now out of the turn.
    func agentWithdraw(sessionID: String, messageID: UUID) async throws -> Bool {
        let response = try await send(AgentWithdrawRequest(sessionID: sessionID, messageID: messageID))
        return response.withdrawn
    }

    func agentRewind(sessionID: String, messageID: UUID) async throws -> AgentRewindResponse {
        try await send(AgentRewindRequest(sessionID: sessionID, messageID: messageID))
    }

    func agentCompact(sessionID: String) async throws {
        _ = try await send(AgentCompactRequest(sessionID: sessionID))
    }

    func agentApprove(
        sessionID: String,
        approvalID: String,
        decision: ApprovalDecision,
        scope: ApprovalScope? = nil,
        ownerVerified: Bool? = nil,
    ) async throws {
        _ = try await send(AgentApproveRequest(
            sessionID: sessionID,
            approvalID: approvalID,
            decision: decision,
            scope: scope,
            ownerVerified: ownerVerified,
        ))
    }

    func agentAttach(_ request: AgentAttachRequest) async throws -> TaskEventBatch {
        try await send(request)
    }

    func agentList(projectID: String? = nil, projectName: String? = nil) async throws -> AgentListResponse {
        try await send(AgentListRequest(projectID: projectID, projectName: projectName))
    }

    func agentClose(sessionID: String) async throws {
        _ = try await send(AgentCloseRequest(sessionID: sessionID))
    }
}
