/// Every tool an agent session offers, by the name the model calls it and
/// the session's events record it. ApelinAgent says what each one does
/// (`ToolCatalog`); the session host and the app read the names from here,
/// so a rename reaches all three at once.
///
/// A tool that acts on what Apelin keeps — its projects and templates, the
/// packages it installs, the device, toolchains and SDKs, conversations,
/// memory, skills, its settings — or reaches past the device, as the web
/// fetch does, is `apelin_<scope>_<verb>`; a generic verb on the session's
/// own project is `<domain>_<verb>`: `file_*`, `shell_run` and the
/// repository's `git_*`. MCP tools keep kwwk's `mcp__<server>__<tool>`.
public enum AgentToolName: String, Sendable, Hashable, Codable, CaseIterable {
    case fileWrite = "file_write"
    case fileEdit = "file_edit"
    case fileCreate = "file_create"
    case fileRead = "file_read"
    case fileList = "file_list"
    case fileGrep = "file_grep"
    case fileFind = "file_find"
    case fileShow = "file_show"
    // FORK-PERSONALISATION: trợ lý phụ đọc hộ apelin_explore (owner, 2026-12-10)
    /// A read-only helper for a heavy reading task: a second, nested agent
    /// with its own message list and a minimal prompt of its own, offered
    /// only the read tools, which reads and answers one short block with
    /// evidence. Nothing it does is written to this session's plan or log,
    /// and it never runs a command or changes a file.
    case explore = "apelin_explore"
     /// The copies `file_write`, `file_edit` and `file_create` keep of what
     /// they replace: one write's rollback, and the list of what a file's
     /// rollback would reach.
     case fileRevert = "file_revert"
     case fileBackups = "file_backups"
    case shellRun = "shell_run"
    /// Runs a program the model wrote, as mobile, in the session's project:
    /// `source` for one of `RunCodeSpec.interpreters` alone. Never as root,
    /// never a plain command line (that is `shell_run`), and every run needs
    /// the user's approval in Confirm — never a preset, never for the
    /// session.
    case codeRun = "code_run"
    // FORK-PERSONALISATION: việc nền cho lệnh dài (owner, 2026-12-10)
    /// The work a long command was handed to instead of holding the turn:
    /// `shell_run` and `code_run` take `background: true`, answer at once
    /// with a job id, and go on their own, so a build or a long check does
    /// not sit in the way of the next step. This tool reads one job's answer
    /// later — waiting for it when asked — or lists the jobs the
    /// conversation started. It runs nothing itself and changes nothing, so
    /// collecting a result asks no one.
    case backgroundResult = "apelin_background_result"
    /// The plan the assistant is carrying out: it writes the whole list of
    /// steps with where each one stands, and the user sees it in the
    /// conversation's plan bar. It is the assistant's own note in the
    /// session — nothing on the device changes — and the rules
    /// (`AgentPlanRules` and `SessionPlan`) hold it to a plan that can be
    /// resumed after a compaction, a model switch or a conversation opened
    /// again: at most twelve steps, one running, and a step only `done`
    /// with evidence naming a tool that really ran.
    case planUpdate = "plan_update"
    // FORK-PERSONALISATION: công cụ todo_update, danh sách việc còn lại (owner, 2026-12-10)
    /// The work that outlives the turn under way: the items the user asked
    /// for and what is still left, apart from `plan_update`, which is the
    /// bar of the run running now. Kept in the session's log like the plan,
    /// so a compaction, a model switch or a reopened conversation still knows
    /// what is left.
    case todoUpdate = "todo_update"
    case sdkAnalyzeFramework = "apelin_sdk_analyze_framework"
    case sdkReadHeader = "apelin_sdk_read_header"
    case projectBuild = "apelin_project_build"
    case packageInstall = "apelin_package_install"
    case packageRemove = "apelin_package_remove"
    case packageList = "apelin_package_list"
    case packagePublish = "apelin_package_publish"
    case deviceRespring = "apelin_device_respring"
    case packageConfirmLoaded = "apelin_package_confirm_loaded"
    case logRead = "apelin_log_read"
    case crashList = "apelin_crash_list"
    case crashRead = "apelin_crash_read"
    case crashSymbolicate = "apelin_crash_symbolicate"
    case screenCapture = "apelin_screen_capture"
    case screenReadTree = "apelin_screen_read_tree"
    case screenInteract = "apelin_screen_interact"
    /// Drives a browser as a page instead of a tree: one call is one read or
    /// one action on the screen, shaped so a page's words and its controls
    /// fit a conversation (`BrowserTool`).
    case browser = "apelin_browser"
    // FORK-PERSONALISATION: công cụ điều khiển trang web Apelin hiện trong chat (owner, 10/12/2026)
    /// Drives the web page Apelin itself shows inside this chat, by its DOM
    /// rather than by the screen's accessibility tree: one call opens, reads,
    /// finds, clicks, types, presses a key, scrolls, waits, evaluates,
    /// checks or closes (`WebPageTool`). The page is the one the app draws in
    /// the conversation, so it is not the browser this process drives; the
    /// two talk through a mailbox on disk. Each call is one consent.
    case page = "apelin_page"
    case memoryList = "apelin_memory_list"
    case memorySave = "apelin_memory_save"
    case memoryDelete = "apelin_memory_delete"
    // FORK-PERSONALISATION: IDE C3c — trích dẫn có dấu nội dung (owner, 2026-12-14)
    /// Where a symbol's name is found in the session's own project, each hit a
    /// citation pinned to the fingerprint of the whole file it was read from,
    /// and a later call that says whether those citations are still current,
    /// stale (the file changed) or gone. A reading only, textual and
    /// `confidence: low`: it never grants the right to change a file.
    case codeCitations = "code_citations"
    case skillList = "apelin_skill_list"
    case skillRead = "apelin_skill_read"
    case skillSave = "apelin_skill_save"
    case skillRemove = "apelin_skill_remove"
    // FORK-PERSONALISATION: IDE C7b — công cụ đề nghị kỹ năng học được (owner, 2026-12-15)
    /// A skill a session wants to keep from work it met: its text, its
    /// evidence, its checks and the way to switch it off, proposed to the
    /// user, who reads all of it on the card before anything is saved. The
    /// call writes the learning ledger and, with the card approved, the
    /// skill itself, switched off: nothing offers it to a chat until the
    /// user turns it on in Settings ▸ Skills.
    case skillPropose = "apelin_skill_propose"
    case notificationSend = "apelin_notification_send"
    case webFetch = "apelin_web_fetch"
    case httpRequest = "apelin_http_request"
    case webSearch = "apelin_web_search"
    /// Generates one or more images through the provider the session is
    /// already signed in to. Credentials come from the runner, never from
    /// the model's arguments or the approval card.
    case generateImage = "apelin_generate_image"
    case feedbackSend = "apelin_feedback_send"
    case feedbackRead = "apelin_feedback_read"
    case feedbackEdit = "apelin_feedback_edit"
    case projectCheckDistribution = "apelin_project_check_distribution"
    // FORK-PERSONALISATION: IDE C5 — mot viec hai nguoi lam (owner, 2026-12-16)
    case jobRun = "apelin_job_run"
    /// Reads back the durable job records this session's folder holds, so a
    /// job left running by a process that is gone can be reported instead of
    /// silently forgotten.
    case jobsList = "apelin_jobs_list"
    /// Keeps and reads the jobs handed to another machine, with what may be
    /// done about one after the connection came back.
    case remoteJobs = "apelin_remote_jobs"
    case templateList = "apelin_template_list"
    case projectList = "apelin_project_list"
    case projectCreate = "apelin_project_create"
    case projectRename = "apelin_project_rename"
    case projectDelete = "apelin_project_delete"
    case gitStatus = "git_status"
    case gitDiff = "git_diff"
    case gitStage = "git_stage"
    case gitUnstage = "git_unstage"
    case gitCommit = "git_commit"
    case gitInit = "git_init"
    case gitFetch = "git_fetch"
    case gitPull = "git_pull"
    case gitPush = "git_push"
    case gitClone = "git_clone"
    case gitReadSettings = "apelin_git_read_settings"
    case gitSetAuthor = "apelin_git_set_author"
    case gitSaveCredential = "apelin_git_save_credential"
    case gitRemoveCredential = "apelin_git_remove_credential"
    case gitCreateRepository = "apelin_git_create_repository"
    case gitCreateIssue = "apelin_git_create_issue"
    case conversationCreate = "apelin_conversation_create"
    case conversationSend = "apelin_conversation_send"
    case conversationList = "apelin_conversation_list"
    case conversationRead = "apelin_conversation_read"
    case conversationStop = "apelin_conversation_stop"
    case toolchainList = "apelin_toolchain_list"
    case sdkList = "apelin_sdk_list"
    case toolchainSetup = "apelin_toolchain_setup"
    case sdkImport = "apelin_sdk_import"
    case toolchainSelfTest = "apelin_toolchain_self_test"
    case projectSetEnvironment = "apelin_project_set_environment"
    case runJavaScript = "apelin_run_javascript"
}

public extension AgentToolName {
    /// The tools that hand a run's program to the host's `agentRunCode`: a
    /// command line through the shell, or a program the model wrote for one
    /// interpreter. Wherever a rule is about "the program this call runs",
    /// it names these two together.
    static let runCodeTools: Set<AgentToolName> = [.shellRun, .codeRun]

    /// The names earlier builds gave a tool (0.1.8 and before, and
    /// `notify_user` after it), for the events and transcripts recorded
    /// then. None of them is a current name.
    static let legacyNames: [String: AgentToolName] = [
        "write_file": .fileWrite,
        "patch_file": .fileEdit,
        "create_file": .fileCreate,
        "read_file": .fileRead,
        "list": .fileList,
        "grep": .fileGrep,
        "find": .fileFind,
        "run_code": .shellRun,
        "analyze_framework": .sdkAnalyzeFramework,
        "framework_header": .sdkReadHeader,
        "build": .projectBuild,
        "install": .packageInstall,
        "remove_package": .packageRemove,
        "respring": .deviceRespring,
        "confirm_loaded": .packageConfirmLoaded,
        "read_logs": .logRead,
        "list_crashes": .crashList,
        "read_crash": .crashRead,
        "symbolicate_crash": .crashSymbolicate,
        "capture_screen": .screenCapture,
        "read_ui_tree": .screenReadTree,
        "ui_action": .screenInteract,
        "memory_list": .memoryList,
        "memory_save": .memorySave,
        "memory_delete": .memoryDelete,
        "read_skill": .skillRead,
        "notify_user": .notificationSend,
        "check_distribution": .projectCheckDistribution,
        "job_run": .jobRun,
        "jobs_list": .jobsList,
        "remote_jobs": .remoteJobs,
        "project_template_list": .templateList,
        "project_create": .projectCreate,
        "git_settings": .gitReadSettings,
        "git_set_author": .gitSetAuthor,
        "git_save_credential": .gitSaveCredential,
        "git_remove_credential": .gitRemoveCredential,
        "conversation_create": .conversationCreate,
        "conversation_send": .conversationSend,
        "conversation_list": .conversationList,
        "conversation_read": .conversationRead,
        "conversation_stop": .conversationStop,
        "toolchain_list": .toolchainList,
        "sdk_list": .sdkList,
        "toolchain_setup": .toolchainSetup,
        "sdk_import": .sdkImport,
        "toolchain_self_test": .toolchainSelfTest,
        "project_environment_set": .projectSetEnvironment,
    ]

    /// The tool a recorded name means: a current name or one an earlier
    /// release used; nil for any other, such as an MCP server's.
    static func canonical(_ name: String) -> AgentToolName? {
        AgentToolName(rawValue: name) ?? legacyNames[name]
    }
}
