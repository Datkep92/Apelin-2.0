import struct ApelinCore.MemorySnapshot
import struct ApelinCore.MemoryStore
import enum ApelinCore.MemoryStoreError
import struct ApelinProtocol.AgentPlanViolation
// FORK-PERSONALISATION: công cụ todo_update, danh sách việc còn lại (owner, 2026-12-10)
import struct ApelinProtocol.AgentTodoViolation
import enum ApelinProtocol.AgentToolName
import struct ApelinProtocol.ApelinError
import enum ApelinProtocol.BuildBootstrap
import enum ApelinProtocol.RunCodeSpec
import Foundation
import KWWKAgent
import KWWKAI

public struct ToolDeniedError: Error, LocalizedError {
    public var message: String
    public var errorDescription: String? {
        message
    }
}

/// Gathers the facts of a call, puts it through the approval gate, then runs
/// it: file tools here, everything else through the host backend.
actor ToolRunner {
    let sessionID: String
    let project: ProjectIdentity
    let root: ScopedRoot
    private var policy: ApprovalPolicy
    let backend: any AgentHostBackend
    let digests: any ApprovalDigestStore
    let gate: ApprovalGate
    let memory: MemoryStore?
    let skills: URL?
    /// Where the read tools reach besides the project.
    let readOnlyRoots: ReadOnlyRoots
    /// Writes an event to the session's log: apelin_notification_send's `notice`.
    let record: (@Sendable (AgentSessionEvent) async throws -> Void)?
    let webFetch: WebFetch
    let httpRequest: HTTPRequest
    let webSearch: WebSearch
    let javaScript: JavaScript
    var imageGeneration: ImageGeneration
    /// FORK-PERSONALISATION: hook vòng đời công cụ (owner, 09/12/2026).
    /// The user's own pre/post commands around every call (`ToolHooks`),
    /// read from the file on each one, so a change reaches this session.
    let hooks: ToolHooks
    // FORK-PERSONALISATION: công cụ điều khiển trang web trong chat (owner, 10/12/2026)
    /// The mailbox the app and this worker trade a request for the chat's web
    /// page over (`apelin_page`). Built from the process's data folder, so it
    /// is the app's own `web-panel/`; a test passes its own folder.
    let webPanel: WebPageTool.Mailbox
    // FORK-PERSONALISATION: việc nền cho lệnh dài (owner, 2026-12-10)
    /// The commands this session handed to the background (`shell_run` and
    /// `code_run` with `background: true`), read back with
    /// `apelin_background_result`. It lives with the session's runner, so
    /// closing the session cancels what is still running.
    let background: BackgroundJobs

    /// A model change between runs also changes which saved sign-in the image
    /// tool sends with its request; it must not keep the previous one's key.
    func setImageCredential(_ credential: ImageGeneration.Credential?) {
        imageGeneration.credential = credential
    }
    // FORK-PERSONALISATION: trợ lý phụ đọc hộ apelin_explore (owner, 2026-12-10)
    /// Wires the read-only helper once the session's own agent exists, since
    /// the helper reuses its model and stream wiring.
    func setSubAgent(_ host: SubAgent.Host?) {
        subAgent = host
    }
    // FORK-PERSONALISATION: kỹ năng cấp công cụ cho trợ lý phụ (owner, 2026-12-10)
    /// This session's MCP tools, as `agentTools(mcp:)` is given them: what a
    /// skill's `tools:` line may name for the read-only helper. The session
    /// wires them once it has them, beside the helper's host.
    private var sessionMCPTools: [AgentTool] = []

    func setSessionMCPTools(_ tools: [AgentTool]) {
        sessionMCPTools = tools
    }
    /// The agent tool extensions' sessions, opened as their tools are called.
    let toolExtensions: ToolExtensionSessions
    private var notices = UserNotices()
    /// The session's plan, written by `plan_update` and read by the app's
    /// plan bar (`AgentPlanRequest`). The session makes one and hands it to
    /// the runner, so the tool and the bar write the same plan.
    let plan: SessionPlan?
    // FORK-PERSONALISATION: công cụ todo_update, danh sách việc còn lại (owner, 2026-12-10)
    /// The session's to-do list, written by `todo_update`: the work that
    /// outlives the turn, kept apart from the plan above.
    let todos: SessionTodo?
    // FORK-PERSONALISATION: trợ lý phụ đọc hộ apelin_explore (owner, 2026-12-10)
    /// The read-only helper (`apelin_explore`): how a nested agent is built
    /// with this session's model. The session wires it after the agent exists;
    /// nil where it cannot be started.
    var subAgent: SubAgent.Host?

    init(
        sessionID: String,
        project: ProjectIdentity,
        root: ScopedRoot,
        policy: ApprovalPolicy,
        backend: any AgentHostBackend,
        digests: any ApprovalDigestStore,
        gate: ApprovalGate,
        memory: MemoryStore? = nil,
        skills: URL? = nil,
        readOnlyRoots: ReadOnlyRoots = .none,
        record: (@Sendable (AgentSessionEvent) async throws -> Void)? = nil,
        plan: SessionPlan? = nil,
        todos: SessionTodo? = nil,
        // FORK-PERSONALISATION: trợ lý phụ đọc hộ apelin_explore (owner, 2026-12-10)
        subAgent: SubAgent.Host? = nil,
        webFetch: WebFetch = .shared,
        httpRequest: HTTPRequest = .shared,
        webSearch: WebSearch = .shared,
        javaScript: JavaScript = .shared,
        imageGeneration: ImageGeneration = ImageGeneration(credential: nil),
        // FORK-PERSONALISATION: hook vòng đời công cụ (owner, 09/12/2026)
        hooks: ToolHooks = .none,
        // FORK-PERSONALISATION: công cụ điều khiển trang web trong chat (owner, 10/12/2026)
        webPanel: WebPageTool.Mailbox = .current,
        // FORK-PERSONALISATION: IDE C6 — so viec nen ben vung (owner, 2026-12-16)
        backgroundJobs: BackgroundJobs = BackgroundJobs(),
    ) {
        self.sessionID = sessionID
        self.project = project
        self.root = root
        self.policy = policy
        self.backend = backend
        self.digests = digests
        self.gate = gate
        self.memory = memory
        self.skills = skills
        self.readOnlyRoots = readOnlyRoots
        self.record = record
        self.plan = plan
        self.todos = todos
        // FORK-PERSONALISATION: trợ lý phụ đọc hộ apelin_explore (owner, 2026-12-10)
        self.subAgent = subAgent
        self.webFetch = webFetch
        self.httpRequest = httpRequest
        self.webSearch = webSearch
        self.javaScript = javaScript
        self.imageGeneration = imageGeneration
        self.hooks = hooks
        // FORK-PERSONALISATION: công cụ điều khiển trang web trong chat (owner, 10/12/2026)
        self.webPanel = webPanel
        // FORK-PERSONALISATION: IDE C6 — so viec nen ben vung (owner, 2026-12-16)
        self.background = backgroundJobs
        toolExtensions = ToolExtensionSessions(backend: backend)
    }

    @discardableResult
    func setMode(_ mode: ApprovalMode) -> Bool {
        guard policy.mode != mode else { return false }
        policy.mode = mode
        return true
    }

    var approvalMode: ApprovalMode {
        policy.mode
    }

    func setAsksBeforeScreen(_ asks: Bool) {
        policy.asksBeforeScreen = asks
    }

    var asksBeforeScreen: Bool {
        policy.asksBeforeScreen
    }

    // FORK-PERSONALISATION: chế độ tự nhận sửa tệp và chỉ bàn (owner, 09/12/2026)
    /// Propose-only: the gate refuses whatever changes anything, in every
    /// mode, the run's reading of it included.
    func setProposeOnly(_ on: Bool) {
        policy.proposeOnly = on
    }

    var proposeOnly: Bool {
        policy.proposeOnly
    }

    /// Accept project file edits on my own: a write, a create or an edit goes
    /// through with no card, while every other tool asks as it did.
    func setAutoAcceptFileEdits(_ on: Bool) {
        policy.autoAcceptFileEdits = on
    }

    /// A run ended: the next one may send its own notices.
    func turnEnded() {
        notices.turnEnded()
    }

    // FORK-PERSONALISATION: hook vòng đời công cụ (owner, 09/12/2026)
    /// Runs the hooks of a lifecycle event — the session opening or closing,
    /// or a run about to ask the model or just finished. No tool is named, so
    /// only a hook whose `tool` is `*` matches. Nothing is refused here: the
    /// outcome carries the hooks' notes, which the session logs.
    func fireLifecycleHook(_ event: ToolHook.Event) async -> ToolHooks.Outcome {
        await hooks.fire(
            event,
            tool: "",
            toolInput: "{}",
            projectRoot: root.path,
            workingDirectory: root.path,
        )
    }

    /// The session closes: the extensions it started go with it.
    func closeToolExtensions() async {
        await toolExtensions.closeAll()
    }

    // FORK-PERSONALISATION: việc nền cho lệnh dài (owner, 2026-12-10)
    /// The session closes: the commands it has still running in the
    /// background go with it, so none is left to finish into nothing.
    func closeBackgroundJobs() async {
        await background.cancelAll()
    }

    static let maxImageBytes = 4 * 1024 * 1024

    /// kwwk tool definitions for the §7 tools, then wrapped MCP tools, then
    /// the tools of the agent tool extensions offered.
    nonisolated func agentTools(mcp: [AgentTool], extensions: [OfferedToolExtension] = []) -> [AgentTool] {
        let offered = AgentToolName.allCases.filter { !project.isTemporary || !$0.isProjectOnly }
        var tools = offered.map { name in
            AgentTool(
                name: name.rawValue,
                label: name.rawValue,
                description: name.summary,
                parameters: ToolReason.adding(to: name.parameters),
            ) { id, args, cancellation, _ in
                try await self.run(
                    .local(name),
                    toolCallID: id,
                    arguments: ToolReason.removing(from: args),
                    cancellation: cancellation,
                    mcp: nil,
                )
            }
        }
        for tool in mcp {
            var wrapped = tool
            let inner = tool.execute
            let name = tool.name
            wrapped.parameters = ToolReason.adding(to: tool.parameters)
            wrapped.execute = { id, args, cancellation, update in
                try await self.run(
                    .mcp(name),
                    toolCallID: id,
                    arguments: ToolReason.removing(from: args),
                    cancellation: cancellation,
                ) { args in
                    try await inner(id, args, cancellation, update)
                }
            }
            tools.append(wrapped)
        }
        for definition in extensions.flatMap(\.definitions) {
            let extensionTool = definition.tool
            var agentTool = AgentTool(
                name: extensionTool.name,
                label: extensionTool.name,
                description: definition.description,
                parameters: definition.parameters,
            ) { id, args, cancellation, _ in
                try await self.run(
                    .toolExtension(extensionTool),
                    toolCallID: id,
                    arguments: ToolReason.removing(from: args),
                    cancellation: cancellation,
                    mcp: nil,
                )
            }
            // A blank optional argument is dropped before kwwk holds the
            // call to the schema, which an empty enum or `minLength` fails.
            agentTool.omitsBlankOptionalArguments = true
            tools.append(agentTool)
        }
        return tools
    }

    // MARK: - Gate

    func run(
        _ tool: InvocationFacts.Tool,
        toolCallID: String,
        arguments: JSONValue,
        cancellation: CancellationHandle?,
        mcp: (@Sendable (JSONValue) async throws -> AgentToolResult)?,
    ) async throws -> AgentToolResult {
        let arguments = switch tool {
        case let .local(name): ToolArguments.normalized(arguments, for: name)
        // The host holds the arguments to the extension's own schema.
        case let .toolExtension(tool): ToolArguments.normalized(arguments, keeping: tool.required)
        case .mcp: arguments
        }
        // Before the gate: a workspace that declares no build has nothing to
        // run or approve.
        if case .local(.projectBuild) = tool, ProjectBuildSystem.read(in: root) == .external,
           ProjectBuildSystem.externalScript(in: root) == nil
        {
            throw ToolDeniedError(message: ProjectBuildSystem.externalBuildRefusal)
        }
        let facts = try await gatherFacts(tool, arguments: arguments)
        let workingDirectory = arguments.argString("cwd") ?? "."
        let toolName = tool.name
        // FORK-PERSONALISATION: hook vòng đời công cụ (owner, 09/12/2026)
        // The user's preTool hooks run before anything else does: one that
        // exits non-zero refuses the call and its own words are the tool's
        // answer, so nothing is written, asked or run behind a refusal.
        let cancelled: @Sendable () -> Bool = {
            do {
                try cancellation?.throwIfCancelled()
                return false
            } catch {
                return true
            }
        }
        let before = await hooks.fire(
            .preTool,
            tool: toolName,
            toolInput: arguments.canonicalJSON,
            projectRoot: root.path,
            workingDirectory: workingDirectory,
            cancelled: cancelled,
        )
        if before.blocked {
            return text(before.notes.joined(separator: "\n\n"))
        }
        // A grant for an extension's tool holds for the version it was
        // given for: an upgrade mid-session asks again.
        let bound: String? = if case let .toolExtension(tool) = tool {
            "\(tool.extensionID) \(tool.extensionVersion)"
        } else {
            facts.description?.digest
        }
        let fingerprint = ApprovalFingerprint.make(
            tool: toolName,
            arguments: arguments,
            workingDirectory: workingDirectory,
            projectID: project.id,
            digest: bound,
        )

        let ask = { (reason: String, detail: ApprovalDetail) async throws -> ApprovalEvidence in
            try await self.askUser(
                tool,
                toolName: toolName,
                toolCallID: toolCallID,
                arguments: arguments,
                workingDirectory: workingDirectory,
                fingerprint: fingerprint,
                reason: reason,
                detail: detail,
                cancellation: cancellation,
            )
        }
        let hostRefusal = "Apelin could not confirm that this command is one of your approved presets. Review it before running."
        var evidence: ApprovalEvidence
        switch policy.evaluate(facts, root: root) {
        case let .allow(allowed):
            evidence = allowed
        case let .deny(reason):
            throw ToolDeniedError(message: "refused: \(reason)\(readOnlyNote(tool))")
        case let .ask(reason, detail):
            evidence = try await ask(reason, detail)
        }
        // FORK-PERSONALISATION: full-asks-nothing for a project file too
        // (owner, 2026-12-09).
        // Nothing goes into the project before the user has seen the change
        // (owner, 2026-12-09): outside Full mode a write, a create or an edit
        // is shown as its diff — the file, what it does to it, the lines
        // added and removed — and nothing is written until it is agreed to.
        // Declining writes nothing, and the tool answers the model that the
        // user declined it. Full mode writes without asking, as it does for
        // every other tool. The preview resolves the path without the walk
        // for `.git` files, which the write itself does once
        // (`ScopedRoot.resolveForWrite`): a git directory does not change
        // what the card says, and the write refuses it anyway.
        // FORK-PERSONALISATION: chế độ tự nhận sửa tệp và chỉ bàn (owner, 09/12/2026)
        // With "accept project file edits on my own" on, that standing answer
        // takes the place of the card: the write, create or edit goes through
        // with nothing shown. Every other tool still asks as it did, and the
        // gate above refused anything Propose-only does not allow.
        if policy.mode != .full, !policy.autoAcceptFileEdits,
           let change = ProjectFileTools(root: root).preview(for: tool, arguments: arguments)
        {
            let word = switch change.action {
            case .create: "Create"
            case .write: "Replace"
            case .edit: "Edit"
            }
            evidence = try await ask("\(word) \(change.path)?", .fileChange(change))
        }
        try cancellation?.throwIfCancelled()

        var result: AgentToolResult
        if let mcp {
            result = try await mcp(arguments)
        } else if case let .toolExtension(tool) = tool {
            result = try await runExtension(tool, arguments: arguments, cancellation: cancellation)
        } else {
            guard case let .local(name) = tool else { throw ToolDeniedError(message: "unknown tool") }
            var context = HostCallContext(
                sessionID: sessionID,
                project: project,
                toolCallID: toolCallID,
                approval: evidence,
            )
            do {
                result = try await execute(
                    name,
                    arguments: arguments,
                    facts: facts,
                    context: context,
                    cancellation: cancellation,
                )
            } catch let refusal as HostRefusedPresetError {
                // The host's preset rule is the one that counts: where it does
                // not count this call, the user decides, as for any command no
                // preset covers, and the call goes again with that approval.
                // Nothing is remembered: the host's answer depends on the
                // repository (a `.git` made, a `.gitmodules` removed), so the
                // next call is sent as a preset again and the host decides.
                guard case .preset = evidence, let command = facts.command else { throw refusal }
                context.approval = try await ask(hostRefusal, .command(command))
                try cancellation?.throwIfCancelled()
                result = try await execute(
                    name,
                    arguments: arguments,
                    facts: facts,
                    context: context,
                    cancellation: cancellation,
                )
            }
            // It really ran, and without an error: the step of the plan that
            // says so may now cite it as evidence, and nothing else may.
            await plan?.noteRan(name)
        }
        // FORK-PERSONALISATION: hook vòng đời công cụ (owner, 09/12/2026)
        // The postTool hooks run once the tool has finished, and what they
        // say goes beside the result the model reads.
        let after = await hooks.fire(
            .postTool,
            tool: toolName,
            toolInput: arguments.canonicalJSON,
            projectRoot: root.path,
            workingDirectory: workingDirectory,
            cancelled: cancelled,
        )
        return withHookNotes(result, before.notes + after.notes)
    }

    /// The tool's result with each hook's words after it: what a `preTool`
    /// hook printed before the call, and what a `postTool` hook printed
    /// after it.
    private func withHookNotes(_ result: AgentToolResult, _ notes: [String]) -> AgentToolResult {
        guard !notes.isEmpty else { return result }
        var result = result
        for note in notes {
            result.content.append(.text(TextContent(text: note)))
        }
        return result
    }

    /// Asks the user about one call — unless it is one they approved for
    /// this session — and answers the evidence to send, or throws when they
    /// decline.
    private func askUser(
        _ tool: InvocationFacts.Tool,
        toolName: String,
        toolCallID: String,
        arguments: JSONValue,
        workingDirectory: String,
        fingerprint: String,
        reason: String,
        detail: ApprovalDetail,
        cancellation: CancellationHandle?,
    ) async throws -> ApprovalEvidence {
        let sessionScope = Self.allowsSessionScope(tool, detail: detail)
        if sessionScope, await gate.isRemembered(fingerprint) {
            return .user(requestID: ApprovalEvidence.sessionRequestID, fingerprint: fingerprint)
        }
        let request = ApprovalRequest(
            id: UUID().uuidString,
            toolCallID: toolCallID,
            tool: toolName,
            arguments: arguments.canonicalJSON,
            workingDirectory: workingDirectory,
            projectID: project.id,
            fingerprint: fingerprint,
            reason: reason,
            detail: detail,
            allowsSessionScope: sessionScope,
        )
        switch await gate.request(request, cancellation: cancellation) {
        case .approve:
            return .user(requestID: request.id, fingerprint: fingerprint)
        case let .deny(reason):
            throw ToolDeniedError(message: "the user declined this call\(reason.map { ": \($0)" } ?? "")")
        }
    }

    /// "For this session" is never offered for package removal or for a
    /// request bound to a description digest: the host's ledger keeps those.
    /// Nor for a push: each one publishes, so each one is asked. Nor for a
    /// toolchain or SDK install, which changes the device for every
    /// project, nor for a call that reaches another project, nor for a
    /// command as root, nor for an issue filed or edited in public as
    /// feedback, nor for a repository made on GitHub or an issue opened on
    /// one, nor for a project's deletion, which cannot be undone, nor for
    /// packages published to the user's package repository, nor for a use
    /// of the screen while Ask Before Using the Screen is on, nor for a
    /// change to a project file: that grant would be bound to the one file
    /// and the one content it was given for, so it could never cover the
    /// next edit, and each change is its own decision.
    static func allowsSessionScope(_ tool: InvocationFacts.Tool, detail: ApprovalDetail) -> Bool {
        switch tool {
        case .local(.packageRemove), .local(.gitPush), .local(.toolchainSetup), .local(.sdkImport),
             .local(.skillSave), .local(.skillRemove), .local(.feedbackSend), .local(.gitCreateRepository),
             .local(.projectDelete), .local(.packagePublish), .local(.feedbackEdit), .local(.gitCreateIssue),
             .local(.skillPropose),
             .local(.codeRun):
            return false
        default:
            break
        }
        switch detail {
        case .gitSettings, .descriptionChanged, .toolchainSetup, .sdkImport, .otherProject, .externalBuild, .skillChange,
             .skillProposal,
             .projectRename, .rootCommand, .feedback, .feedbackEdit, .repositoryCreate, .issueCreate, .projectDelete,
             .packagePublish, .screenControl, .fileChange:
            return false
        case .none, .command, .packageRemoval, .gitPush:
            return true
        }
    }

    /// Puts the project back to the copies kept before `since`, for the
    /// rewind of a whole turn. The copies stay outside the repository.
    func restoreProjectFiles(since: Date) throws -> Int {
        let files = ProjectFileTools(root: root, backups: FileBackups(
            directory: FileBackups.directory(for: project.name),
        ))
        return try files.restoreChanges(since: since)
    }

    // MARK: - Execution

    private func execute(
        _ name: AgentToolName,
        arguments: JSONValue,
        facts: InvocationFacts,
        context: HostCallContext,
        cancellation: CancellationHandle?,
    ) async throws -> AgentToolResult {
        // A copy of what a write replaces is kept beside `Projects/`, not in
        // the project: a rollback never shows up in the user's repository,
        // and `git status` stays what the work made it.
        let files = ProjectFileTools(root: root, backups: FileBackups(
            directory: FileBackups.directory(for: project.name),
        ))
        // FORK-PERSONALISATION: hook vòng đời công cụ (owner, 09/12/2026)
        // `Settings/` holds the hooks file, and no tool call may write the
        // rules that judge it. The file tools refuse it here, with its own
        // words, before anything is resolved or kept as a backup; only the
        // user edits it.
        let writes: Set<AgentToolName> = [.fileWrite, .fileCreate, .fileEdit, .fileRevert]
        if writes.contains(name),
           let path = arguments.argString("path"),
           hooks.protects(path, projectRoot: root.path)
        {
            throw ToolDeniedError(
                message: "refused: \(path) is in Apelin's Settings folder, where the tool hooks are configured. Only the user changes that folder; an agent call never writes a hook that could then approve it.",
            )
        }
        switch name {
        // FORK-PERSONALISATION: trợ lý phụ đọc hộ apelin_explore (owner, 2026-12-10)
        case .explore:
            // A nested, read-only loop: a second agent with its own small
            // message list and its own prompt, offered only the read tools.
            // Its calls run at the `execute` level, under the reading preset,
            // so nothing it reads reaches this session's plan or event log;
            // only the block it answers comes back through the tool result.
            guard let subAgent else {
                throw ToolDeniedError(message: "apelin_explore is unavailable in this session.")
            }
            let task = try arguments.requireString("task").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !task.isEmpty else {
                throw ToolArgumentError("task is empty: say what the helper should read and answer")
            }
            let paths = arguments.argStrings("paths") ?? []
            // FORK-PERSONALISATION: kỹ năng chạy trong ngữ cảnh tách (`context: fork`) (owner, 2026-12-10)
            // A named skill is resolved here and handed to the helper as its
            // brief: its body goes into the helper's own prompt, never this
            // session's, so a `context: fork` skill is followed without its
            // instructions entering the main conversation.
            var brief: SubAgent.SkillBrief?
            if let asked = arguments.argNonEmptyString("skill") {
                guard let skills else {
                    throw ToolDeniedError(message: "apelin_explore cannot read a skill in this session.")
                }
                guard let document = SkillCatalog.document(named: asked, userDirectory: skills) else {
                    let names = SkillCatalog.load(userDirectory: skills).skills.map(\.name).sorted()
                    throw ToolArgumentError("No skill named \(asked). Skills: \(names.joined(separator: ", ")).")
                }
                brief = SubAgent.SkillBrief(name: document.name, instructions: document.body, tools: document.tools)
            }
            let steps = min(SubAgent.maximumStepsLimit, max(1, arguments.argInt("max_steps") ?? SubAgent.maximumStepsDefault))
            // FORK-PERSONALISATION: kỹ năng cấp công cụ cho trợ lý phụ (owner, 2026-12-10)
            // A skill may name the tools its helper holds (`tools:` in its
            // frontmatter); a skill without that line keeps every read tool.
            // The helper is never given more than a reading: a name it may not
            // hold — a write, a shell, an install, a screen or a conversation
            // tool — is refused with its own name and the rest of the list
            // still runs. When nothing is left, the helper is not run at all.
            let offeredMCPTools = sessionMCPTools
            let grant = SubAgent.Grant.resolve(brief?.tools, mcp: Set(offeredMCPTools.map(\.name)))
            let refusal = grant.refused.isEmpty ? nil : SubAgent.refusalMessage(grant.refused)
            if grant.isEmpty, let refusal {
                throw ToolArgumentError(refusal)
            }
            let tools = SubAgent.tools(grant.held, mcp: offeredMCPTools) { held, toolArguments in
                switch held {
                case let .read(name):
                    return try await self.execute(
                        name,
                        arguments: toolArguments,
                        facts: InvocationFacts(tool: .local(name)),
                        context: context,
                        cancellation: cancellation,
                    )
                case let .mcp(name):
                    // An MCP tool runs exactly as this session runs its own
                    // tools: through the gate and the approval card, with the
                    // `reason` the schema added taken off first.
                    guard let offered = offeredMCPTools.first(where: { $0.name == name }) else {
                        throw ToolDeniedError(message: "\(name) is no longer offered in this session.")
                    }
                    let inner = offered.execute
                    return try await self.run(
                        .mcp(name),
                        toolCallID: context.toolCallID,
                        arguments: ToolReason.removing(from: toolArguments),
                        cancellation: cancellation,
                    ) { args in
                        try await inner(context.toolCallID, args, cancellation, nil)
                    }
                }
            }
            let outcome = try await SubAgent.run(
                task: task,
                paths: paths,
                skill: brief,
                tools: tools,
                maxSteps: steps,
                host: subAgent,
                cancellation: cancellation,
            )
            // A name the skill asked for and the helper may not hold is said
            // here too, so the model can tell the user instead of quietly
            // running a skill with a tool missing from it.
            guard let refusal else { return text(outcome.text) }
            return text("note, not from the helper: \(refusal)\n\n" + outcome.text)

        case .memoryList, .memorySave, .memoryDelete:
            guard let memory else { throw ToolDeniedError(message: "Memory storage is unavailable.") }
            do {
                if name == .memoryList, arguments.argBool("all_projects") == true {
                    guard arguments.argNonEmptyString("project") == nil else {
                        throw ToolArgumentError("Name one project with project, or every project with all_projects, not both.")
                    }
                    let snapshot = try memory.read()
                    return try await json(MemoryTools.listEveryProject(snapshot, projects: memoryProjects(snapshot)))
                }
                let tools = try await memoryTools(memory, naming: arguments.argNonEmptyString("project"))
                switch name {
                case .memoryList: return try json(tools.view())
                case .memorySave: return try json(tools.save(arguments))
                default: return try json(tools.delete(arguments))
                }
            } catch MemoryStoreError.changed {
                throw ToolDeniedError(message: "Memory changed. Read apelin_memory_list again and respect the user's latest corrections or deletions; do not blindly retry.")
            } catch MemoryStoreError.invalidContent {
                throw ToolArgumentError("Memory needs a nonempty, single-line title and nonempty body, without NUL bytes.")
            } catch MemoryStoreError.full {
                throw ToolArgumentError("Memory is full (\(MemoryStore.maximumRecords) records or \(MemoryStore.maximumContentBytes) content bytes). Consolidate outdated records before adding more.")
            }

        case .skillRead:
            guard let skills else { throw ToolDeniedError(message: "Skills are unavailable.") }
            return try text(SkillReader(userDirectory: skills).read(arguments))

        case .skillList:
            return try json(skillTools().list())

        case .skillSave, .skillRemove:
            // The skill the card named, checked again as kwwk reads it.
            guard let change = facts.skillChange else {
                throw ToolDeniedError(message: "the skill to change could not be identified")
            }
            let tools = try skillTools()
            return name == .skillSave ? try json(tools.save(change)) : try json(tools.remove(change))

        // The proposal the card showed, committed to the ledger and saved
        // switched off — the same text, so what the user read is what lands.
        // FORK-PERSONALISATION: IDE C7b — đề nghị kỹ năng có duyệt (owner, 2026-12-15)
        case .skillPropose:
            guard let proposal = facts.skillProposal else {
                throw ToolDeniedError(message: "the skill to propose could not be identified")
            }
            return try json(skillProposalTool().save(proposal))

        case .notificationSend:
            // No host request: the `notice` event is relayed with the rest,
            // and the host posts it by its own rules (AgentNoticeTrack).
            guard let record else { throw ToolDeniedError(message: "Notifications are unavailable.") }
            let notice = try notices.take(arguments, now: Date())
            try await record(.notice(title: notice.title, body: notice.body))
            return text(notices.sentMessage)

        case .planUpdate:
            // No host request either: the plan is the session's own record.
            // It is written here, the `plan` event goes to the log with the
            // rest, and a broken rule comes back to the model as the tool's
            // error, saying what to write instead. No steps at all is the one
            // way the model forgets the plan — what the user's Clear does.
            guard let plan else { throw ToolDeniedError(message: "This session has no plan.") }
            // Two forms, never both in one call: `changes` moves the steps
            // that moved since the last write — how the bar follows the work —
            // and `steps` writes the whole plan, which is how one is first
            // written and how it is rewritten for other work. Neither, or an
            // empty list, is the model forgetting the plan, which is what the
            // user's Clear does.
            let changes = try PlanArguments.changes(in: arguments) ?? []
            let steps = try PlanArguments.steps(in: arguments)
            guard changes.isEmpty || steps.isEmpty else {
                throw ToolArgumentError("Send either steps (the whole plan) or changes (the steps that moved), not both.")
            }
            if !changes.isEmpty {
                do {
                    return text(PlanArguments.answer(try await plan.change(changes), changed: true))
                } catch let violation as AgentPlanViolation {
                    throw ToolDeniedError(message: violation.message)
                }
            }
            if steps.isEmpty {
                let had = await plan.clear()
                return text(had
                    ? "Plan cleared: this conversation is on no plan now. Write a new one with plan_update when the next work begins."
                    : "There was no plan to clear.")
            }
            do {
                return text(PlanArguments.answer(try await plan.update(steps)))
            } catch let violation as AgentPlanViolation {
                throw ToolDeniedError(message: violation.message)
            }

        // FORK-PERSONALISATION: công cụ todo_update, danh sách việc còn lại (owner, 2026-12-10)
        case .todoUpdate:
            // No host request either: the to-do list is the session's own
            // record, the `todo` event goes to the log with the rest, and a
            // broken rule comes back to the model as the tool's error, saying
            // what to write instead. No items at all is the one way the model
            // forgets the list.
            guard let todos else { throw ToolDeniedError(message: "This session has no to-do list.") }
            let items = try TodoArguments.items(in: arguments)
            if items.isEmpty {
                let had = await todos.clear()
                return text(had
                    ? "To-do list cleared: this conversation keeps no list for later now. Write a new one with todo_update when the next work begins."
                    : "There was no to-do list to clear.")
            }
            let hadList = await todos.current() != nil
            do {
                let list = TodoArguments.replacesWholeList(in: arguments)
                    ? try await todos.replace(items)
                    : try await todos.merge(items)
                return text(TodoArguments.answer(list, changed: hadList))
            } catch let violation as AgentTodoViolation {
                throw ToolDeniedError(message: violation.message)
            }

        case .webFetch:
            // No host request either: the worker fetches the page itself,
            // as mobile, and answers its text.
            let webFetch = webFetch
            return try await text(Self.untilCancelled(cancellation) { try await webFetch.fetch(arguments) }.answer)

        case .httpRequest:
            let httpRequest = httpRequest
            return try await text(Self.untilCancelled(cancellation) { try await httpRequest.request(arguments) }.answer)

        case .webSearch:
            let webSearch = webSearch
            return try await text(Self.untilCancelled(cancellation) { try await webSearch.search(arguments) })

        case .runJavaScript:
            let javaScript = javaScript
            return try await text(Self.untilCancelled(cancellation) { try await javaScript.run(arguments) })

        case .generateImage:
            // The key and the endpoint come from the session, never from the
            // arguments the model wrote or the approval card the user saw.
            let imageGeneration = imageGeneration
            let result = try await Self.untilCancelled(cancellation) { try await imageGeneration.generate(arguments) }
            var content: [ToolResultBlock] = [.text(TextContent(text: result.summary))]
            for image in result.images {
                content.append(.image(ImageContent(data: image.data.base64EncodedString(), mimeType: image.mimeType)))
                if let revised = image.revisedPrompt, !revised.isEmpty {
                    content.append(.text(TextContent(text: "Revised prompt: \(revised)")))
                }
            }
            return AgentToolResult(content: content)

        case .fileWrite:
            return try await text(checked(files.writeFile(arguments), arguments, context))

        case .fileEdit:
            return try await text(checked(files.patchFile(arguments), arguments, context))

        case .fileCreate:
            return try await text(checked(files.createFile(arguments), arguments, context))

        case .fileRead:
            // An image comes back as a picture, as a screenshot does.
            let reader = readFiles(arguments)
            if let image = try reader.readImage(arguments) {
                return AgentToolResult(content: [
                    .text(TextContent(text: image.summary)),
                    .image(ImageContent(data: image.data.base64EncodedString(), mimeType: image.mimeType)),
                ])
            }
            return try text(reader.readFile(arguments))

        case .fileList: return try text(readFiles(arguments).list(arguments))

        case .fileGrep: return try text(readFiles(arguments).grep(arguments))

        case .fileFind: return try text(readFiles(arguments).find(arguments))

        case .fileShow: return try files.show(arguments)

        case .fileRevert: return try text(files.revertFile(arguments))

        case .fileBackups: return try text(files.listBackups(arguments))

        // FORK-PERSONALISATION: IDE C3c — trích dẫn chỉ-đọc, có dấu nội dung (owner, 2026-12-14)
        // A reading of the session's own project: it opens nothing for
        // writing, and a hit is a candidate for what a change touches.
        case .codeCitations:
            let citations = CodeCitationTools(root: root)
            switch arguments.argString("action") {
            case "check": return try json(citations.check(arguments))
            case "outline": return try json(citations.outline(arguments))
            case "definition": return try json(citations.definition(arguments))
            default: return try json(citations.resolve(arguments))
            }

        // FORK-PERSONALISATION: IDE C6a — so viec gui sang may khac (owner, 2026-12-16)
        case .remoteJobs:
            let store = RemoteJobTool.store
            let action = arguments.argString("action") ?? ""
            switch action {
            case "record":
                guard
                    let id = arguments.argString("id"),
                    let touched = arguments.argString("project"),
                    let revision = arguments.argString("revision"),
                    let digest = arguments.argString("inputDigest"),
                    let phase = RemoteJobTool.phase(arguments.argString("phase"))
                else {
                    throw ToolArgumentError(
                        "recording a remote job needs id, project, revision, inputDigest and a phase of sent, running, finished or unknown.",
                    )
                }
                let entry = RemoteJobEntry(
                    id: id,
                    project: touched,
                    revision: revision,
                    inputDigest: digest,
                    phase: phase,
                    exitCode: arguments.argInt("exitCode"),
                    logPath: arguments.argString("logPath"),
                    artifactDigest: arguments.argString("artifactDigest"),
                )
                let kept = try store.upsert(entry)
                return try json(RemoteJobReport(
                    action: action,
                    entries: kept.entries,
                    decision: nil,
                    reason: nil,
                    note: kept.unreadable > 0 ? "\(kept.unreadable) record(s) could not be read" : nil,
                ))
            case "decide":
                guard let id = arguments.argString("id") else {
                    throw ToolArgumentError("deciding about a remote job needs its id.")
                }
                let kept = try store.read()
                guard let entry = kept.entries.first(where: { $0.id == id }) else {
                    throw ToolArgumentError("no remote job with id \(id) is kept here.")
                }
                let decided = RemoteJobTool.decide(entry, readOnly: arguments.argBool("readOnly") ?? false)
                return try json(RemoteJobReport(
                    action: action,
                    entries: [entry],
                    decision: decided.word,
                    reason: decided.reason,
                    note: nil,
                ))
            case "list":
                let kept = try store.read()
                let limit = min(200, max(1, arguments.argInt("limit") ?? 20))
                return try json(RemoteJobReport(
                    action: action,
                    entries: Array(kept.entries.prefix(limit)),
                    decision: nil,
                    reason: nil,
                    note: kept.unreadable > 0 ? "\(kept.unreadable) record(s) could not be read" : nil,
                ))
            default:
                throw ToolArgumentError("action must be record, decide or list.")
            }

        // FORK-PERSONALISATION: IDE C6 — doc lai so viec nen (owner, 2026-12-16)
        case .jobsList:
            let limit = min(200, max(1, arguments.argInt("limit") ?? 20))
            let listed = await background.listRecords(limit: limit)
            return try json(BackgroundJobRecordList(records: listed))

        // FORK-PERSONALISATION: IDE C5 — mot viec hai nguoi lam (owner, 2026-12-16)
        // The agent writes, the project's own distribution check reviews, and
        // the user decides; the record keeps which actor filled which role.
        case .jobRun:
            var writer = arguments.argString("writer") ?? ""
            var writerNote: String?
            if writer.isEmpty {
                // No writer named: the evidence decides, from the health the app
                // wrote out. Nothing is probed here, and an empty snapshot picks
                // nobody rather than inventing a model.
                switch ModelChoice.choose(ModelHealthSnapshot.candidates()) {
                case let .chosen(name, reason):
                    writer = name
                    writerNote = "the writer was chosen from model health: "
                        + ModelHealthSnapshot.word(reason)
                case let .notChosen(refusal, reason):
                    writerNote = "no model was chosen — "
                        + ModelHealthSnapshot.word(refusal) + "; " + ModelHealthSnapshot.word(reason)
                }
            }
            let jobID = String(UUID().uuidString.prefix(8))
            let budget = WorkBudget(
                callLimit: max(0, arguments.argInt("callLimit") ?? 4),
                retryLimit: max(0, arguments.argInt("retryLimit") ?? 2),
                secondLimit: max(1, arguments.argInt("secondLimit") ?? 600),
            )
            // A run id the caller names is read from GitHub and checked
            // against the commit before it counts for anything: the answer
            // decides, not the string the model wrote.
            var evidence = ChangeEvidence(
                commit: arguments.argString("commit"),
                ciRun: arguments.argString("ciRun"),
                version: arguments.argString("version"),
            )
            var ciFailure: String?
            if let repository = arguments.argString("repository") {
                let named = arguments.argString("ciRunID") ?? evidence.ciRun ?? ""
                do {
                    let run = try await CiRunReader().run(repository: repository, runID: named)
                    switch CiRunLedger.decideRun(run, commit: evidence.commit ?? run.headSHA) {
                    case .runVerified:
                        evidence.commit = run.headSHA
                        evidence.ciRun = run.runID
                    case let .anotherCommit(why), let .stillRunning(why),
                         let .endedWithoutSuccess(why), let .artifactRejected(why):
                        ciFailure = why
                    case .readyToVerify:
                        evidence.ciRun = run.runID
                    }
                } catch let failure as CiRunReadFailure {
                    switch failure {
                    case let .badRepository(repository):
                        ciFailure = "the repository is not named owner/name: \(repository)"
                    case let .notRead(why), let .noSuchRun(why):
                        ciFailure = why
                    }
                } catch {
                    ciFailure = "the run could not be read"
                }
            }

            var check: JobRoleOutcome
            do {
                let checked = try await backend.checkDistribution(
                    DistributionCheckRequest(project: project, bootstrap: nil),
                )
                if checked.ready {
                    check = .passed
                } else {
                    let issues = checked.issues.map { issue -> String in
                        let place = [issue.file, issue.line.map(String.init)]
                            .compactMap { $0 }
                            .joined(separator: ":")
                        return place.isEmpty ? issue.message : "\(place) \(issue.message)"
                    }
                    check = .failed(issues.isEmpty ? "the project check found problems" : issues.joined(separator: "; "))
                }
            } catch {
                check = .failed("the project check could not run: \(error.localizedDescription)")
            }
            if let ciFailure {
                check = .failed("the CI run was read and does not prove this change: \(ciFailure)")
            }
            let changedFiles = arguments.argStrings("files") ?? []
            // The team follows the task: one place and one file keep the pair;
            // anything wider calls for an objection before the check. A plan
            // that asked for one and got none is not done (IDE C5f).
            let plan = JobRouter.plan(
                areas: arguments.argStrings("areas") ?? [],
                files: changedFiles.count,
            )
            var planNote = "plan: " + plan.order.map(\.rawValue).joined(separator: " then ")
            if plan.requiresChallenge, arguments.argBool("challenged") != true {
                planNote += " — the challenge did not run"
                check = .failed("the plan called for a challenge and none was reported")
            }
            // The check the writer did not choose: the one the project declares
            // for itself. What it reports outside the changed files is what the
            // change broke, and a job whose check cannot run is not called done
            // (IDE C4i). A project that declares none runs none.
            var checkNote: String?
            let description = URL(fileURLWithPath: root.path)
                .appendingPathComponent("apelin-project.json")
            if let declaration = ProjectCheckScript.Declaration.read(
                fromProjectDescription: (try? Data(contentsOf: description)) ?? Data(),
            ) {
                do {
                    let answer = try await backend.runCode(RunCodeRequest(
                        context: context,
                        invocation: .argv(declaration.argv),
                        workingDirectory: "",
                        timeoutSeconds: 300,
                        asRoot: false,
                    ))
                    // A check that ended badly, or whose output cannot be read,
                    // answers nothing: the job is not done on that account.
                    if let verdict = ScopeCheck.verdict(
                        checkOutput: answer.stdout,
                        exitCode: answer.exitCode,
                        changed: changedFiles,
                    ) {
                        if verdict.brokenOutside.isEmpty {
                            checkNote = "the project's own check found nothing outside the change"
                        } else {
                            checkNote = "broken outside the change: "
                                + verdict.brokenOutside.joined(separator: ", ")
                            check = .failed("the change broke files it was not given: "
                                + verdict.brokenOutside.joined(separator: ", "))
                        }
                    } else {
                        checkNote = "the project's own check gave no readable answer"
                        check = .failed("the project's own check gave no readable answer")
                    }
                } catch {
                    checkNote = "the project's own check could not run: \(error.localizedDescription)"
                    check = .failed("the project's own check could not run")
                }
            }
            let result = ExpertJobRun.run(
                ExpertJobRun.Request(
                    jobID: jobID,
                    plan: JobRoster.plan(jobID: jobID, writer: writer, budget: budget),
                    roster: JobRoster.roster(writer: writer),
                    budget: budget,
                    files: changedFiles,
                    checksPassed: arguments.argBool("checksPassed") ?? true,
                    evidence: evidence,
                ),
            ) { role in
                role == JobRoster.checkCode ? check : .passed
            }
            var kept = false
            if let record = result.record {
                kept = await background.saveRecord(record)
            }
            var report = JobRunReport(jobID: jobID, result: result, keptRecord: kept)
            report.note = [writerNote, planNote, checkNote].compactMap { $0 }.joined(separator: "; ")
            return try json(report)

        case .projectCheckDistribution:
            let bootstrap = try Self.bootstrap(arguments)
            return try await json(backend.checkDistribution(DistributionCheckRequest(
                project: project,
                bootstrap: bootstrap,
            )))

        case .templateList:
            return try await json(backend.projectTemplates())

        case .projectList:
            return try await json(backend.projects())

        case .projectRename:
            // The project the facts resolved, and for another one the
            // rename its card named.
            guard let target = facts.renamedProject else {
                throw ToolDeniedError(message: "the project to rename could not be identified")
            }
            let automatic = arguments.argBool("automatic") ?? false
            var renamed = try await backend.renameProject(ProjectRenameToolRequest(
                context: context,
                projectID: target.id,
                folder: target.name.rawValue,
                displayName: arguments.requireString("display_name").trimmingCharacters(in: .whitespaces),
                automatic: automatic,
            ))
            // A new project named for its goal: the moment to settle the
            // identifiers Apelin made up for it.
            if automatic, target.id == project.id {
                renamed.identifierHint = PlaceholderIdentifiers.renameHint(in: root)
            }
            return json(renamed)

        case .projectDelete:
            // The project the card named.
            guard let deletion = facts.projectDeletion else {
                throw ToolDeniedError(message: "the project to delete could not be identified")
            }
            return try await json(backend.deleteProject(ProjectDeleteToolRequest(
                context: context,
                projectID: deletion.projectID,
                folder: deletion.folder,
            )))

        case .projectCreate:
            return try await json(backend.createProject(ProjectCreateToolRequest(
                context: context,
                templateID: arguments.requireString("template"),
                name: arguments.requireString("name"),
                values: Self.templateValues(arguments),
            )))

        case .sdkAnalyzeFramework, .sdkReadHeader:
            let sdk = try await backend.registeredSDK(RegisteredSDKRequest(
                sdkID: arguments.argString("sdk_id"),
                project: project,
            ))
            let tools = try FrameworkTools(sdk: ScopedRoot(URL(fileURLWithPath: sdk.rootPath, isDirectory: true)))
            let output = name == .sdkAnalyzeFramework ? try tools.analyze(arguments) : try tools.header(arguments)
            return text("SDK \(sdk.sdkID) (\(sdk.platform) \(sdk.version))\n\(output)")

        case .shellRun:
            guard let invocation = facts.command else {
                throw ToolArgumentError("shell_run needs argv, command or script")
            }
            let timeout = min(1800, max(1, arguments.argInt("timeout_seconds") ?? 120))
            // FORK-PERSONALISATION: việc nền cho lệnh dài (owner, 2026-12-10)
            if arguments.argBool("background") == true {
                return await startBackground(
                    name,
                    invocation: invocation,
                    facts: facts,
                    context: context,
                    timeoutSeconds: timeout,
                )
            }
            return try await json(backend.runCode(RunCodeRequest(
                context: context,
                invocation: invocation,
                workingDirectory: facts.workingDirectory,
                timeoutSeconds: timeout,
                asRoot: facts.runsAsRoot,
            )))

        case .codeRun:
            guard let invocation = facts.command else {
                throw ToolArgumentError("code_run needs source to run")
            }
            let range = RunCodeSpec.timeoutRange
            let timeout = min(range.upperBound, max(range.lowerBound, arguments.argInt("timeout_seconds") ?? 120))
            // FORK-PERSONALISATION: việc nền cho lệnh dài (owner, 2026-12-10)
            if arguments.argBool("background") == true {
                return await startBackground(
                    name,
                    invocation: invocation,
                    facts: facts,
                    context: context,
                    timeoutSeconds: timeout,
                )
            }
            return try await json(backend.runCode(RunCodeRequest(
                context: context,
                invocation: invocation,
                workingDirectory: facts.workingDirectory,
                timeoutSeconds: timeout,
                asRoot: facts.runsAsRoot,
            )))

        // FORK-PERSONALISATION: việc nền cho lệnh dài (owner, 2026-12-10)
        case .backgroundResult:
            return try await backgroundResult(arguments: arguments, cancellation: cancellation)

        case .projectBuild:
            // A workspace has no build description: its build runs its own
            // script, which the host matches to the approval it spends.
            let digest: String
            if facts.externalBuild != nil {
                digest = ""
            } else if let state = facts.description {
                digest = state.digest
            } else {
                throw ToolDeniedError(message: "the build description could not be checked")
            }
            let configuration = BuildConfiguration(rawValue: arguments.argString("configuration") ?? "debug") ?? .debug
            var built = try await backend.build(BuildRequest(
                context: context,
                configuration: configuration,
                buildDescriptionDigest: digest,
                bootstrap: Self.bootstrap(arguments),
            ))
            if built.succeeded, configuration == .debug, facts.externalBuild == nil {
                built.identifierHint = await firstInstallIdentifierHint()
            }
            return json(built)

        case .packageInstall:
            guard let state = facts.description else {
                throw ToolDeniedError(message: "the packaging description could not be checked")
            }
            var installed = try await backend.install(InstallRequest(
                context: context,
                artifactID: arguments.requireString("artifact_id"),
                artifactDigest: arguments.requireString("artifact_digest"),
                packagingDescriptionDigest: state.digest,
            ))
            if installed.succeeded {
                installed.relaunchHint = AppRelaunch.hint(in: root)
            }
            return json(installed)

        case .packageRemove:
            // The installation the card named, by its id or found for the package.
            guard let installationID = facts.installationID else {
                throw ToolDeniedError(message: "the package to remove could not be identified")
            }
            do {
                return try await json(backend.removePackage(RemovePackageRequest(
                    context: context,
                    installationID: installationID,
                )))
            } catch let refusal as ApelinError where [.badRequest, .notFound, .conflict].contains(refusal.code) {
                let instead = await removableInstead()
                throw ToolDeniedError(message: refusal.message + instead)
            }

        case .packagePublish:
            // The repository and packages the card named.
            guard let publication = facts.packagePublish else {
                throw ToolDeniedError(message: "the packages to publish could not be read")
            }
            return try await json(backend.publishPackages(PackagePublishToolRequest(context: context, publication: publication)))

        case .packageList:
            var projectID: String?
            if let reference = arguments.argNonEmptyString("project") {
                projectID = try await backend.resolveProject(reference).id
            }
            return try await json(backend.installations(InstallationListToolRequest(
                packageID: arguments.argNonEmptyString("package_id"),
                projectID: projectID,
            )))

        case .deviceRespring:
            return try await json(backend.respring(RespringRequest(context: context)))

        case .packageConfirmLoaded:
            return try await json(backend.confirmLoaded(ConfirmLoadedRequest(
                context: context,
                buildID: arguments.requireString("build_id"),
                target: arguments.requireString("target"),
                respring: arguments.argBool("respring") ?? false,
            )))

        case .logRead:
            return try await json(backend.readLogs(ReadLogsRequest(
                context: context,
                process: arguments.argString("process"),
                subsystem: arguments.argString("subsystem"),
                listenSeconds: min(
                    ReadLogsRequest.maximumListenSeconds,
                    max(1, arguments.argInt("listen_seconds") ?? ReadLogsRequest.maximumListenSeconds),
                ),
                limit: min(1000, max(1, arguments.argInt("limit") ?? 200)),
            )))

        case .crashList:
            return try await json(backend.listCrashes(ListCrashesRequest(
                context: context,
                process: arguments.argString("process"),
                limit: min(200, max(1, arguments.argInt("limit") ?? 20)),
            )))

        case .crashRead:
            return try await json(backend.readCrash(ReadCrashRequest(
                context: context,
                reportID: arguments.requireString("report_id"),
                maxBytes: 256 * 1024,
            )))

        case .crashSymbolicate:
            return try await json(backend.symbolicateCrash(SymbolicateCrashRequest(
                context: context,
                reportID: arguments.requireString("report_id"),
                buildID: arguments.argString("build_id"),
            )))

        case .screenCapture:
            var response = try await backend.captureScreen(CaptureScreenRequest(
                context: context,
                targetID: arguments.argString("target_id"),
            ))
            let captured = response.imageData
            response.imageData = nil
            var picture = captured
            // A capture of a whole screen is often several megabytes, over
            // what a provider takes. It used to be dropped, which left the
            // model blind to the screen it had been asked to look at, with
            // nothing saying why: over the limit the bytes are scaled and
            // encoded again to fit (FileImage), and the reply says what was
            // shown. Under it, the bytes go as the host sent them.
            if let captured, captured.count > Self.maxImageBytes {
                if let shown = try? FileImage.read(
                    captured,
                    frame: nil,
                    name: "the screenshot",
                    sideLimit: FileImage.maxPixelSize,
                    bytesLimit: Self.maxImageBytes,
                ) {
                    picture = shown.data
                    response.mimeType = shown.mimeType
                    response.note = "the capture is \(captured.count) bytes, over the \(Self.maxImageBytes) bytes a provider takes; the picture with this reply is scaled down, at most \(FileImage.maxPixelSize) px on a side, and encoded again as \(shown.mimeType)"
                } else {
                    picture = nil
                    response.note = "the capture is \(captured.count) bytes, over the \(Self.maxImageBytes) bytes a provider takes, and no smaller picture of it could be sent"
                }
            }
            var result = json(response)
            if let picture {
                result.content.append(.image(ImageContent(
                    data: picture.base64EncodedString(),
                    mimeType: response.mimeType,
                )))
            }
            return result

        case .screenReadTree:
            // The narrowing travels with the request into the worker, which
            // applies it to the tree the device has already sent: no second
            // read, no second consent (UITreeFilter).
            let filter = Self.treeFilter(arguments)
            return try await json(backend.readUITree(ReadUITreeRequest(
                context: context,
                targetID: arguments.argString("target_id"),
                maxDepth: min(40, max(1, arguments.argInt("max_depth") ?? 12)),
                match: filter.match,
                clickableOnly: filter.clickableOnly,
                maxElements: filter.limit,
            )))

        case .screenInteract:
            return try await json(backend.uiAction(UIActionRequest(
                context: context,
                targetID: arguments.argString("target_id"),
                action: Self.uiAction(arguments),
            )))

        // One call, one thing: a page shaped for a conversation, or one
        // action on the screen, so each call is one look at the screen and
        // one thing to check afterwards.
        case .browser:
            return try await runBrowser(BrowserTool.invocation(from: arguments), context: context)

        // FORK-PERSONALISATION: công cụ điều khiển trang web trong chat (owner, 10/12/2026)
        // No host request: the page is the app's own, and the two trade one
        // file pair on disk. The worker writes the request atomically, waits
        // for the app's answer under this call's timeout, and answers the
        // model what the app said.
        case .page:
            let invocation = try Self.pageInvocation(arguments)
            let request = WebPageTool.Request(
                id: UUID().uuidString,
                session: sessionID,
                // A conversation's chat is its session; the worker knows no
                // other id. The app matches the call on this.
                chat: sessionID,
                invocation: invocation,
            )
            let mailbox = webPanel
            let response = try await Self.untilCancelled(cancellation) {
                try await mailbox.send(request, timeoutMilliseconds: invocation.timeoutMilliseconds)
            }
            return try text(WebPageTool.report(response))

        case .gitStatus:
            return try await json(backend.gitStatus(GitStatusToolRequest(context: context)))

        case .gitDiff:
            return try await json(backend.gitDiff(GitDiffToolRequest(
                context: context,
                path: arguments.argNonEmptyString("path"),
                staged: arguments.argBool("staged") ?? false,
            )))

        case .gitStage, .gitUnstage:
            guard let paths = arguments.argStrings("paths"), !paths.isEmpty else {
                throw ToolArgumentError("paths must be a non-empty list of project-relative paths")
            }
            let request = GitPathsToolRequest(context: context, paths: paths)
            return try await json(name == .gitStage ? backend.gitStage(request) : backend.gitUnstage(request))

        case .gitCommit:
            let message = try arguments.requireString("message")
            guard !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ToolArgumentError("the commit message is empty")
            }
            return try await json(backend.gitCommit(GitCommitToolRequest(
                context: context,
                message: message,
                all: arguments.argBool("all") ?? false,
            )))

        case .gitInit:
            return try await json(backend.gitInit(GitInitToolRequest(context: context)))

        case .gitFetch, .gitPull:
            // No remote named is the host's default, `origin`.
            let request = GitRemoteToolRequest(context: context, remote: arguments.argNonEmptyString("remote"))
            return try await json(name == .gitFetch ? backend.gitFetch(request) : backend.gitPull(request))

        case .gitPush:
            return try await json(backend.gitPush(GitRemoteToolRequest(
                context: context,
                remote: arguments.argNonEmptyString("remote"),
                branch: facts.push?.branch,
                url: facts.push?.url,
            )))

        case .gitClone:
            return try await json(backend.gitClone(GitCloneToolRequest(
                context: context,
                url: arguments.requireString("url"),
                branch: arguments.argNonEmptyString("branch"),
            )))

        case .gitReadSettings:
            return try await json(backend.gitSettings(context: context))

        case .gitSetAuthor:
            return try await json(backend.gitSetAuthor(GitAuthorToolRequest(
                context: context,
                name: arguments.argString("name"),
                email: arguments.argString("email"),
            )))

        case .gitSaveCredential:
            return try await json(backend.gitSaveCredential(GitCredentialToolRequest(
                context: context,
                host: arguments.requireString("host"),
                username: arguments.requireString("username"),
                token: arguments.requireString("token"),
            )))

        case .gitRemoveCredential:
            return try await json(backend.gitRemoveCredential(GitCredentialRemoveToolRequest(
                context: context,
                host: arguments.requireString("host"),
            )))

        case .gitCreateRepository:
            // The repository the card named.
            guard let repository = facts.repositoryCreate else {
                throw ToolDeniedError(message: "the repository to create could not be read")
            }
            return try await json(backend.createRepository(RepositoryCreateToolRequest(
                context: context,
                owner: repository.owner,
                name: repository.name,
                visibility: repository.visibility,
                description: repository.description,
            )))

        case .gitCreateIssue:
            // The repository and the issue the card named.
            guard let issue = facts.issueCreate else {
                throw ToolDeniedError(message: "the issue to open could not be read")
            }
            return try await json(backend.createIssue(IssueCreateToolRequest(
                context: context,
                repository: issue.repository,
                title: issue.title,
                body: issue.body,
            )))

        case .conversationCreate:
            let prompt = try arguments.requireString("prompt")
            guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ToolArgumentError("the prompt is empty: say what the other conversation should do and deliver")
            }
            return try await json(backend.conversationCreate(ConversationCreateToolRequest(
                context: context,
                prompt: prompt,
                title: arguments.argNonEmptyString("title"),
                target: facts.targetProject,
            )))

        case .conversationSend:
            let target = try Self.conversation(arguments)
            guard target != sessionID else {
                throw ToolArgumentError("session_id is this conversation; send to another one")
            }
            let text = try arguments.requireString("text")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ToolArgumentError("the message is empty")
            }
            return try await json(backend.conversationSend(ConversationSendToolRequest(
                context: context,
                sessionID: target,
                text: text,
                target: facts.targetProject,
            )))

        case .conversationList:
            return try await json(backend.conversationList(ConversationListToolRequest(
                context: context,
                target: facts.targetProject,
            )))

        case .conversationRead:
            let request = try ConversationReadToolRequest(
                context: context,
                sessionID: Self.conversation(arguments),
                afterSeq: arguments.argInt("after_seq").map { UInt64(max(0, $0)) },
                waitSeconds: Self.conversationWait(arguments),
                target: facts.targetProject,
            )
            let backend = backend
            return try await json(Self.untilCancelled(cancellation) { try await backend.conversationRead(request) })

        case .conversationStop:
            return try await json(backend.conversationStop(ConversationStopToolRequest(
                context: context,
                sessionID: Self.conversation(arguments),
                close: arguments.argBool("close") ?? false,
            )))

        case .toolchainList:
            return try await json(backend.toolchains(context: context))

        case .sdkList:
            return try await json(backend.sdks(context: context))

        case .toolchainSetup:
            // The release the card named, by product ID.
            guard let setup = facts.toolchainSetup else {
                throw ToolDeniedError(message: "the toolchain to set up could not be identified")
            }
            return try await json(backend.toolchainSetup(ToolchainSetupToolRequest(
                context: context,
                productID: setup.productID,
                components: setup.components,
            )))

        case .sdkImport:
            guard let sdkImport = facts.sdkImport else {
                throw ToolDeniedError(message: "the SDK to import could not be identified")
            }
            return try await json(backend.sdkImport(SDKImportToolRequest(
                context: context,
                url: sdkImport.url,
                branch: sdkImport.branch,
            )))

        case .toolchainSelfTest:
            return try await json(backend.toolchainSelfTest(ToolchainSelfTestToolRequest(
                context: context,
                toolchainID: arguments.requireString("toolchain_id"),
            )))

        case .projectSetEnvironment:
            return try await json(setEnvironment(arguments, context: context))

        case .feedbackSend:
            // The issue the card named.
            guard let feedback = facts.feedback else {
                throw ToolDeniedError(message: "the feedback to send could not be read")
            }
            return try await json(backend.sendFeedback(FeedbackToolRequest(
                context: context,
                title: feedback.title,
                body: feedback.body,
            )))

        case .feedbackRead:
            return try await json(backend.readFeedback(FeedbackReadToolRequest(
                context: context,
                number: FeedbackEdit.number(arguments),
            )))

        case .feedbackEdit:
            // The edit the card named, against the text read before asking.
            guard let edit = facts.feedbackEdit else {
                throw ToolDeniedError(message: "the edit to make could not be read")
            }
            return try await json(backend.editFeedback(FeedbackEditToolRequest(
                context: context,
                number: edit.number,
                title: edit.title,
                body: edit.body,
                expectedTitle: edit.currentTitle,
                expectedBody: edit.currentBody,
            )))
        }
    }

    /// Switches the project's toolchain and/or SDK: checked by the host as
    /// a project bound to them would be, refused on any `environment.*`
    /// error with its reason, then written into apelin-project.json through
    /// the file tools' writer with the registry's digests.
    private func setEnvironment(
        _ arguments: JSONValue,
        context: HostCallContext,
    ) async throws -> ProjectEnvironmentSetToolResponse {
        let toolchainID = arguments.argNonEmptyString("toolchain_id")
        let sdkID = arguments.argNonEmptyString("sdk_id")
        guard toolchainID != nil || sdkID != nil else {
            throw ToolArgumentError("name toolchain_id, sdk_id or both")
        }
        guard ProjectBuildSystem.read(in: root) != .external else {
            throw ToolDeniedError(message: "this workspace builds with its own tools through shell_run; it binds no Apelin toolchain or SDK")
        }
        let checked = try await backend.checkEnvironment(EnvironmentCheckToolRequest(
            context: context,
            toolchainID: toolchainID,
            sdkID: sdkID,
        ))
        let errors = checked.diagnostics.filter { $0.severity == "error" }
        guard errors.isEmpty else {
            throw ToolDeniedError(message: "refused: " + errors.map(\.message).joined(separator: "; "))
        }
        let target = try root.resolveForWrite(ProjectEnvironmentEdit.fileName)
        guard target.exists else { throw PathPolicyError.notFound(ProjectEnvironmentEdit.fileName) }
        let original = try Data(contentsOf: URL(fileURLWithPath: target.finalPath))
        let edit = try ProjectEnvironmentEdit.rebind(original, toolchain: checked.toolchain, sdk: checked.sdk)
        if edit.data != original {
            // FORK-PERSONALISATION: publish over the file that was read
            // (Datkep92, 2026-12-13).
            try target.commit(edit.data, replacing: original)
        }
        return ProjectEnvironmentSetToolResponse(
            toolchain: checked.toolchain,
            sdk: checked.sdk,
            changed: edit.changed,
            warnings: checked.diagnostics.filter { $0.severity == "warning" }.map(\.message),
        )
    }

    // FORK-PERSONALISATION: việc nền cho lệnh dài (owner, 2026-12-10)
    /// Hands a `shell_run` or `code_run` call to the background and answers at
    /// once with its job id, so the turn goes on without waiting for it.
    private func startBackground(
        _ name: AgentToolName,
        invocation: RunCodeInvocation,
        facts: InvocationFacts,
        context: HostCallContext,
        timeoutSeconds: Int,
    ) async -> AgentToolResult {
        let backend = backend
        let workingDirectory = facts.workingDirectory
        let asRoot = facts.runsAsRoot
        let label = Self.backgroundLabel(invocation)
        do {
            let job = try await background.start(tool: name, label: label, run: {
                try await backend.runCode(RunCodeRequest(
                    context: context,
                    invocation: invocation,
                    workingDirectory: workingDirectory,
                    timeoutSeconds: timeoutSeconds,
                    asRoot: asRoot,
                ))
            })
            return text(
                "Started \(job.id) in the background: \(label). It runs as mobile in the project and this turn goes on without it."
                    + " Read its answer with apelin_background_result (job_id \"\(job.id)\"), waiting with wait_seconds if you want to;"
                    + " apelin_background_result with no job_id lists the jobs this conversation started."
                    + " At most \(BackgroundJobs.maximumRunning) run at once.",
            )
        } catch let tooMany as BackgroundJobs.TooManyRunning {
            return text(
                "refused: \(tooMany.limit) background jobs are already running in this conversation."
                    + " Read one with apelin_background_result (job_id, wait_seconds) to let it finish, then start this again.",
            )
        } catch {
            return text("the background job could not start: \(error.localizedDescription)")
        }
    }

    /// A short name for a background job, from what it runs: the executable
    /// or the interpreter named.
    static func backgroundLabel(_ invocation: RunCodeInvocation) -> String {
        switch invocation {
        case let .argv(argv): argv.first ?? "a command"
        case let .shell(text): Self.firstLine(text)
        case let .script(interpreter, _): "\(interpreter) -c"
        }
    }

    private static func firstLine(_ text: String) -> String {
        let line = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            .first.map(String.init) ?? text
        return line.count > 80 ? String(line.prefix(80)) + "…" : line
    }

    /// `apelin_background_result`: one job's answer, waiting for it when
    /// asked, or the list of the jobs this conversation started.
    private func backgroundResult(
        arguments: JSONValue,
        cancellation: CancellationHandle?,
    ) async throws -> AgentToolResult {
        guard let id = arguments.argNonEmptyString("job_id") else {
            let jobs = await background.all()
            guard !jobs.isEmpty else {
                return text(
                    "This conversation has no background job. Start one with shell_run or code_run and `background: true`;"
                        + " it answers at once with a job id you read here.",
                )
            }
            return try json(BackgroundJobListing(running: await background.runningCount, jobs: jobs.map(Self.report)))
        }
        let wait = min(120, max(0, arguments.argInt("wait_seconds") ?? 0))
        if wait > 0 {
            let cancelled: @Sendable () -> Bool = {
                do {
                    try cancellation?.throwIfCancelled()
                    return false
                } catch {
                    return true
                }
            }
            _ = await background.waitFor(id, seconds: wait, cancelled: cancelled)
        }
        guard let job = await background.collect(id) else {
            return text(
                "No background job \(id) in this conversation: either the id is wrong, or its answer was already collected."
                    + " Call apelin_background_result with no job_id to list the jobs.",
            )
        }
        return try json(Self.report(job))
    }

    /// One job as the model reads it: running, finished with its answer, or
    /// failed with the reason.
    static func report(_ job: BackgroundJobs.Job) -> BackgroundJobReport {
        let elapsed = Int(Date().timeIntervalSince(job.started) * 1000)
        guard let outcome = job.outcome else {
            return BackgroundJobReport(
                jobID: job.id,
                state: "running",
                tool: job.tool.rawValue,
                label: job.label,
                elapsedMilliseconds: elapsed,
            )
        }
        guard outcome.failure == nil else {
            return BackgroundJobReport(
                jobID: job.id,
                state: "failed",
                tool: job.tool.rawValue,
                label: job.label,
                elapsedMilliseconds: elapsed,
                reason: outcome.failure,
            )
        }
        return BackgroundJobReport(
            jobID: job.id,
            state: "finished",
            tool: job.tool.rawValue,
            label: job.label,
            elapsedMilliseconds: elapsed,
            exitCode: outcome.exitCode,
            stdout: outcome.stdout,
            stderr: outcome.stderr,
            truncated: outcome.truncated,
        )
    }

    /// A Debug build's note on the identifiers Apelin made up, while
    /// nothing this project built is installed; nil too when that list does
    /// not read, since then nothing says the first install is still ahead.
    private func firstInstallIdentifierHint() async -> String? {
        guard let hint = PlaceholderIdentifiers.buildHint(in: root),
              let installed = try? await backend.installations(InstallationListToolRequest(projectID: project.id)),
              installed.installations.isEmpty
        else { return nil }
        return hint
    }

    /// The skills folder's tools; unavailable where the session has none.
    func skillTools() throws -> SkillTools {
        guard let skills else { throw ToolDeniedError(message: "Skills are unavailable.") }
        return SkillTools(directory: skills)
    }

    /// The skills folder's proposal tool, and the ledger beside it;
    /// unavailable where the session has no skills folder.
    // FORK-PERSONALISATION: IDE C7b — đề nghị kỹ năng có duyệt (owner, 2026-12-15)
    func skillProposalTool() throws -> SkillProposalTool {
        guard let skills else { throw ToolDeniedError(message: "Skills are unavailable.") }
        return SkillProposalTool(directory: skills)
    }

    /// The memory a call reaches: this session's project's, or the
    /// project it names, by projectID or folder as apelin_project_list
    /// answers them. A projectID no project has now still reaches the
    /// records kept for it, to change or delete, but takes no new one.
    private func memoryTools(_ store: MemoryStore, naming reference: String?) async throws -> MemoryTools {
        guard let reference else {
            let refusal = project.isTemporary
                ? "General Chat has no project of its own: name it with project (its projectID or folder name, as apelin_project_list answers them), or use scope global."
                : nil
            return MemoryTools(store: store, projectID: project.id, newRecordRefusal: refusal,
                               root: project.isTemporary ? nil : root)
        }
        let target: ProjectIdentity
        do {
            target = try await backend.resolveProject(reference)
        } catch {
            guard (try? store.read())?.records.contains(where: { $0.projectID == reference }) == true else { throw error }
            return MemoryTools(
                store: store,
                projectID: reference,
                newRecordRefusal: "No project has the id \(reference) now: its memories can be changed or deleted, not added to.",
            )
        }
        guard !target.isTemporary else { throw ToolDeniedError(message: "a temporary chat keeps no memories of its own") }
        return MemoryTools(store: store, projectID: target.id)
    }

    /// The projects the records of `snapshot` are kept for, by projectID,
    /// as apelin_project_list names them; one that is not there is gone.
    private func memoryProjects(_ snapshot: MemorySnapshot) async throws -> [String: MemoryListing.Project] {
        let listing = try await backend.projects()
        var projects: [String: MemoryListing.Project] = [:]
        for listed in listing.projects {
            projects[listed.projectID] = MemoryListing.Project(folder: listed.folder, displayName: listed.displayName)
        }
        // a list cut short is no proof that a project is gone
        guard listing.truncated else { return projects }
        for id in Set(snapshot.records.compactMap(\.projectID)) where projects[id] == nil {
            guard let found = try? await backend.resolveProject(id), found.id == id else { continue }
            projects[id] = MemoryListing.Project(folder: found.name.rawValue, displayName: nil)
        }
        return projects
    }

    /// The root a read tool reads `path` from: the project's, unless the
    /// path is absolute and lies in one of the read-only roots.
    func readRoot(for path: String) -> ScopedRoot {
        readOnlyRoots.root(containing: path)?.root ?? root
    }

    /// The read tools against the root this call's `path` lies in.
    // FORK-PERSONALISATION: kiểm cú pháp ngay sau khi sửa tệp (owner, 2026-12-18)
    /// A write's answer with what `SyntaxCheck` says about the file now. The
    /// write has happened by then, so nothing here may fail the call.
    private func checked(_ written: String, _ arguments: JSONValue, _ context: HostCallContext) async -> String {
        guard let path = arguments.argString("path") else { return written }
        let check = SyntaxCheck(root: root)
        switch check.plan(for: path) {
        case .skip:
            return written
        case let .answer(line):
            return written + "\n" + line
        case let .compile(argv):
            // The host decides from the session's mode whether a command
            // nobody approved may run; a refusal is "not checked".
            var unasked = context
            unasked.approval = .notRequired
            let request = RunCodeRequest(
                context: unasked,
                invocation: .argv(argv),
                workingDirectory: ".",
                timeoutSeconds: SyntaxCheck.timeoutSeconds,
            )
            do {
                guard let response = try await backend.syntaxCheck(request) else { return written }
                return written + "\n" + SyntaxCheck.verdict(response, path: path)
            } catch {
                return written + "\nSyntax: not checked (the command was not allowed or did not start)"
            }
        }
    }

    private func readFiles(_ arguments: JSONValue) -> ProjectFileTools {
        let path = arguments.argString("path") ?? "."
        guard let readOnly = readOnlyRoots.root(containing: path) else { return ProjectFileTools(root: root) }
        return ProjectFileTools(root: readOnly.root, shownRoot: readOnly.shownAs)
    }

    /// What a read tool's refusal of a path outside the project adds: the
    /// folders it reads besides.
    private func readOnlyNote(_ tool: InvocationFacts.Tool) -> String {
        guard case let .local(name) = tool, ReadOnlyRoots.tools.contains(name),
              let note = readOnlyRoots.refusalNote
        else { return "" }
        return "; " + note
    }

    /// Runs `body` until it answers or the call is cancelled: a stop does
    /// not wait for a long wait on another conversation to run out.
    static func untilCancelled<T: Sendable>(
        _ cancellation: CancellationHandle?,
        _ body: @escaping @Sendable () async throws -> T,
    ) async throws -> T {
        let task = Task { try await body() }
        let registration = cancellation?.onCancel { _ in task.cancel() }
        defer {
            registration?.cancel()
            task.cancel()
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func text(_ string: String) -> AgentToolResult {
        AgentToolResult(content: [.text(TextContent(text: string))])
    }

    private func json(_ value: some Encodable) -> AgentToolResult {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = (try? encoder.encode(value)) ?? Data("{}".utf8)
        return text(String(decoding: data, as: UTF8.self))
    }
}
