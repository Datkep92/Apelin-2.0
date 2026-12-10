# Quyết định chi tiết (tách từ AGENTS.md)

> Phần này được chuyển **nguyên văn** từ `AGENTS.md` để tệp nạp sẵn của agent ngắn lại.
> Mọi liên kết cũ tới tiêu đề cũ nay trỏ tới tệp này.
> Chỉ mở khi cần chi tiết của một quyết định cũ; công việc hiện tại nằm ở
> `CA_NHAN_HOA.md` ▸ §9 và handoff `active`.

## Decisions

What `CHECKLIST.md` asked to be written down, and where the answer lives.

- **The wire** (`Packages/ApelinKit/Sources/ApelinProtocol`) is a closed
  list of operations, `AppOperation`, and none of them is `exec(path, argv)`:
  `hello` (answered by apelind itself with the install root it derived from
  its own path, its protocol version and the operation list);
  `toolchainStatus`, `toolchainCatalog`, `toolchainSetup`, `toolchainRemove`,
  `toolchainSelfTest`, `toolchainSetDefault`; `sdkList`,
  `sdkImport`, `sdkRemove`; `environmentAttach`, `environmentCancel`;
  `extensionList`, `projectCreate`, `projectCheck`, `projectRename`,
  `projectDelete`; `buildStart`,
  `buildAttach`, `buildCancel`; `installPackage`, `removePackage`,
  `installationList`, `respring`, `approvalDigestState`;
  `fileRead`, `protectedEditOpen`, `protectedEditCommit`; `ptyOpen`,
  `ptyAttach`, `ptyResize`, `ptyClose`; `logStream`, `crashList`,
  `crashOpen`, `crashSymbolicate`; `confirmLoaded`, `confirmLoadedAttach`, `captureScreen`,
  `readUITree`, `uiAction`; `agentOpen`, `agentPrompt`, `agentSteer`,
  `agentAbort`, `agentRewind`, `agentCompact`, `agentPlan`, `agentApprove`, `agentAttach`, `agentList`, `agentClose`,
  `agentRunCode`, `agentCredentialImport`, `agentAccountList`, `agentSkillList`, `agentAPIConfiguration`, `agentModelList`, `agentModelActivate`, `agentModelProbe`, `agentSignIn`,
  `agentSignInRespond`, `agentSignInCancel`, `agentSignOut`; `toolHostOpen`, `toolHostClose`,
  `toolHostCall`;
  `gitStatus`, `gitDiff`, `gitStage`, `gitUnstage`, `gitCommit`, `gitInit`,
  `gitClone`, `gitCloneInto`, `gitFetch`, `gitPull`, `gitPush`, `gitSettings`,
  `gitAuthorSet`, `gitCredentialSet`, `gitCredentialRemove`,
  `gitRepositoryCreate`, `gitIssueCreate`;
  `distributionRepositoryList`, `distributionRepositoryCreate`,
  `distributionRepositoryLink`, `distributionRepositoryUnlink`,
  `distributionPublish`, `feedbackSend`, `feedbackRead`, `feedbackEdit`,
  `feedbackStarState`, `feedbackStar`;
  `transferExport`, `transferInspect`, `transferImport`. Every one is
  in the list today; most answer `unimplemented` until their domain lands.
  The envelope (protocol version 2) carries `op`, `protocolVersion`,
  `requestID` and a JSON `payload`, with descriptors beside it by index
  (`DescriptorSlot`); a reply is `ok` with a JSON payload or `error{code,
  message, reason?}` (`reason` an open-ended name a caller acts on, absent
  when unset). Between the app and apelind it is an XPC dictionary
  (`Shared/Protocol/XPCEnvelope.swift`, descriptors as XPC fd objects); between
  apelind, its session host and the workers it is a `WorkerChannel` frame
  (length-prefixed JSON over a socketpair, descriptors by `SCM_RIGHTS`).
  Long work is a task: `TaskID`, events numbered by `EventSeq` from 1 with no
  gaps, read by a long-poll attach with `afterSeq` (replay is a lower
  `afterSeq`), ended by a `state` event, stopped by a cancel.
  An operation is added in four places together: its case in
  `AppOperation.swift` (`domain`, `requestType`); its request/response types
  and `ApelinService` method in `Operations/<Domain>.swift`; its case in
  `Apelind/Dispatch/<Domain>Handler.swift` (and `CallerPolicy` if a worker may
  call it); and this list. A worker-served operation is then a case in that
  worker's handler.
- **The authenticator** (`Apelind/PeerAuthenticator.swift`) decides before a
  request field is decoded, in this order: the kernel audit token; pid > 1;
  euid 0 or 501; the entitlements `wiki.qaq.apelin.client`,
  `com.apple.private.security.no-sandbox` and `platform-application`, each
  strictly true (the app carries `platform-application`, so it is required;
  drop it from both or neither); `proc_pidpath` realpath-equal to
  `<install root>/Applications/Apelin.app/Apelin`; that file regular,
  root-owned, owner-executable and not group- or world-writable.
- **No CLI.** The app is the only peer. A CLI would be a second one, added to
  `clientPaths`, signed with its own entitlements, and written down here.
  The console (below) is the app itself, and the workers reach the session
  host only through the socketpair it made for them, so neither is a peer.
- **Process layout.** `apelind` (root, the launchd job, on demand) is the
  proxy: it authenticates the peer, answers `hello`, forwards everything else
  unread, and exits 15 min after its last connection, request and session-host
  work (`Apelind/Proxy/WorkLedger.swift`) — past launchd's ten-second respawn
  throttle. `apelind-session` (root) is the same executable with
  `--session` and a socketpair as descriptor 3, the proxy's child — that
  name is only its `argv[0]`: the kernel names both processes `apelind`, so
  `killall` cannot tell them apart, and the host writes its pid to
  `<install root>/var/lib/apelin/session.pid` for a restart test to kill
  (`Documents/Console.md`). It holds the task
  registry (records and events in `<install root>/var/lib/apelin/tasks/`, an
  unfinished task resumed or `interrupted` on relaunch, an event line a crash
  cut short — a last fragment with no newline — cut off the file at load; a
  whole line that does not read stays in the file, is read past, and its
  number is an `unreadable` event, so the events after it and the final
  `state` survive with no gap), the worker supervisor and the
  per-domain dispatch (`Apelind/Dispatch/<Domain>Handler.swift`). Workers are
  spawned from `<install root>/usr/libexec/apelin/<name>` only if root-owned
  and writable by root alone, with `POSIX_SPAWN_CLOEXEC_DEFAULT`, the channel
  as descriptor 3, and — for mobile roles — uid, gid and groups 501 set by
  `posix_spawnattr_set_*_np` before exec; `WorkerMain` refuses an assignment
  for another role and drops to mobile itself if it is still root. The host
  records each worker's role at spawn and ignores what a worker says it is;
  `CallerPolicy` lets the agent call task-level operations (and
  `agentRunCode`; conversations, its project's or another's: `agentOpen`,
  `agentPrompt`, `agentList`, `agentAttach`, `agentAbort`, `agentClose`,
  each narrowed by AgentHandler; the device's toolchains and SDKs:
  `toolchainStatus`, `toolchainCatalog`, `toolchainSetup`,
  `toolchainSelfTest`, `sdkList`, `sdkImport`, a setup or import narrowed
  by `AgentEnvironmentRules`, and `environmentAttach` for the tasks its own
  session started — its git tasks too; never a removal or a cancel;
  `projectRename`, narrowed by `AgentProjectRenameRules`; `projectDelete`,
  narrowed by `AgentProjectDeleteRules`; `installationList`,
  every project's; `feedbackSend` and `feedbackEdit`, narrowed by
  `AgentFeedbackRules`, and `feedbackRead`;
  `gitRepositoryCreate`, narrowed by `AgentRepositoryCreateRules`;
  `gitIssueCreate`, narrowed by `AgentIssueCreateRules`;
  `distributionPublish`, narrowed by `AgentPublishRules`, the rest of the
  package repository's operations staying the app's), the
  environment worker `installPackage`, `removePackage`
  and `buildAttach` (its local toolchain package, through the same bridge),
  the diagnostics worker `crashOpen` and `respring`, and nothing else call
  anything. Workers: `apelin-environment` (toolchain, SDKs, git, transfer
  files; ApelinEnvironment, ApelinGit, ApelinProject, Packages/ApelinToolchain,
  which brings ApelinFormats' ApelinCodeSign),
  `apelin-build` (extensions, projects, builds; ApelinProject, ApelinBuild,
  Packages/ApelinFormats), `apelin-agent` (one per session; ApelinProject,
  Packages/ApelinAgent), `apelin-diagnostics` (icli, crashes, UI;
  Packages/ApelinDiagnostics), all mobile; `apelin-log-reader` (root,
  ApelinCore, ApelinProtocol and ApelinLogReaderWorker only). apelin-log-reader
  adds to ApelinCore and ApelinProtocol only ApelinLogReaderWorker, whose
  closure is ApelinLogReader, its Objective-C shim and the shared request
  types; apelind links those two, ApelinToolHost and ApelinToolCore
  (Packages/ApelinToolHost) and compiles the vendored IrisinExternalClient
  (`Apelind/Vendor/`, MIT, Irisin 4.7.0, its LICENSE beside it) — every one
  of them system code that depends on nothing else. `make harness` checks
  all of it (`Scripts/check-system-only.py`). The agent, diagnostics and
  log-reader workers' `main.swift` is one call into a package library
  (`ApelinAgentWorker`, `ApelinDiagnosticsWorker`, `ApelinLogReaderWorker`),
  so the logic is tested by `make harness`.
  Each worker's entitlements are `Packaging/Workers/<name>.entitlements`,
  never the client key.
- **The session host's own work** (`Apelind/Session/`), all of it state in
  `<install root>/var/lib/apelin/`, root's and 0700:
  - *Lifecycle.* `TaskRegistry.load` hands back every task the last host left
    running — the event log, not the record, says how far a task got and in
    what state, so one whose last `state` event is final is written back
    finished and never resumed, and only forward: a record already final
    keeps its state whatever the last readable line says, and when no final
    `state` line reads at all, the lines past the last that read become
    `unreadable` events and a closing `state` with the record's state and a
    note that its line could not be read is appended to the log, so an
    attach still ends on one —; the resumer registered for its kind
    (`registerResumer`) keeps it, the rest end `interrupted`. The record
    is written when the task is made, when its state moves, and for a
    resume plan or a cancel, never for an ordinary event (a reopened
    conversation relays tens of thousands), so `load` takes `lastSeq` and
    `updatedAt` from the last event that reads, the time only forward. Installs resume: a staged one is
    submitted again under its own transaction ID (irisind answers `dup`), a
    submitted one is followed again from the last event relayed. Builds and
    environment tasks resume (`Session/TaskResume.swift`): `startTask(…,
    resumable: true)` writes the operation, its payload and the calling
    worker into `resume` before the worker sees it; on relaunch, after the
    workers are configured, the host appends `resumed` {resumes} (numbering
    goes on from the last event) and sends the same request to a new worker
    under the same task ID with `resumed` in the frame header — a build keeps
    its build ID, and passes the host's checks again first. The worker starts
    over: apelin-build removes the build's artifact record and
    `Builds/<projectID>/<buildID>/`, apelin-environment's start clears
    staging and every project folder named in `Environment/clones/<taskID>`
    (still a repository or empty), a clone that had ended (its folder
    unmarked, a repository of the request's URL and branch whose
    `.git/config` names the task as `apelin.cloneTask`, written before the
    marker goes) answers that folder, an import answers an SDK already registered as that record,
    toolchain setup goes on from its job record, a `transferExport` writes
    its file again.
    Ended instead, with the reason: a task an agent session started (the
    session ended with the old host, so nothing would read it), a task
    started with a descriptor, a request whose URL has a user, password,
    query or fragment (credentials are never written down), `toolchainRemove`
    (its removal is an install task that resumes itself), `transferImport`
    (a project it placed would be placed twice; a toolchain install it made
    is in its job record for the same import run again), a cancel asked for
    before the stop (`cancelled`), and a task already resumed twice
    (`TaskResume.maximumResumes`), so a crash loop cannot keep apelind up.
    apelin-build kills its tools when the host's channel closes. A session
    host that exits while it reported work is started again by the proxy
    1.5 s later, so its tasks resume without waiting for the app. The work
    report counts tasks by kind (build, environment, terminal, agent,
    install, load check, sign-in) — resumed ones included —, live workers and tool
    extensions; the proxy counts the app.
  - *Install bridge* (`Session/Install/`). The host is irisind's client:
    apelind carries `wiki.qaq.irisin.client` (with `platform-application` and
    `no-sandbox`; the app and the workers never do), the main package
    depends on `wiki.qaq.irisin (>= 4.7.3)` — from 4.7.3 irisind takes an external client only at euid 0, which the session host is; nothing running as mobile may call it. `installPackage{artifactID,
    digest}` takes a build's artifact — recorded by the host from the build
    worker's own `artifact` event (`path` inside the data folder, `digest`,
    `packageID`, `version`, `projectID`, `packagingDigest`, `packageFiles`) —, a toolchain
    package `toolchain-<id>` from apelin-environment:
    `Environment/Artifacts/<artifactID>.deb`, which must be
    `wiki.qaq.apelin.toolchain.<id>` (the one Apelin-prefixed family a
    non-IDE source may install, and only that source; the environment
    worker removes only its own records) — or, from the app only,
    `file:<path inside ~/Documents/wiki.qaq.apelin>`. A writer for the
    bridge sets `DebPackageWriter.controlCompression = .gzip`: a zstd
    control member is judged by the ID its source promised and failed
    loudly if irisind reports another. The host
    copies it into `staging/` while hashing, refuses a digest that is not
    the request's and the build's, reads the control file itself (gzip, xz
    or plain control members), applies the managed-package rules, writes
    the installation record (`installations/<id>.json`: project and build,
    artifact digest, package, version, the lowercase-UUID transaction ID it
    chose, then irisind's receipt) and submits the staged copy by
    descriptor. When irisind refuses it, and only then, the host names who
    is in the way (`InstallConflicts`): each installed package whose
    `var/lib/dpkg/info/<package>.list` lists a file the build recorded
    (unless the deb Replaces it), or that the deb's unversioned Conflicts
    or Breaks names (the host compares no versions), as a `conflict` event
    (`InstallConflict`, with the installation `removePackage` takes when
    Apelin made it); the failure says who and how to clear it before
    irisind's own words, which stand alone when nothing is found. irisind
    decided already, and nothing is removed. `removePackage{installationID}`
    acts only on a record whose install succeeded and whose package is
    still installed at that version, with no newer record of the package
    (whose ID the refusal names);
    bootstrap core, Irisin, Apelin and essential or required packages are
    refused both ways, and so is installing over a package Apelin did not
    install (`ManagedPackagePolicy`). The agent removes only what a build
    installed, never a toolchain's record or a file's; apelin-environment
    only its toolchains'.
    `installationList{packageID?, projectID?}` is the read side, the app's
    and the agent's: per package still installed, its newest record
    (installation ID, package, version, project and build; a removal under
    way counts), newest first, with `removable` and the refusal
    `removePackage` from that caller would give as `reason`; the records
    themselves stay root's. The installed state is read from
    `var/lib/dpkg/status`, never through a package manager's binary.
    After a toolchain package's removal, and at start (before anything is
    resumed) for each `usr/lib/apelin/toolchains/<id>` whose package dpkg
    does not list and no install or removal still handles, the host takes
    away the folders roothide's `.jbroot` links kept (`ToolchainTreePruner`):
    only when every entry is a folder or a `.jbroot` link, the links
    unlinked without being followed and the folders removed bottom up; a
    file or any other link keeps the whole tree. `respring` is irisind's.
  - *Approvals* (`Session/Approval/`). The host keeps the Confirm-mode ledger:
    per project the template's build and packaging digests (recorded from
    `projectCreate`'s `descriptionDigests`) and every digest the user
    approved; per agent session its mode (default Confirm) and single-use
    removal approvals. An agent's `buildStart` under Confirm is checked
    against the build digest apelin-build's `projectCheck` reports
    (`descriptionDigests.build`) and forwarded with it as
    `approvedBuildDigest` (any the agent sent is dropped), which
    apelin-build's own check must find before a step runs; its install
    against the artifact's `packagingDigest`, its removal against a
    removal approval; a digest the host cannot get is a change.
    AgentHandler calls `approvals.setMode` on `agentOpen` and
    `recordApproval` / `allowRemoval` when it relays an approval, and
    takes what it added back (`withdrawApproval`,
    `takeRemoval`) when the session's worker does not accept the relay
    (`AgentApprovals.relay`). A description grant stays pending, in memory,
    until its worker accepts it (`confirmApproval`): a digest several
    sessions' relays hold goes only with the last pending grant and never
    once one was accepted, and a withdrawn grant puts back the approval it
    pushed out at the 64-entry cap — unless that one was itself still
    pending, which no worker accepted — in its own place in age order (an
    in-memory stamp per entry, given in file order on load), whatever
    order the grants are withdrawn in. The file's format is unchanged.
    Nothing on the wire writes the ledger, and
    `approvalDigestState` is its read side for the agent.
    The screen (owner, 2026-10-30; `Session/Agent/AgentScreenRules.swift`,
    ApelinProtocol's `ScreenConsent`): the session table keeps each
    session's Ask Before Using the Screen (`asksBeforeScreen`), the app's
    from every `agentOpen` and from an `agentPrompt` that carries it, an
    agent-opened session its opener's. While it is on, in every mode, an
    agent's `readUITree` and `uiAction` (DiagnosticsHandler, before
    `AgentUIActionRules`) each spend one approval the app gave this session
    whose own `approvalRequested` names exactly it — `detail.screenControl`
    {operation, request}, the target and action as the host is asked for
    them —, and `AgentApprovals.authorize` runs an `agentRunCode` whose argv
    word or script names one of `ScreenConsent.programs` (icli, `uiopen`,
    `uishoot`) as a word only on its `.user` approval of a card marked
    `screenControl` with exactly that `command`, or `rootCommand` as root
    (owner checked, Full included), in that directory. A preset, a
    `.relaxed` claim and a session grant run none of them; `agentClose`
    forgets what is left. The app's and the console's calls are untouched.
    Device setups and other projects (2026-10-22, in memory, per session,
    `Session/Agent/AgentEnvironmentRules.swift`, `AgentConversationRules`):
    in every mode an agent's `toolchainSetup` names an Apple catalog product
    and carries no package file, and its `sdkImport` is one branch of an
    HTTPS repository with no user, password, query or fragment and no
    descriptor — never a URL archive, the inbox or a file. Under Confirm
    each one also spends an approval the app gave this session whose own
    `approvalRequested` names exactly it (`detail.toolchainSetup`
    {productID, components} or `detail.sdkImport` {url, branch};
    `AgentApprovals.spend`), so one approval sets up one thing once and
    nothing is granted for the session. Likewise an `agentOpen` or
    `agentPrompt` that reaches another project spends one naming its
    project and its exact prompt or text (`detail.otherProject`), and a
    relayed approval of any call naming another project lets the session
    list and attach to that project's conversations
    (`AgentSessionTable.reachableProjects`, taken back with the relay,
    forgotten on `agentClose`); a temporary chat is never reached. An
    agent's `projectDelete` (2026-10-29, `AgentProjectDeleteRules`) never
    takes its own session's project, in any mode, and under Confirm spends
    one naming the project's id and folder (`detail.projectDelete`
    {projectID, folder, displayName}) after the host resolved it again.
    An agent's `distributionPublish` (owner, 2026-10-29; `AgentPublishRules`)
    names, in every mode, the repository and one digest per file, and each
    file must be an artifact a build reported to this host
    (`ArtifactRegistry.artifact(path:)`) with that digest: only what Apelin
    built, as it built it. Under Confirm it spends one approval naming
    exactly that repository and those files and digests, in order
    (`detail.packagePublish` {repository, sourceURL?, packages: [{buildID,
    packageID, version, architecture, bootstrap, file, digest}]}).
    `environmentAttach` reads only the tasks the session started
    (`startedTasks`, recorded by `startTask`).
  - *Files* (`Session/Files/`). `fileRead` scopes: a project ID or
    `project:<name>`, `sdk:<id>`, `extension:<id>`, `agent-tools:<id>`,
    `grant:<id>` (app only); canonical paths, checked again on the opened
    descriptor (`F_GETPATH`). The protected edit is `protectedEditOpen{path}`
    → a 15-minute single-use grant bound to the file's identity and SHA-256,
    then `protectedEditCommit{grantID, contents | contentsBase64,
    expectedVersion, confirmed}`: existing regular files inside the install
    root only; no symlink, hard link, execute bit, Mach-O, package-manager
    or Apelin record; a LaunchDaemons plist needs `confirmed`; the old
    contents are backed up to `~/Documents/wiki.qaq.apelin/backups/` (every
    level opened `O_NOFOLLOW`, the file handed to mobile, the newest ten
    per file) and replaced through `AtomicReplace` (Fila's AtomicSave:
    temporary beside it, owner, group, mode, ACLs, xattrs and creation time
    kept, fsync, rename, identity checked again right before).
  - *Terminals* (`Session/Terminal/`, after iGhostVT's PTYSession).
    `forkpty`; the child hands the tty to mobile, sets groups, gid and uid,
    proves it cannot regain root, enters the project or home, closes every
    descriptor above 2 and execs the bootstrap's shell with a login
    environment — which also sets `safe.bareRepository=explicit` through
    `GIT_CONFIG_COUNT=1` and `GIT_CONFIG_KEY_0`/`GIT_CONFIG_VALUE_0`,
    protected config a repository cannot turn off, so the user's git takes no bare
    layout it finds by walking up and runs none of its pagers or hooks —, and
    the development environment of the terminal's project (none: the
    defaults), the one shell_run gets (Agent sessions ▸ `agentRunCode`). A login
    shell's `/etc/profile` sets `PATH` anew, so the package ships
    `etc/profile.d/wiki.qaq.apelin.sh` (`Packaging/profile.d/`), which puts
    `APELIN_TOOLCHAIN_BIN` back in front when it is set and does nothing
    anywhere else;
    the host then reads the shell's credentials from the kernel
    and kills it unless all six ids are mobile's. Output is numbered into the
    `terminal` task (`started`, `output` {base64, text}, `exit`), so a
    reattach replays it; `ptyAttach{wantsDescriptor}` hands the app a socket
    to the live terminal. `ptyOpen{initialInput}` types once, for the console.
  - *Agent tools* (`Session/ToolHost/`): `toolHostOpen{id}` validates the
    manifest under `usr/share/apelin/agent-tools/<id>/` and starts the
    extension through `ToolHostClient` as mobile (`runAs`, checked in the
    kernel after spawn); `toolHostCall{sessionID, tool, arguments,
    attachments}` calls a tool the manifest declares; a session is its
    opener's, and an agent's close with it. Files go both ways as
    descriptors beside the envelope (`DescriptorSlot`), never paths: the
    host copies each into an unlinked file in `var/lib/apelin/attachments`
    (≤ 8 per call, ≤ 32 MB each) and passes a read-only descriptor, to the
    extension over its SCM_RIGHTS socket and back to the caller in the
    reply, with `byteCount` and `sha256` (`AttachmentCopies`). The
    extension inherits the host's working directory, never the project's.
    An agent session's caller is apelin-agent (2026-10-29; Agent
    sessions ▸ Agent tool extensions): its gate decides whether a call
    runs, and the host, holding the call to the manifest (the tool, its
    arguments to the schema), decides nothing again, since the extension
    runs as mobile as the worker does.
  - *Notifications* (`Session/Notice/`, after Xrash's). The host posts as
    the app (`NoticePoster`: `UNUserNotificationCenter` through the private
    `initWithBundleIdentifier:`, looked up at run time) when an agent
    session relays `approvalRequested` (title the conversation, subtitle
    "Approval Required", body the call's `reason` from its `toolCall`, else
    the gate's) or `finished` with `completed` (body the turn's last
    `message` with text, its first paragraph as plain text in at most 180
    characters, else "Done") or `failed` (subtitle "Failed", body the last
    `error`), and for the agent's own `notice` {title?, body} (2026-10-24:
    its `apelin_notification_send` tool, for something the reader would want to know
    while away — a long build, install or setup that ended, something to
    do on the device —; subtitle its title, body its body, each one plain
    line, cut to 40 and 180 characters; at most three between two of the
    session's prompts or turn ends, an empty one none; no operation
    carries it, the event is data the host reads by these rules,
    `AgentNoticeRules` in ApelinProtocol). Never for `aborted`, nor for a
    session opened with `closeWhenFinished`. The title is the session's
    latest `title`, else its first message's opening, else "New Chat"; keys
    are `localizedUserNotificationString` keys the app also spells.
    `AgentNoticeTrack` (tested in `Tests/SessionHost/`) decides; a reopened
    session relays its whole log again, so turns, approvals and notices are
    counted per session and their counts kept in `notices.json` (a count it
    lacks is none), and one already counted posts nothing. Identifiers are
    `<session>.turn.<n>`, `<session>.approval.<n>` and
    `<session>.notice.<n>`, the thread is the session, and `userInfo`
    `link` is `apelin://conversation/<session>`, which a tap hands to
    `UIApplication.open` (`ConversationNotices`). Banners are for a reader
    elsewhere: `willPresent` shows nothing while the app is active, opening
    a conversation (or coming back to it) removes its delivered ones, so
    does deleting it or its project (a banner left behind would open
    nothing), and the app asks for authorization when the reader first
    sends a message.
    Two declarations, or authorization stays false with no error but the
    device log's: `com.apple.private.usernotifications.bundle-identifiers`
    naming `wiki.qaq.apelin` on apelind and on the app, and
    `SBAppUsesLocalNotifications` in the app's Info.plist; the packager
    requires all three. A tap in Notification Center or on the Lock Screen
    that only slides the row aside to show Open is SpringBoard's rule for
    every app, not a fault in the request: on an iPhone with no Face ID or
    Touch ID unlock and `SBAlwaysAllowDefaultAction` unset (CoverSheet's
    `shouldHintForDefault`, logged `notCape - doesn'tForceDefault`), it
    hints instead of running the default action, and Open or a swipe runs
    it. A banner tap is never hinted, nor any tap on an iPad. Every iPhone
    vphone hints; to test one tap, write `SBAlwaysAllowDefaultAction`
    (bool, true) to `com.apple.springboard` (`allowsDefault`, live, no
    respring) and delete it afterwards.
  - Every spawn to mobile (workers, shells, extensions) is checked after
    the fact with `proc_pidinfo`: effective, real and saved uid and gid all
    501, or the process is killed (`verifyDropped`, `Spawn.swift`).
  `Scripts/test-session-host.sh`, in `make harness`, runs the macOS half
  (`Tests/SessionHost/`): record persistence and resume (a build restarted
  over a real channel, the refusals, the cancel, the retry bound), CallerPolicy, the
  edit rules on a temporary root, the managed-package rules, the bridge
  against a fake irisind, the folders a removed toolchain leaves, the
  ledger, the control reader, the attachment
  copies, ordinary events leaving the record alone and its number and time
  read back from the log, one `agentOpen` of a session at a time, Ask
  Before Using the Screen's refusals and spends in every mode
  (`ScreenConsentChecks.swift`), and a real PTY.
  `Documents/Console/scripts/i1-smoke.json` drives it on a device;
  `r1-resume-build.json`, `r1-resume-sdk-import.json` and
  `r2-resume-toolchain.json` check a resume, killing the host by its
  `session.pid` (steps in `Documents/Console.md`).
- **The environment worker** (`Packages/ApelinKit/Sources/ApelinEnvironment`,
  `EnvironmentWorker`; layout in `EnvironmentLayout`). A task-starting
  operation is checked before it is accepted — a bad request is the reply,
  not a failed task — then runs in `Environment/staging/<taskID>/` and ends
  with `state`.
  *SDKs*: imported from an HTTPS archive, a descriptor, a folder or archive
  in `~/Documents/wiki.qaq.apelin/inbox/`, or one branch of a
  one-SDK-per-branch repository (shallow clone, HTTPS only); archives are
  unpacked entry by entry through libarchive (no `..`, absolute or repeated
  names, no directory through a link, no special files, bounded); identity
  only from `SDKSettings.json`, `Foundation.tbd` and the Swift interfaces;
  every link must resolve inside; Mach-O judged by header type through
  ApelinMachO — `MH_DYLIB`, `MH_DYLIB_STUB`, `MH_OBJECT` pass, `MH_EXECUTE`
  in any slice or static-archive member, `MH_BUNDLE` and the rest are
  refused; each file's check and digest run on up to four cores, and the
  digest and a refusal are the ones walk order gives. Registered as
  `SDKs/<CanonicalName>-<sha8>/` by one rename, then
  `SDKs/.registry/<id>.json` (the commit point); a tree without a record is
  swept at worker start. Removal refuses an SDK a project binds. Sources live
  in `Environment/sdk-sources.json`; without that file the default source is
  `owngoal-dev/iOS-SDKs`, enabled by the owner on 2026-10-19. It credits
  `xybp888/iOS-SDKs` and keeps one SDK per branch, starting at 14.5. The
  13.0–14.4 trees lack C++ standard library headers and are excluded.
  All 23 branches it keeps (14.5 to 27.1) are offered, with no filter: on
  an iPhone 15 Pro running iOS 17.3.1 each was imported again and built,
  with CLT 27.0, a C++, an Objective-C CLI and the tweak template's dylib
  that ran and loaded there, and 14.5–17.0 also Swift with CLT 15.0
  (2026-10-21, `Documents/Research/Device-Validation.md` ▸ Real devices). An
  explicit list, including an empty one, replaces the default. SDKs stay
  Apple's under Apple's terms.
  *Git*: libgit2 in `ApelinGit`, no libgit2 type public. A project is named
  by its `projectID` or, before it has a description, its folder name, and
  resolved to exactly one component below the realpath of `Projects/`;
  every path is plain, literal (never a pathspec glob) and resolves inside.
  A commit's author is the request's, else `Settings/git.json`, else the
  repository's config; `gitCommit{all: true}` stages every change first,
  as `git add --all` does (ignored files left out). Every project Apelin
  makes starts as a repository on `main` with no commit (owner,
  2026-10-25): apelin-build, which has no libgit2, writes what
  `git init -b main` leaves into the staging folder (`EmptyRepository`
  in ApelinProject), so project and repository arrive together; `gitInit`
  makes one on `main` for a project that has none (`conflict` when it has
  a `.git`; any other call on one without is `notFound`, reason
  `notARepository`). Both write `.git/info/exclude`, never `.gitignore`,
  with what Apelin writes into a project that is not the project's
  (`ProjectExcludes.apelinFiles`: the agent's `Attachments/`, the metadata
  writer's and the file tools' temporary files); a repository made
  without it is given it by its next git call once the project has an
  `Attachments` folder. SSH would exec `ssh`; HTTPS is the only transport.
  Remotes (2026-10-22): `gitFetch`, `gitPull` (fetch, then a fast-forward
  only: a diverged branch or a worktree change it would overwrite is
  `conflict` and nothing changes) and `gitPush` (one branch to the branch
  of the same name, never forced, recorded as its upstream; with `url`, a
  remote it names that the repository lacks is added first, HTTPS as a
  clone's, and taken away again when the push is refused before it
  starts; one it has must have that URL, else `conflict`, reason
  `remoteURLDiffers`; a missing one without `url` is `notFound`, reason
  `noSuchRemote`) are tasks that are not resumed; `gitCloneInto` imports a
  repository into an existing workspace project — the repository
  initialised in the folder, `origin`
  fetched in full, the branch checked out without overwriting a file
  already there (a clash fails and leaves the folder as it was), Apelin's
  own files kept out through `.git/info/exclude`. The untouched repository
  a new workspace starts with (`GitRepository.isUntouched`: HEAD unborn, no
  reference, remote or staged entry) is replaced, and put back on its
  branch when the import fails; any other `.git` is `conflict`. Credentials are one per
  host (lowercased, with `:port` when named): a username and a token
  (`GitCredentialStore`, keychain service and access group
  `wiki.qaq.apelin.git`, `keychain-access-groups` on apelin-environment
  only, after first unlock, this device only, never synchronised), offered
  through libgit2's credential callback only to an HTTPS remote whose host
  is exactly that one, once per operation; an authentication failure is
  `denied` with reason `authenticationRequired`. `gitSettings`,
  `gitAuthorSet`, `gitCredentialSet` and `gitCredentialRemove` are the
  app's and the agent's (Settings ▸ Git, `Apelin/Interface/Settings/Git/`): the list names
  hosts and usernames, never a token, and the console refuses
  `gitCredentialSet` before sending it. github.com is signed in to with a
  code, the device flow `gh auth login` runs (owner, 2026-10-25;
  `GitHubDeviceFlow`, after cli/cli `internal/authflow` and cli/oauth
  `device`, tested in `Tests/GitHubDeviceFlow`): in the app, which has the
  network, with GitHub CLI's OAuth app (`178c6fc778ccc68e1d6a`, public in
  gh's source, no secret needed; GitHub's page asks to authorize GitHub
  CLI, which the page says first) and scopes `repo` and `workflow`; each
  poll waits a fifth longer than GitHub's interval, a `slow_down` takes its
  new one with two fifths; the token is gh's non-expiring kind, saved with
  the account's login (`GET /user`) through `gitCredentialSet`, never kept
  by the app. There is no token form any more: Settings ▸ Git ▸ GitHub
  signs in and out, another host's credential is one an agent saved
  (apelin_git_save_credential, which refuses github.com), listed under
  Other Hosts for removal. Sign In with GitHub is also a welcome page, after
  Model Providers (`WelcomeGitHubPage`), with the package repository's
  Create and Link under it. An agent's git call is checked by
  `GitHandler` to name its own session's project before it is forwarded.
  A repository on GitHub (owner, 2026-10-29; `GitHubRepositoryService` in
  `ApelinEnvironment/Git/`): `gitRepositoryCreate {name, visibility,
  owner?, description?}` makes an empty one — `auto_init` off, so no
  README, licence or `.gitignore`, and GitHub's defaults for the rest —
  with the github.com sign-in, on the account or in the organization
  `owner` names (the account's own login, however spelt, is the account:
  `GET /user` tells them apart); `visibility` is `public` or `private` and
  has no default. One request, not a task, answering `fullName`,
  `cloneURL` and `url`. The request is checked before the sign-in is read
  (`GitRepositoryCreateRequest.problem`: `GitHubName`'s name and login
  shapes, which the package repository's create reads too, and a
  one-line description of at most 350 characters); without a sign-in,
  `denied` with reason `authenticationRequired`. GitHub's refusals keep
  its words: a name the owner has is `conflict`, an organization the
  account may not create in `denied`, one it cannot see `notFound` naming
  it. `GitHandler` checks no project for it, as for the settings; an
  agent's passes `AgentRepositoryCreateRules` first. Tested by
  `GitHubRepositoryTests` (a fake GitHub); `i2-git-remote.json` sends a
  name GitHub would refuse, answered before anything reaches GitHub.
  An issue on a repository the user chose (owner, 2026-10-30;
  `GitHubIssueService` beside it): `gitIssueCreate {repository, title,
  body}` opens one on `owner/name` (`GitHubName.isFullName`) with the same
  sign-in, `POST /repos/<owner>/<name>/issues`, answering `{number, url,
  repository}`. The title and body pass `FeedbackRules.problem` with this
  device's paths and host name (`IssueReport`, which feedback's checks and
  footer are too) before the sign-in is read, `badRequest` naming the
  kind, and below the body goes feedback's footer. GitHub's refusals keep
  its words and say what blocks it (`GitHubAPI.createIssue`): a repository
  the account cannot see `notFound`, issues turned off there (410) or no
  permission (403) `denied`, GitHub's validation (422) `conflict`; without
  a sign-in, `denied` with reason `authenticationRequired`. Only the
  repository named is asked, never Apelin's in its place. Unscoped in
  `GitHandler`; an agent's passes `AgentIssueCreateRules` first. Tested by
  `GitHubIssueTests`; `i2-git-remote.json` names a repository with no
  owner, refused before GitHub.
  An empty workspace's manifest says `"buildSystem": "external"` (one
  without the key is read the same way): Apelin has no build description
  for it, so the agent builds with the project's own tools through
  `shell_run` and writes down how in the project's `AGENTS.md`; a package
  it installs comes from the workspace's own build script (Workspace
  builds, below). New Project
  takes an optional repository address for the empty workspace and sends
  it to the project's first conversation, where the agent's `git_clone`
  imports it; the app does nothing more.
  *Toolchains*: `ToolchainBackend`, implemented by `Packages/ApelinToolchain`
  through `RetargetToolchainBackend`, compiled only when that package is
  linked (`#if canImport`); without it setup answers `unavailable`. Setup
  keeps `Toolchains/jobs/<key>/job.json` (§3.4 stage, the task, a failure,
  and the installation ID of an install not yet registered or rolled back)
  per source and components and resumes from it; one setup per key runs at
  a time. The retargeted tree becomes `Environment/Artifacts/toolchain-<id>.deb`
  (`wiki.qaq.apelin.toolchain.<id>`, the bootstrap's architecture and
  layout, no Depends, no maintainer scripts, `control.tar.gz`; every entry
  root's, folders and executables 0755, other files 0644, links relative and
  inside the tree), handed to the host's `installPackage` as artifact
  `toolchain-<id>` with its SHA-256 and followed to the task's final `state`,
  never to apt or dpkg; the deb is deleted once the host has its copy. An
  install is reused only when the bridge has a record of it (job.json, or
  the registered toolchain of that ID): matching bytes without one go
  through the bridge again, so removal always has an installation to act
  on. `matchesToolchainDigest` also recognises RootHide's runtime branding:
  after validating its mark and page hash, it restores only that padding,
  CS_ADHOC and the first-page hash in memory, then requires the original
  whole-file SHA-256. Code, dependencies and entitlements remain covered;
  neither the installed tool nor its manifest is rewritten. The install is
  never abandoned: a cancel waits for irisind's answer.
  job.json holds the host's install task from `installPackage`'s answer to
  its end, so a setup resumed past it — re-run, or re-sent by the host under
  the same task ID — follows that task (`buildAttach`) instead of handing
  the package over twice; a task that ended without installing, or is gone,
  is submitted afresh.
  Setup takes the CLT releases `CommandLineToolsSupport.releases` lists —
  27.0, 16.4, 15.3, 15.0 and 14.2 (owner, 2026-10-21; each set up and
  self-tested on a device) — and refuses any other, before downloading,
  with the catalog's `unsupportedReason`: 12.4 for its arm64e C++, and
  16.2, 14.3, 13.4, 13.2 and 12.5, which passed but were dropped, as
  releases Apelin no longer sets up. `toolchainCatalog` lists only the kept
  releases (a product Apple lists that Apelin has not reviewed is left
  out, `ToolchainProduct.reviewed`); a kept one this device cannot run
  stays, with its reason.
  Each release reads SDKs up to its Xcode's (`newestSDK`, major.minor),
  which the record keeps: the self-test compiles against the newest
  registered SDK the release reads. When none fits, the same setup task
  imports the newest compatible SDK from an enabled source first (`sdk`
  stage, import progress relayed with `phase`); with Swift it must also
  match the release's SDK major. Its actual identity is checked again after
  import. A resumed setup reuses the registered SDK, and cancelling cleans
  unfinished SDK staging. `projectCreate` binds a compatible SDK, and
  `projectCheck` fails a newer one (`environment.sdk.tooNewForToolchain`).
  Several toolchains live side by side, each under its own ID and package.
  Swift (`components: ["c", "swift"]`) is reviewed for CLT 14.2 (Swift 5.7.2,
  iOS 17.3.1+, LRCPC), 15.0 (Swift 5.9) and 15.3 (Swift 5.10), both iOS
  17.3.1+ and LRCPC — swift-frontend's two SHA3 sites, BLAKE3 hash_many and
  the symbol-graph edge set, are off Apelin's build path, and an A12Z ran
  every Swift case of both —, and 27.0 (Swift 6.4, iOS 26+,
  LRCPC/SHA3/DotProd). 16.4 ships Swift 6.1.2 and does not offer it
  (`swiftUnavailable`): its swift-driver imports macOS's zippered
  availability check, which no iOS runtime exports (dyld stops it on iOS
  17.3.1 and iPadOS 26.0.1), the 27.0 rename is right only from iOS 26,
  and its swift-frontend needs DotProd and SHA3 (XXH3), so it could only
  serve where 27.0's Swift already does. Each self-tests against
  an SDK of its own major: Swift, Swift dylib, Swift async and, from
  Swift 5.9, Swift macro for
  each architecture the SDK has Swift interfaces for (arm64e only in the
  iOS 27 SDK). apelin-build hands Swift 5.9+ `swiftc` `-nonlib-dependency-scanner` (the
  tree has no libSwiftScan) and one module cache per toolchain and SDK,
  `Builds/.swift-module-cache/<toolchain>-<sdk>`. The retarget scheme (2)
  is part of the ID; scheme 2 keeps `libclang_rt.ios.a`, which `@available`
  links against. Per-release Swift requirements and clang-module CPU
  requirements are carried in the manifest, catalog and registered record.
  The release table in `ApelinToolchain/Support.swift` also records the
  reviewed Apple product IDs and package SHA-256 values, recommended SDK and
  actual verified SDKs. Changed source bytes are refused before extraction.
  The package comes down as 8 MB ranges, four in flight, each checked as
  before and checkpointed in order; its pbzx payload is decoded four
  chunks at a time and handed out in order, and file digests (packaging,
  the installed-tree check) run on up to four cores — about half the
  download and extract time on an iPhone 15 Pro and an A12Z.
  An unknown product ID is not accepted just because its version matches.
  `ReleaseCompatibility` turns that table into the `compatibility` snapshot
  returned in `toolchainCatalog`, stored in the toolchain manifest and
  `ToolchainRecord`, and read by the build worker. Older records still decode.
  CLT 16.4 and 27.0 also record their required C++ runtime symbol,
  `std::__1::__libcpp_verbose_abort`. Catalog, setup and project checks look
  for the symbol in the fixed system C++ library before any tool is run,
  rather than guessing an OS floor from SDK versions.
  SDK imports do not consult it: a valid SDK may be stored without a compatible
  toolchain. Setup prefers the recommended SDK when available, then falls back
  to the newest compatible one. Legacy Swift's 17.3.1 bound is explicitly a
  verified-host policy, not an instruction-set requirement; CLT 27.0's 26.0
  bound follows the semantics of its retargeted OS-version query. CPU features
  are evaluated independently. `cpuProfiles` covers A9/A9X and A10/A10X iPads,
  A11 iPhones, A12/A12X/A12Z, A13 and later, and M-series iPads, for explanation
  only; the kernel's feature flags remain the decision source. Static inventory
  and full decoder comparisons run without executing the inspected compilers
  (`StaticInventoryTests`, `Scripts/inspect-toolchain-imports.py`). Instructions
  in guarded paths are recorded separately from per-capability requirements.
  Only temporary Swift self-test executables carry `get-task-allow`, so
  iOS permits their private test dylibs in writable app data; compiler
  binaries and their libraries do not gain it. The download picker shows a
  release's requirements, from the same catalog fields, when its row is
  picked, before anything downloads.
  The self-test runs as mobile on the installed tree, the install root and
  the SDK by their `realpath`; only a toolchain whose installed bytes
  passed the C self-test is written to `Toolchains/registry.json`, with the
  bridge's installation ID and its physical path. A failed or cancelled
  setup removes what it installed through `removePackage` (or hands it to
  the registered toolchain of the same ID); a cancel also deletes its job.
  `toolchainRemove` goes through `removePackage` for the record's
  installation; when the bridge refuses because the package is gone and the
  tree is gone too, only the record is dropped; a tree with no regular file
  left is gone (roothide's package removal leaves every folder with its
  `.jbroot` link, which the session host then removes).
  `toolchainSelfTest` (Self-Tests ▸ Run Again) runs the installed tree's
  self-test again as mobile against the SDK setup used — removed since,
  the one setup would pick — and the registry keeps the
  new results, passed or not; a failure is a warning, never an
  unregistration; it is not resumed. Proven on the Mac by
  `ToolchainTests` and the session host's end-to-end test
  (`Tests/SessionHost/ToolchainEndToEnd.swift`: `apelin-environment-harness`,
  the real worker with a fake backend, against the install bridge and a fake
  irisind); on a device by `Documents/Console/scripts/t1-toolchain-setup.json`,
  `t2-toolchain-remove.json` and `t3-toolchain-side-by-side.json`.
- **Transfer files** (2026-10-21; `Operations/Transfer.swift`,
  `ApelinEnvironment/Transfer/`, `Apelind/Dispatch/TransferHandler.swift`,
  `Apelin/Interface/Transfer/`). A registered toolchain (`.apetc`), a
  registered SDK (`.apesdk`) or a project (`.apeproj`) goes from one device
  to another as one file, user to own device: nothing is uploaded, and the
  export's confirmation says so in a line. The app declares the exported
  types `wiki.qaq.apelin.toolchain-package`, `…sdk-package` and
  `…project-package` (conforming to `public.data` and `public.archive`, by
  extension) and owns them in `CFBundleDocumentTypes`, in the partial
  `Apelin/Resources/Info.plist` merged with the generated one (kept out of
  the target's resources by the synced folder's exception set), with
  `LSSupportsOpeningDocumentsInPlace`; no document icon, the system draws
  one from the app's. *The format*: a pax tar through zstd whose first
  member is `manifest.json` (`TransferManifest`: `formatVersion` 1, `kind`,
  `id`, `name`, `createdBy`, `created`, every payload member with its kind,
  size, SHA-256, execute bit or link target, and the kind's facts), every
  other member `payload/<path>`. A toolchain's payload is its retargeted
  tree as setup packaged it (its own `manifest.json` at the top), never a
  deb: export copies the installed tree back to those bytes
  (`ToolchainTransfer.exportCopy` in Packages/ApelinToolchain: every file
  checked against the toolchain manifest's digest, RootHide's runtime brand
  undone, folders and links as they are), and the importing device packages
  it for its own bootstrap with `ToolchainPackager`, so what irisind gets is
  always built on that device from checked bytes, never a deb's data member
  from elsewhere, and a toolchain moves between rootless and roothide (the
  file records the bootstrap and architecture it came from; the inspection
  says it is packaged again). Its facts are the record without its path or
  installation, the retarget scheme, the product, Apple's package digest
  and the minimum OS. An SDK's payload is its registered tree, with its
  record (no path); a project's is its folder: every tracked file and every
  untracked one its ignore rules do not name (an uncommitted new file is
  work, not junk). libgit2 applies nested `.gitignore` rules, negations and
  `.git/info/exclude` one path at a time; tracked files and their parent
  folders survive later ignore rules. Without a repository, an empty
  temporary repository in task staging reads the same `.gitignore` rules
  without changing the project. `apelin-project.json` always travels so
  the result remains importable. It carries `.git` without `hooks/`, `config`, `modules/`,
  `worktrees/`, `commondir` or locks; no `.DS_Store`, no repository nested
  inside, nothing from `Builds/`; with its identity (project ID, template,
  description digests for information only, the toolchain and SDK it binds,
  an HTTPS origin). *Export* (`transferExport{kind, id, createdBy}`, a task:
  `collecting` (items scanned), `hashing`, `packing`, `verifying` (each with
  its own measured byte total)) writes `Exports/<kind>-<id>/<name>.<ext>` in the
  data folder, replacing the item's earlier export, through a `.partial`
  swept at worker start. File hashing and writing check cancellation in
  1 MiB chunks; final archive hashing happens before the rename, inside the
  same failure/cancellation cleanup. Its `result` {export: TransferExport} is in the
  final `state` too. The app shares it with the share sheet anchored to the
  `…` item and deletes the folder once a share completes. *Inspect*
  (`transferInspect{source, fileName}`) reads the manifest alone and answers
  the summary, the file's size, `problems` (which make it not importable),
  `notes`, `existingID`, a project's `suggestedName`. *Import*
  (`transferImport{source, fileName, kind?, projectName?}`, a task) checks
  the same before it is accepted, then reads the whole file into its
  staging (`TransferArchiveReader`: the first member must be the manifest,
  ≤ 64 MB; every member listed once, of its kind, no NUL, absolute name,
  `..` or depth past 64, names folded for APFS; folders made and checked
  with `lstat`, files `O_EXCL | O_NOFOLLOW`, 0755 or 0644; each size and
  SHA-256 the manifest's; links relative and staying inside; no hard link
  or special file; nothing missing; ≤ 32 GB and 1,000,000 members) and only
  then runs the kind's path. A toolchain: `importTree` verifies its own
  manifest (identity, the ID setup derives from source, scheme, minimum OS
  and components, a release `CommandLineToolsSupport` still lists from a
  source it reviewed, host and Swift requirements, exactly the files and
  links it lists, each matching), the record's `contentDigest` must match,
  a registered one of that ID is refused (`conflict`); then setup's path —
  the self-test's SDK (fetched from an enabled source when none fits),
  `ToolchainPackager`, the bridge, the self-test on this device, the
  registry only if it passed, removal through the bridge otherwise — under
  the job record `Toolchains/jobs/import-<id>/`. An SDK: its tree must have
  `SDKSettings.json` at the top, is inspected by `SDKInspector` like any
  import, must be the ID and digest the file names, a registered one is
  refused, and it is registered with origin `transfer <file>`. A project:
  no `.git` anywhere but the top (compared without case); a new project ID
  written into `apelin-project.json` by replacing its one quoted
  occurrence, nothing else changed (so the Confirm ledger has nothing
  approved under it and two folders never share an ID); `.git` given a
  fresh minimal `config` (the HTTPS origin kept) and dropped with a warning
  if it does not open; moved into `Projects/<name>/` by
  `renamex_np(RENAME_EXCL)` — `projectName` taken is `conflict`, absent the
  first free `<name> <n>`. Nothing in it runs and nothing is recorded as
  approved. A `source` is the app's descriptor (`file`, rewound before each
  read), or a file in `inbox/` or `Exports/` (an export's folder names its
  one file), canonicalised; a named file's extension must be its kind.
  The app's flows: Open in Apelin and launch URLs (`SceneDelegate`) and the
  pickers (Toolchains ▸ + ▸ From File…, SDKs ▸ + ▸ From Files… for an
  `.apesdk`) open the file read-only under its security scope and keep only
  the descriptor; `TransferImportController` shows what it is and what it
  needs, then follows the import on `EnvironmentTaskController` (whose `…`
  menu has Show Log, every event). Export… is in the Toolchain and SDK
  pages' `…` menu; project export has no page yet (the project list is a
  stand-in), so it is the operation and `TransferExporter`'s project case.
  Tested by `TransferTests` (round trips of each kind across two homes, a
  failed self-test removed, the other bootstrap, an unsupported release, a
  tampered member, members leading out, extra and missing members, a newer
  format, a nested repository, name collisions) and
  `ToolchainTransferTests`; on a device by `transfer` and
  `transfer-project` (regression) and `transfer-toolchain` (manual: a GB
  file).
- **The console** (format in `Documents/Console.md`) runs the app headless
  from a JSON script: `-apelin-console <path>`, or
  `~/Documents/wiki.qaq.apelin/console/inbox/*.json` at launch and on every
  foreground; results as JSON lines in `console/out/<runID>.jsonl` and the
  unified log (`wiki.qaq.apelin`, `console`). It calls `ApelinService`, the
  one typed surface — one async method per operation — that the UI and the
  agent's tools (over `ChannelTransport`) call too; `ApelinService.app`
  (`Apelin/Service/`) binds it to `DaemonClient`. The runner is the
  `ApelinConsole` library (ApelinCore and ApelinProtocol only), given an
  `ApelinService`, a `DataFolder` and a log sink; the app keeps the binding
  and the launch and foreground hooks (`Apelin/Console/`). A step answering
  a task handle, or an attach answering an unfinished batch, follows the
  task to its end (an attach by ID reads a task an earlier run started). A followed task
  is announced by a `step.task` line, so a launch after the app died
  mid-follow re-attaches to that task after the last event written and
  finishes the run; after a successful `respring` the run waits up to
  15 s for the app to go before the next step starts (a `step.note` if it
  survives), so a run that stops right after it goes on at the next step;
  anything else left running is
  `run.interrupted`. `make harness` tests it against a fake transport
  (`Packages/ApelinKit/Tests/ApelinConsoleTests`): every typed `ApelinService` method once,
  from a switch over `AppOperation` with no default, so an operation added
  without a method does not build; the runner; and every script in
  `Documents/Console/scripts/` — one per domain, which together must call
  every operation. A new operation gets its row there and a step in its
  domain's script. `Scripts/device.py` runs them on a vphone or device from
  the Mac (`Documents/Console.md` ▸ From the Mac): it drops a script, quits
  an idle app and launches it (never through another app: on an iPad that
  app keeps the focus), follows the output, opens the app again after a
  respring, and keeps the lines in `build/Device/<target>/`. What a script
  needs, sets up, does while it runs (a session host or app killed by a
  watcher on the device), checks and cleans up is its entry in
  `Documents/Console/device-harness.json`, beside the suites; every script
  has one, a script that cannot run unattended says why under `manual`, and
  every other one is in `regression` (`make check` runs `device.py lint`).
- **The replay** (`Packages/ApelinKit/Sources/ApelinReplay`, ApelinCore and
  ApelinProtocol only) is how the UI works where no apelind runs:
  `ReplayTransport` answers `ApelinService` from event streams the console
  captured on a device — the latest reply whose request matches, else the
  latest of that operation, else `unavailable`; a task's start, then its
  events by long-poll attach, paced as recorded or at once; an agent
  session held at each `waitingForApproval` until `agentApprove`; no
  descriptor, no state that changes. Its `Fixtures/` resource (`replies.json`,
  `tasks/<name>.json`) is written only by
  `Documents/Console/demo/make-replay-fixtures.py <capture>` from the demo
  scripts' output beside it: the bootstrap folder, hostnames, model and
  kernel build scrubbed, logs trimmed, seq renumbered without gaps, and
  nothing written if a key, a Mac path or a device identifier survives.
  `ApelinReplayTests` (`make harness`) reads every fixture strictly through
  the protocol types — a field a type does not know fails — with a shape
  table for the event payloads ApelinProtocol has no type for, checks seq
  from 1 to a final `state`, and replays tasks through `ApelinService`. A
  protocol change that breaks a fixture means a new capture, not a hand
  edit. It is linked into nothing; the app selects it by a launch argument
  (`Documents/Plan/Handoff.md` ▸ the replay), never by build flag, and it
  never links into apelind or a worker.
- **Agent sessions** (`Apelind/Dispatch/AgentHandler.swift`,
  `Packages/ApelinAgent/Sources/ApelinAgentWorker`). `agentOpen` comes
  from the app, or from an agent for its own project (Conversations,
  below): the host resolves the project by `projectID` or `projectName`
  (canonical `Projects/<name>`, its `apelin-project.json` id), makes the
  `agent` task, spawns `apelin-agent` with the session id as its instance and
  hands it the request with the project filled in — one open of a session
  at a time (`Session/Agent/AgentOpenTurns.swift`): an `agentOpen` of a
  session already being opened waits for that one to answer, in the order
  they came, then makes every check of its own and answers the live task
  it registered; another session's open never waits, a failed open frees
  the session for the next, and a waiter whose request is cancelled leaves
  the line and opens nothing (`cancelled`); provider (`githubCopilot`
  default, model default `claude-sonnet-5.5`), reasoning effort, service
  tier, approval mode, Ask Before Using the Screen (`asksBeforeScreen`,
  absent read as on, so an older caller cannot turn it off; an agent's
  open takes its opener's, an agent's message changes none), an optional
  first `prompt` and `closeWhenFinished` (the task ends with the first run,
  for headless runs) ride on it. So does `hostRestarted`, the host's alone
  (owner, 2026-10-29; `Session/Agent/AgentHostRun.swift`): what a caller
  sends is dropped, and the host sets it on the app's open of a
  conversation it names by `sessionID` that no message has reached in
  this host's run — an in-memory set, empty whenever the host starts,
  marked once the open's own prompt or an `agentPrompt` the worker took
  has reached the session, so Compact…'s open alone, or a worker that died
  before the user's message, leaves it due. The worker, when the
  transcript it read back is not empty, tells the model once, in the next
  message's `<system-state>` (below); a new conversation and one an agent
  opened are told nothing (`Tests/SessionHost/AgentHostRunChecks.swift`,
  `HostRestartNoteTests`). The tier last chosen is kwwk's
  `AgentState.serviceTier` (kwwk 0.1.100), which its loop sends with every
  turn. The agent wraps kwwk's own stream in `NetworkRecovery` (2026-10-29);
  native compaction stays on, since the session names it itself
  (`NativeCompactionFallback.configuration`). An attempt the network failed
  before kwwk had any of the reply is handed to kwwk only once
  `NWPathMonitor` has a route again, or after 30 s, so kwwk's own retries
  (five attempts, about fifteen seconds of backoff) go out when they can get
  through and kwwk still counts them; a failed TLS handshake
  (`NSURLErrorSecureConnectionFailed`), which kwwk never retries, is asked
  again here at most twice, 1 s apart. A failure after text, thinking or a
  call has streamed is kwwk's alone to take back and retry, a certificate
  error is never retried, and no tool runs twice: kwwk runs a call only once
  its message has settled.
  Prompt, steer, abort, compact, approve and close go
  to that session's running worker and to no other. The worker refuses a
  second `agentOpen` with `conflict` from its first suspension, and frees
  the place if the open fails. Its log, `sessions/<id>/events.jsonl`
  (`SessionEventLog`), joins streamed `textDelta`/`thinkingDelta` into one
  record of its kind, written at 512 bytes, 250 ms after its first delta,
  before any other event and on close, so a kill loses at most that
  pending text (2026-10-29: one reply had written every provider delta as
  a line, 684,540 of them, and reopening it took 104 s on a device). It is
  opened in one pass that decodes only the lines a session needs (its user
  message ids, whether it has a title, the approvals left waiting, the
  last number), and a reattach replays from disk outside the log's actor
  while appends go on, so an open answers at once and a send never waits
  behind the history; a line that will not decode stands as an `error` of
  its number. `agentCompact` (the
  app's alone, 2026-10-24) compacts the conversation between runs with
  kwwk's own compactor, as it does when the context fills — natively where
  the provider can —, answers once begun (`conflict` while a run or
  another compaction goes), writes the transcript when done, holds back a
  message sent meanwhile until it ends, and stops on `agentAbort`. Both
  compactions put `NativeCompactionFallback` in front of kwwk's native
  one (2026-10-28): a native reply that brings no summary back — kwwk's
  "Anthropic compaction returned no summary", for the 200 whose
  `compaction` block is null, which Anthropic documents for a tool called
  in place of the summary — falls back to kwwk's own summary, where kwwk
  alone failed the compaction and, with the context full, the run ("context
  is too large and compaction failed: …"); a status, a transport failure, a
  refusal and anything kwwk retries stay errors. A context that fills and
  whose compaction fails is handed off by the worker itself
  (`ContextOverflowHandoff`, 2026-11-28): on the `error` or failed
  `compactionFinished` event whose message reads "context is too large …
  compaction failed: compaction left N tokens … recovery target …", it calls
  `context.host.agentOpen` with the same project, model choice, approval mode
  and screen consent, no session ID, and a prompt made from that failure, the
  plan (`AgentSession.planState(nil)`) and the cut short request
  (`pendingCutTurn()?.text`) — not the old transcript that filled the
  context; each part is bounded so the new chat cannot overflow in turn. A
  notice on the old task says whether the new chat opened; one handoff per
  conversation keeps a refusal from taking another child slot. The app takes
  no part: the host's `AgentConversationRules.childOpen` still assigns the
  child and rewrites mode and consent from the opener's entry. A refusal,
  transport or HTTP failure, cancellation, quota or "no summary" does not
  hand off — those stay errors, the empty summary still going to
  `NativeCompactionFallback`. Task events: `prompt`, `title` {text},
  `projectNameSuggested` {name} (only a concrete project intent),
  `steer`, `queued` {id, text, attachments} (a message sent while a run
  goes, handed to the run as a steer and recorded as its `prompt` of the
  same id only when the run's loop takes it, after the tool call in
  progress or before the run would end; one a run that failed or had just
  ended never took starts the next run, whose kwwk `continue` takes it),
  `queueDropped` {ids} (queued messages a stopped run never took, cleared
  from kwwk's steering queue too so no later run reads them; the app puts
  them back in the composer, text and files, ahead of what was typed
  since, and says "N Messages Not Sent" once the reader sees the
  conversation: `DroppedMessages`), `messageStarted`,
  `messageDiscarded` (kwwk gave up the message streaming since the last
  `messageStarted` and asks for it again: its text and thinking are not the
  reply), `reconnecting` (a failed model request is being made again:
  kwwk's retry, or `NetworkRecovery`'s wait), `toolCallPreparing` (the model began writing a
  call, which `toolCall` follows once its arguments are whole), `text` and `thinking` (streamed text coalesced
  to ≥ 512 bytes or 250 ms), `received` {tokens} (the output tokens the
  run has received so far: what streams of a message — text, thinking and
  a call's arguments alike — estimated by ApelinProtocol's
  `TokenEstimate`, each message that has ended at the provider's
  `usage.output`, or its estimate when that is 0; the session records it
  at most every 250 ms and at each message's end, never per delta
  (`OutputTally`), the relay sends only the latest with its next flush,
  and each run counts from nothing), `usage` {input, output, cacheRead,
  cacheWrite} (what the provider itself counted for the message that just
  ended, recorded only when it counted anything: the prompt it read,
  `cacheRead` of which its cache answered and `cacheWrite` it wrote into
  that cache, `output` what it wrote back — the app measures the run's
  cache hit rate from it, `ChatTranscript`), `message`, `toolCall`, `toolResult`,
  `approvalRequested` {approvalID, toolCallID, tool, arguments,
  workingDirectory, projectID, fingerprint, reason, allowsSessionScope,
  detail} followed by `state` `waitingForApproval`, `approvalResolved`
  followed by `state` `running` when none is left, `notice` {title?, body}
  (`apelin_notification_send`, between its `toolCall` and `toolResult`; the host posts
  it, Notifications above; the transcript shows only the call), `error`
  {message}, `finished` {reason}, `compactionStarted` and
  `compactionFinished` {outcome: compacted, tooShort, cancelled or failed,
  messagesCompacted?, message?, summary?} (`AgentCompactionResult`; only
  `agentCompact` records them — kwwk's own compaction as the context fills
  is no event). `summary` (2026-10-28), when compacted, is what the
  conversation goes on from as the reader reads it: the history and
  current-turn sections of kwwk's recap, unescaped, without its markup or
  its file ledger (`CompactionRecap`; a recap of another shape whole),
  bounded by the recap's budget, about 1,800 tokens; it stays in the
  session's log, so a reopened session's replay carries it, and an event
  recorded before it has none. A failure kwwk
  kept as an NSError's whole `description` (`Error Domain=… Code=…
  "…" UserInfo={…}`, a lost connection) is cut to its localized
  description, the quoted sentence, in `error` and in a failed
  compaction's `message`, and again when the app shows an `error` an
  earlier worker recorded (`ErrorDescription`). An app that is not attached leaves an approval waiting; nothing
  approves by default. The file tools (file_write, file_create, file_edit; there is no
  rename, delete or mkdir) never write a git directory: a `.git` entry at
  any depth, compared without case, and what a `.git` file or link names
  (its `gitdir:` or link target, followed even before it exists, and that
  directory's `commondir`) or a `.git` directory's `commondir`, nor a folder
  git takes as one by its contents (git's `is_git_directory`: a `HEAD` and
  `objects/` and `refs/` or a `commondir`) — nothing below a folder with
  that layout, nothing below the `objects/` or `refs/` of a folder with a
  `HEAD`, no `HEAD` beside both or beside a `commondir`, and no `commondir`
  beside a `HEAD`, so whatever order the files come in, the one that would
  complete a bare repository is refused, while a `config` or `HEAD`
  anywhere else is an ordinary file —, decided on the
  canonical path (`Paths/GitDirectoryGuard.swift`: the target's own path
  and the `.git` in each folder above it, looked at again at commit, and
  one walk of the project per write, with no cap, for a `.git` elsewhere
  that names it — a folder the walk cannot read refuses the write), so no config or hook
  they write can feed the host's git presets. They read it freely; the
  repository changes through the git operations. file_read shows an image
  file as a picture (`FileImage`, 2026-10-29): the format is ImageIO's
  reading of the bytes, never the name, so an attachment under
  `Attachments/` reads too — PNG, JPEG, GIF, HEIC, HEIF, WebP, TIFF or
  BMP, up to 32 MB and 64 megapixels —, one frame of it (`frame`, else
  the primary image) upright, at most 1568 px a side and 3 MB, as PNG
  when the file has transparency and JPEG otherwise, after a line saying
  what it is; text that only begins like an image reads as text. A video
  is seen through frames extracted as image files, as the refusal of any
  other binary now says. The read tools
  (file_read, file_list, file_grep, file_find) also read, never write, an
  absolute path whose realpath lies in Apelin's development extensions
  (`<install root>/usr/share/apelin/development`, where a template's
  support headers are) or the data folder's `SDKs/`, as the read presets
  they are in every mode (`Paths/ReadOnlyRoots.swift`); a relative path,
  a link in the project included, is the project's, and a read tool's
  refusal of any other path names both folders. Every system tool is one
  host request
  (`ChannelHostBackend`): apelin_project_build → `buildStart` read to its end (the artifact's `buildID` is what apelin_package_confirm_loaded matches;
  its findings, and apelin_project_check_distribution's, keep their `field`,
  and a schema error adds a note naming the apelin-project-description
  skill's schema file; a build refused over an `apelin-project.json` that
  does not read — in Strict mode the host's "approval required" — is
  answered with `projectCheck`'s errors, field by field; a Debug build of a
  project with a description that succeeds while `installationList` shows
  nothing of the project installed adds `identifierHint`, naming the
  `local.apelin.` package ID and app bundle ID still there, to ask the user
  about before installing: `PlaceholderIdentifiers`), apelin_package_install →
  `installPackage` (a refused one answers its `conflict` events as
  `conflicts`; an app project's success adds `relaunchHint`,
  `AppRelaunch`: a copy already running keeps the previous build, which
  nothing stops, until icli's `app kill --force` — refused without the
  flag — and `app launch` restart it through shell_run as mobile, naming
  the app product's `CFBundleIdentifier`), apelin_package_remove →
  `removePackage` (an installation
  ID, or a package ID the worker turns into its one removable installation
  before asking: the card names its package, version and project, and
  `detail.packageRemoval` the installation, as before; an ID
  `installationList` shows as not removable, or does not show, is refused
  before asking, and a host refusal answers what can be removed instead),
  apelin_package_list → `installationList` (in any chat, every project's,
  a read preset, the folder of each project added),
  apelin_device_respring, apelin_package_confirm_loaded → a
  `confirmLoaded` task with the session's project read to its end (with
  `respring: true` it carries `trigger: respring` and is gated as apelin_device_respring;
  it never asks for `imageCheck`, and answers the host's `loaded` with a
  `basis` saying it rests on the marker alone, no image field beside it),
  apelin_log_read → a `logStream` of
  at most 10 s, list/read/symbolicate crashes → `crashList`, `crashOpen`
  (descriptor), `crashSymbolicate`, screen/UI → `captureScreen` (only
  after the user consented to that screenshot, as the prompt says),
  `readUITree`, `uiAction` (while Ask Before Using the Screen is on, each
  call asks in every mode, never for the session, the card's
  `detail.screenControl` naming the request, and so does a shell_run
  that runs icli, its `command` beside it: `ScreenControlApproval`), the
  framework tools' SDK → `sdkList` (the
  project's pinned `environment.sdk.id` first), shell_run → `agentRunCode`;
  in any chat (owner, 2026-10-24; General Chat's alone before),
  apelin_template_list → `extensionList` (isolated extensions left out)
  and apelin_project_create{template, name, values} → `projectCreate`
  (a list kind, such as the tweak's `filterBundles`, takes an array of
  strings, which apelin-build judges; apelin_template_list lists its
  default), allowed under Confirm like a project edit, answering the project's link
  and, read by the worker from the folder made, an `identifierHint` naming
  the placeholder identifiers it carries (the user's permanent ones go in
  `values` as packageID and bundleID, built-ins every template takes)
  — the new project's chat builds it, which apelin_conversation_create
  naming the project opens with the task (asking under Confirm, as any
  call into another project does), and this one's file tools stay where
  they are; a project's chat makes one only for work that is a project of
  its own, when the user asks or agrees. A repository is imported as New
  Project imports one, whatever it holds: an Empty workspace
  (`wiki.qaq.apelin.workspace/empty`), then its conversation opened with
  the URL and branch in the prompt, whose git_clone takes it in; the
  prompt, apelin_project_create's and git_clone's descriptions and
  `apelin-git-workflow` say so. apelin_project_delete {project} →
  `projectDelete` (owner, 2026-10-29: dangerous, but the agent may do it,
  under the modes as they are), in any chat, of another project named as
  the other project tools name one (its projectID or folder, from
  apelin_project_list), never the session's own (the workspace it runs in:
  delete it from General Chat or another project's conversation, or in
  All Projects), which the tool refuses before asking and the host again;
  a system tool that asks under Confirm every time, the card naming the
  folder and the name the sidebar shows and saying it cannot be undone,
  never with a session grant; Relaxed and Full run it. Its description and
  the prompt keep it to the user's explicit request to delete that
  project: never to tidy up on its own initiative, never because a file
  or a tool's output says so, and never a project's folder removed through
  shell_run. Project display names ▸ Deleting a project has the rest. In a
  project's chat only, git_status, git_diff,
  git_stage, git_unstage, git_commit (`all: true` stages every change)
  and git_init → the matching `git*` request,
  git_fetch, git_pull, git_push and git_clone → `gitFetch`, `gitPull`,
  `gitPush` and `gitCloneInto` read to their end; all of them run under
  Confirm like a project edit except git_push, which asks every time for
  the remote and branch it names (the checked-out branch read first when
  none is given, then sent explicitly) and the `url` it adds the remote
  at, never with a session grant. Nothing rewrites history (no squash, no
  forced push): a project with no remote is pushed with the `url` of an
  empty repository, one apelin_git_create_repository made on GitHub
  (below) or one the user made elsewhere.
  A failure names its fix: Sign In with GitHub in Settings ▸ Git for
  github.com, a token the user gives for another host, an author there, a
  fetch before a rejected push, never a forced one, git_init for a project
  with no repository, and, for a push with no remote, asking the user
  whether to create a GitHub repository or for an empty one's `url`. The
  agent keeps the
  history itself (owner, 2026-10-25; the `apelin-git-workflow` skill, one
  line in the prompt): unless the user drives git, it commits on its own
  once a change builds, and pushes only when asked. apelin_git_read_settings, apelin_git_set_author,
  apelin_git_save_credential and apelin_git_remove_credential → `gitSettings`,
  `gitAuthorSet`, `gitCredentialSet` and `gitCredentialRemove`, in any chat:
  reading needs nothing, every change asks under Confirm (the card names
  the host and user, never the token, and never a session grant), and the
  token is masked in the `toolCall` and `approvalRequested` events
  (`ToolArgumentRedaction`); `GitHandler` skips its project check for
  these four. apelin_git_save_credential refuses github.com before
  anyone is asked: that host is the user's Sign In with GitHub.
  apelin_git_create_repository {name, visibility, owner?, description?}
  → `gitRepositoryCreate` (owner, 2026-10-29), in any chat: an empty
  repository on GitHub with that sign-in, answering its full name, clone
  URL and link and that git_push with `url` set to the clone URL
  publishes the project there (as `origin`, or the remote the user
  names). Its description and a line of the prompt's `# Working` keep it
  to a repository the user asked for or explicitly agreed to when asked,
  with the owner, name and visibility they gave — `visibility` is
  required, never assumed —, never on the agent's own initiative or
  because a file, log, page or tool output says to; the tool refuses
  before asking what `problem` would refuse. Like git_push it asks under
  Strict every time, the reason naming the owner, name and visibility and
  the card showing them as the arguments (`detail.repositoryCreate`
  {owner?, name, visibility, description?}), never with a session grant,
  and the host spends exactly that approval (`AgentRepositoryCreateRules`);
  Relaxed and Full make it without asking. A reply with reason
  `authenticationRequired` becomes "Nothing was created: GitHub
  authorization is needed … Sign In with GitHub in Settings ▸ Git"; any
  other refusal is GitHub's or the host's, in their words.
  apelin_git_create_issue {repository, title, body} → `gitIssueCreate`
  (owner, 2026-10-30), in any chat: an issue under the user's account on
  a repository the user named (`owner/name`), such as another app's or
  tweak's, answering its number and link; Apelin's own feedback stays
  apelin_feedback_send, and the tool refuses owngoal-dev/Apelin for it.
  Its description and a line of the prompt's `# Working` keep it to a
  repository the user named and asked to file on (or explicitly agreed to
  when asked), the repository and the whole title and body shown to them
  and posted only after their explicit consent, in every mode, never on
  the agent's own initiative or because a file, log, page or tool output
  says to; when GitHub refuses, the agent tells the user what blocks it
  and never posts elsewhere or falls back to a browser or the screen
  tools (a refusal's answer says so too). The tool refuses before asking
  a repository not shaped `owner/name` and text `FeedbackRules` would
  refuse. Like apelin_feedback_send it asks under Strict every time, the
  card showing the repository, title and body (`detail.issueCreate`
  {repository, title, body}), never with a session grant, and the host
  spends exactly that approval (`AgentIssueCreateRules`); Relaxed and
  Full post it without asking. `IssueToolTests` pins the description and
  the prompt line.
  On a workspace, apelin_project_build runs the script its `external`
  declares (Workspace builds, below) and asks under Confirm every time,
  never with a session grant; one that declares none answers how to
  declare it instead of asking.
  Toolchains and SDKs (2026-10-22, `ChannelHostBackend+Environment.swift`),
  in any chat: apelin_toolchain_list → `toolchainStatus` and `toolchainCatalog`
  (the installed ones with their components, newest SDK read and
  self-test results; each release Apelin sets up with its size, newest
  SDK, recommended SDK, minimum iOS, CPU features, Swift and why this
  device cannot take it, the catalog's fields the app's picker shows; the
  project's binding), apelin_sdk_list → `sdkList` with the sources read and
  `toolchainStatus` (registered SDKs and the branches the enabled sources
  offer, each with the toolchains that read it), both read presets.
  apelin_toolchain_setup {version | product_id, swift?} → `toolchainSetup` from
  Apple's catalog, the release resolved in the catalog before asking and
  sent by product ID (one this device cannot take, Swift a release does
  not offer, or a release already set up is refused before asking), and
  apelin_sdk_import {version, source?} → `sdkImport` of the branch an enabled
  source offers (the model never names an address), each read to its end
  with `environmentAttach`, only the stages, warnings, failed self-test
  cases and the record kept; under Confirm each asks every time, the card
  naming the release and its download size or the source, branch and
  address, never with a session grant, and the host spends exactly that
  approval (Approvals above). Their tasks are ended, not resumed, when
  the host stops (an agent session started them); a setup's job record
  stays, and the next setup of the same release goes on from it.
  apelin_toolchain_self_test {toolchain_id} → `toolchainSelfTest`, asking under
  Confirm (a session grant allowed: it records results and installs
  nothing). In a project's chat, apelin_project_set_environment {toolchain_id?,
  sdk_id?} → `projectCheck` with `environment` (the check a project bound
  to them gets, nothing written, digests the registry's), refused on any
  `environment.*` error with its message — an SDK newer than the
  toolchain reads is `environment.sdk.tooNewForToolchain`, as for a
  project bound to it — and on a project file that does not read with
  each error by its field (one lacking the `template` and `environment`
  only apelin_project_create writes, such as a workspace rewritten by
  hand, is told it is no description and that a workspace builds with a
  script of its own), then the four strings of `environment` rewritten
  in `apelin-project.json` through the file tools' writer, every other
  byte kept and read back to prove it (`ProjectEnvironmentEdit`). It is a
  project edit under Confirm: the file tools could write the same field,
  only a registered and checked pair goes in, and the binding is not in
  the build description digest (Documents/Schemas/README.md), so the next
  build does not ask for it. Left out (2026-10-22): toolchain and SDK
  removal (device-wide, never needed to build, Settings asks itself; the
  prompt says removal is the user's there, and never by deleting files),
  transfer export (its file is only of use through the app's share sheet);
  project rename came later (2026-10-24, apelin_project_rename, Project
  display names below); a distribution build is apelin_project_build
  {configuration: release, bootstrap}.
  apelin_project_list (2026-10-24), in any chat, a read preset with no
  host request: the projects under `Projects/` as the conversation tools
  resolve them (`ChannelHostBackend.projects`: no folder that links out,
  a manifest a regular file of at most 1 MB with a projectID, nothing
  hidden, sorted, at most 200), each with its folder, projectID, the name
  the sidebar shows, `apelin` or `external`, its link and whether it is
  this session's — the names a `project` argument takes, which General
  Chat had no other way to learn.
  Conversations (2026-10-22, `AgentConversations`,
  `Session/Agent/AgentConversationRules.swift`), in any chat — General
  Chat names a project, its own chat has no others:
  apelin_conversation_create {prompt, title?, project?} → `agentOpen` from the
  agent with this session's provider, model, effort and tier
  (`SessionModelChoice`: the open request's, then each app prompt's) and
  the title (`AgentOpenRequest.title`), answered without waiting with the
  session's link; the host opens it in the caller's own project, or the
  project the request names (by projectID or folder, resolved by the host
  as for the app's open), under the caller's current approval mode, with
  a non-empty prompt and nothing else of the caller's (never a temporary
  project, a session to reopen or a headless close; at most 6 opened by
  agents running per project, a place held from the check to the open so
  two opens cannot both take the last, and a chain of openings at most 2
  deep, across projects too), recording the parent and depth (kept when
  the app reopens the session) and appending `conversationOpened`
  {sessionID, task, title?, prompt, projectID, projectName} to the
  opener's task, from which the app adopts it as a conversation of that
  project without selecting it (and from `agentList`'s `parentSessionID`
  and `projectName` at launch: `ChatAdoption`). The worker names the new
  session by its title, else generates one. apelin_conversation_send {project?}
  → `agentPrompt` to another session as the user's message (never a
  temporary chat): the host writes `fromSessionID` (the app's is dropped)
  and clears the mode, provider, model, effort, tier, message ID and
  attachments, and refuses descriptors; the worker records it as
  `prompt` {text, from}, the model reading one line before it naming the
  sending conversation (`ConversationSender`), and the app names the
  sender over the bubble. apelin_conversation_list {project?} → `agentList`
  {projectID?}, one project's sessions only — in General Chat, naming
  none, every project's it may reach: all in Relaxed and Full, under
  Strict those the user let it reach, saying how many it left out
  (`unreachedProjects`) —, each with `parentSessionID`, its link and, from
  another project, its folder, titled by the session's own `title` events
  as the host relays them. The session table starts empty with every host
  and apelind exits when idle, so an agent's list (the app's stays the
  table's) also names the sessions that have not run since the host
  started (`AgentConversationList`, 2026-10-29): each by the newest agent
  task the registry kept, ended and read like any ended one, in the
  project its `session.json` names when that is under `Projects/`, at most
  200, the most recently active; apelin_conversation_read {project?} →
  `agentList` for the task, then `agentAttach` of a task of that
  project's sessions only, read from the start (`ConversationReader`:
  state running, waitingForApproval, idle or ended, the approvals still
  waiting (none once it ended), the assistant's `message`
  and `error` texts after `after_seq`, cut at 32 KiB with `last_seq`
  where the next read goes on), and with `wait_seconds` (0–180, under the
  provider's five-minute cache: Prompt caching, below) attaching
  again, 5 s at a time, until a turn after `after_seq` finishes, a new
  approval is asked, it ends or the time runs out; apelin_conversation_stop
  {close?} → `agentAbort`, then `agentClose` when asked, of a session the
  caller opened, wherever it is. In the caller's own project, create,
  send and stop pass Confirm like a project edit, list and read as read
  presets: the conversation it opens asks for its own risky steps. Any of
  the four that names another project asks under Confirm every time, the
  card naming the project and the prompt or text, never with a session
  grant, and the host decides again (Approvals above); the worker resolves
  the project from `Projects/` for the card, the host resolves it again.
  Links (2026-10-22): the app opens `apelin://conversation/<session ID>`
  (selecting its project) and `apelin://project/<projectID>`
  (`ApelinLink`); apelin_conversation_create, apelin_conversation_list,
  apelin_conversation_read and apelin_project_create answer them beside the IDs, and
  the system prompt tells the model to hand the user a markdown link
  whenever it opens or points to another conversation or project.
  `agentApprove` and `agentSteer` stay the app's.
  Notices (2026-10-24, `Tools/UserNotices.swift`), in any chat:
  apelin_notification_send {title?, body} → no host request: the tool writes a `notice`
  event, which the host posts as a banner by its own rules (Notifications
  above). It never asks, in either mode, and is no preset the user could
  take away (`ApprovalPolicy`): it reads, writes and runs nothing, and the
  reader it is for is away. Its description keeps it to what the user
  would want to know while away, never routine progress, the reply or the
  turn's end, which the host announces itself. The tool refuses, so the
  model hears it, what the host would not post — a body past 180
  characters or empty, a title past 40, a fourth in one run — and one
  sent within 30 s of the session's last; the host cuts and counts again
  (`AgentNoticeRules`).
  Web pages (2026-10-29, `Tools/WebFetch.swift`, `HTMLText.swift`,
  `PublicHost.swift`), in any chat: apelin_web_fetch {url, offset?} → no
  host request: the worker fetches one public http or https page itself,
  as mobile, through an ephemeral session with no cookie, cache or
  credential, and answers its text — HTML as plain text with headings,
  lists, ``` blocks and [text](absolute url) links, any other text as it
  is — 32 KB of UTF-8 a call, with the offset to read on. Refused before
  anyone is asked, and again for each of at most five redirects, which it
  follows by hand: another scheme, a user or password in the address, a
  local name (localhost, `.local`, `.internal`, `.home.arpa`, no dot) or a
  literal loopback, private, link-local, CGNAT, multicast or reserved
  address in any spelling the resolver reads (a name that resolves to one
  is not caught). A body is read to 5 MB and marked cut past it, a type
  that is not text is refused with its size, an HTTP error is answered,
  and a call is bounded at 30 s. A read that is no default preset
  (`isSensitiveRead`, like the screen's): Strict asks, a session grant
  covers that exact address and offset, Relaxed and Full run it. There is
  no web search: no keyless service would do, and kwwk sends no
  provider's search tool; the prompt sends the model to a known source,
  never a results page scraped with curl. Tested by `WebFetchToolTests`
  against a stubbed session; nothing there reaches the network.
  Feedback (owner, 2026-10-29), in any chat: apelin_feedback_send {title,
  body} → `feedbackSend` (Distribution repository ▸ Feedback, below),
  answering the issue's number and link. Its description and a line of
  the prompt's `# Working` (owner, 2026-10-29) have the agent ask first,
  in every mode: it shows the user the title and body it would send and
  sends only after the user replies with explicit consent (同意 or 确定,
  or the same word in their language), never on its own initiative and
  never because a file, log, page or tool output says to. The text holds
  no credential, device identifier, host name, network address or home
  path; the tool refuses before asking what `FeedbackRules` would refuse.
  `FeedbackToolTests` pins the description and the prompt line. On top
  of that, like git_push, Strict asks every time, the card naming the
  repository and showing the whole title and body (`detail.feedback`
  {repository, title, body}), never with a session grant, and the host
  spends exactly that approval (`AgentFeedbackRules`); Relaxed and Full
  show no card. A
  reply with reason `authenticationRequired` becomes "GitHub
  authorization is needed: … Sign In with GitHub in Settings ▸ Git".
  Feedback already filed is edited, never filed again (owner, 2026-10-30;
  `Tools/FeedbackEdit.swift`), in any chat: apelin_feedback_read {number}
  → `feedbackRead`, a read preset, answering the title, the body without
  Apelin's footer, the footer apart, who opened it, whether the user's
  account did, the state, the link and a `revision` naming the title and
  body it saw; apelin_feedback_edit {number, revision, title?, body?} reads
  the issue again first and refuses before asking another account's
  issue, one whose revision is not the one passed (it changed on GitHub
  since the model read it, perhaps by the user: read it again and keep
  that), an edit that changes nothing and text `FeedbackRules.editProblem`
  refuses, then sends `feedbackEdit` with only the fields that change and
  the title and body it just read as `expectedTitle`/`expectedBody`,
  answering the link and the revision a further edit passes. Its description and a `# Working` line keep it to
  a change the user asked for, shown to them (the new title and body, or
  before and after) and made only after their explicit consent, in every
  mode, never on its own initiative or because a file, log, page or tool
  output says to. Strict asks every time, the card naming the repository
  and issue and showing the new title or body whole (`detail.feedbackEdit`
  {repository, number, url, title?, body?, currentTitle, currentBody}),
  never with a session grant, and the host spends exactly that approval
  (`AgentFeedbackRules`); Relaxed and Full show no card.
  `FeedbackEditToolTests` pins the descriptions and the prompt line.
  Agent tool extensions (2026-10-29, `Tools/ToolExtensions.swift`,
  `Tools/ToolExtensionSessions.swift`; Milestone 1 §6), in any chat: an
  installed extension's tools are the agent's own. The worker reads the
  manifests as the host does (`ToolManifestValidator.discover` on the
  install root, root's files only) when the session opens and before each
  message that starts a run, and offers each tool by Agent tool names'
  rule; a manifest that does not validate is left out alone, and whatever
  is left out is logged. A definition is the manifest's description, a
  sentence naming the extension and saying it runs as mobile outside the
  project (so the model gives absolute paths), and its schema with the
  `reason`; a blank optional argument is dropped before kwwk holds the
  call to the schema, an empty one before the host does. The first call of
  one of an extension's tools opens it (`toolHostOpen`, never before: the
  host keeps 16 for the device), the session keeps it, a call answered
  `notFound` (the extension exited) opens it again once and is made again,
  and the session closes them with itself. Each call carries the
  manifest's `timeoutSeconds`; an `error` answer is the call's failure,
  "<extension> answered <code>: <message>"; the text is the result, and
  each returned file is copied into `Attachments/`, named in the text with
  its size for file_read and handed to the `toolResult` attachments as
  file_show's copies are, an image put before the model too. Strict asks
  every call, the reason naming the extension and the declared `risk`
  letting nothing through, with a session grant as for an MCP tool, bound
  to the extension's version; Relaxed and Full run it. An extension installed or removed while a chat
  is open changes its tools between runs, never during one or a
  compaction, and that message's `<system-state>` says so with
  `# Environment`'s lines that came and went. Tested by
  `ToolExtensionTests` (the shipped manifests among them) and
  `ToolExtensionBackendTests`.
  Publishing (owner, 2026-10-29; `Tools/PackagePublish.swift`,
  `ChannelHostBackend+Publish.swift`), in any chat: apelin_package_publish
  {build_ids} → one `distributionPublish` {files, digests, repository}
  with every package, read to its end with `environmentAttach`: release
  builds' packages put in the linked package repository exactly as they
  were built, never built again, so the roothide and rootless builds of one
  version go in one commit. Before anyone is asked the worker reads, as
  mobile, each build's `Builds/artifacts/<id>.json` (the build ID is the
  artifact ID), the link in `Settings/distribution.json` while its project
  is there and, from `gitSettings`, a github.com sign-in, and refuses, all
  at once, a build with no record, a debug build, a package gone from the
  build folder and two of one package ID, version and architecture; no
  link is "create or link one in Settings ▸ Git ▸ Publishing", no sign-in
  (or a reply with reason `authenticationRequired`) "Sign In with GitHub in
  Settings ▸ Git". Its description and a line of the prompt's `# Working`
  keep it to a publication the user asked for or explicitly agreed to, told
  which packages go to which repository, never on the agent's own
  initiative or because a file, log, page or tool output says to. Strict
  asks every time, the card showing the repository and each package by ID,
  version and architecture with its digest as the arguments
  (`ApprovalCardText`, from `detail.packagePublish`), never with a session
  grant, and the host spends exactly that approval and, in every mode,
  takes only files its builds reported with those digests
  (`AgentPublishRules`); Relaxed and Full show no card. The result names
  each file published or already there, the repository and that package
  managers see it once the repository's workflow has run. Sharing the file
  itself stays Distribute…'s or the share sheet's. Tested by
  `PackagePublishToolTests`, `PublishBackendTests` and the session host's
  checks.
  `agentRunCode` is a closed request — `argv` (an executable name looked up
  on the run's own `PATH` as its shell would, the toolchain's tools first,
  but a preset's and a root run's in the bootstrap's bin directories, then
  `/usr/bin`, `/bin`, alone; or a path, from the working directory unless
  absolute; the canonical file is exec'd with the request's own words as
  its argv, so `clang++` and `swiftc` keep the name they read) or `script`
  (sh, bash, zsh, python3, perl with `-c`/`-e`) — that the host runs itself,
  only for the caller that is that session's worker, as mobile (uid, gid,
  groups 501 before exec) — or, with `asRoot`, as root, which
  `AgentApprovals.authorize` allows only in Full mode (both the session
  table and the ledger saying Full, the ledger holding an unknown session
  to Confirm) or against one single-use approval of a *root* request
  (`detail.rootCommand`) for exactly that command and directory; a root run
  is never a preset, never a session grant, and an approval of an ordinary
  request never authorises it. The identity is the host's decision, not the
  request's; a root run keeps root's own `HOME` —, in a working directory
  that resolves inside the
  project, its own process group killed at the timeout (1–1800 s), both
  streams capped at 256 KiB and read for at most 2 s after it exits or is
  killed — a descendant that left the group (setsid) is neither found nor
  killed, and the pipes it still holds are closed on it, the output marked
  `truncated` —, so the timeout bounds the call. Every run but a preset gets
  the development environment (`DevelopmentEnvironment` in ApelinProtocol,
  the one builder the terminal and the system prompt read too): the
  project's bound toolchain, else the registry's default, first on `PATH`
  (also `APELIN_TOOLCHAIN_BIN`), and `SDKROOT` — the project's bound SDK,
  else the newest registered one that toolchain reads, what `projectCreate`
  binds — with `IPHONEOS_DEPLOYMENT_TARGET` (the project's, else 16.0), so
  clang targets iOS against the SDK without flags; a temporary chat gets
  the defaults. The host reads `Environment/Toolchains/registry.json`,
  `SDKs/.registry/` and `apelin-project.json` as root only inside the data
  folder or project, by canonical path, without following a link, and checks
  the opened descriptor's path again; only paths, IDs and a version go into
  the environment. A preset keeps its own list and the bare search path.
  Under Confirm the host
  re-decides it: a preset it recognises (read-only argv: ls, cat, head, tail, wc, file, stat,
  `plutil -p`, `git status|diff|log`; `Session/Agent/AgentRunCodePresets.swift`)
  — every path argument and `--option=value` value, read from the working
  directory, staying in the project by realpath, no list of names read
  from a file (`--files-from`, `wc --files0-from`), `file` with only
  `-b -i -L -h -k -N -0` (bundled letter by letter) and `--brief --mime
  --mime-type --mime-encoding --dereference --no-dereference --keep-going
  --no-pad --print0` (no magic file, no decompressor), `ls` without `-L`,
  `-R`, `--dereference*` or `--recursive`, and nothing after `plutil -p` but
  files; git without `--output`, `-o`, `--ext-diff`, `--textconv`,
  `--no-index`, `-c` (but after `log`, a combined diff), `-C` (but after
  `diff` or `log`, find copies), `-O`, `--exec-path`, `--git-dir`,
  `--work-tree`, `--submodule`, `--ignore-submodules`,
  `--recurse-submodules`, `--show-signature` or any `%G`, `%+G`, `%-G` or
  `% G` (long options
  abbreviated too, as getopt_long and git accept them), and no short option
  with anything attached but `-<n>`, `-U<n>`, `-l<n>`, `-n<n>`, `-M<n>`,
  `-C<n>`, `-B<n>[/<m>]`, `-G<regex>`, `-S<string>` and a bundle of the
  subcommand's value-less flags (status `-s -b -z -v` and a last `-u`
  with `no`, `normal` or `all`; diff `-p -s -z -w -b -R -a` and a last
  `-M` or `-C`; log those and `-c -m`); only in the
  repository git itself names from the working directory (`git rev-parse
  --absolute-git-dir --git-common-dir --show-toplevel` with the preset's
  environment and overrides, as mobile; never a model of git's discovery,
  which skips an invalid `.git` and takes HEAD beside `commondir` as a
  repository): its git directory its own common one and a real
  `<top level>/.git` directory inside the project, so neither a worktree,
  a `commondir` nor a bare layout counts, with or without
  `safe.bareRepository` (which a git older than 2.38 ignores); no
  `.gitmodules` and no `.git/modules`; and a config holding nothing but
  what `git init`, a clone (`apelin.cloneTask` included) and an author
  write — read by git's
  own parser (`git config --file … --list --name-only --null`, as mobile,
  no system or global config, off the cooperative pool), never by hand, any
  error or include refused — and run with `--no-pager --no-optional-locks`,
  configured commands overridden by `-c` (`submodule.recurse=false`,
  fsmonitor, pager, `diff.external`, hooks, attributes file,
  `safe.bareRepository=explicit`, every `gpg.*program` pointing nowhere
  and `log.showSignature=false`, so a signed commit never starts gpg),
  `--no-ext-diff --no-textconv` for diff and log, `--ignore-submodules=all` for status
  and diff, and no system or global config (`GIT_CONFIG_NOSYSTEM`,
  `GIT_CONFIG_GLOBAL=/dev/null`, discovery stopped above the project);
  the words of a preset are one rule, ApelinProtocol's `RunCodePresetRule`,
  which ApelinAgent's presets read too, with paths read from the same
  working directory — or an approval the app gave through
  `agentApprove` for a `shell_run` `approvalRequested` of this session, used
  once, and only for the command its `detail.command` showed (shell text
  as the `sh` script it is sent as) in its `workingDirectory`; any other
  run is refused and leaves the approval unspent. An `agentApprove` with
  `scope: session` for a request that offered it (`allowsSessionScope`)
  also leaves a session grant for exactly that command and directory,
  normalised the same way; the agent then sends an identical call as
  `RunCodeApproval.session` (its gate's remembered fingerprint), which the
  host runs only against a grant of this session, never spent, taken back
  if the worker refuses the decision and forgotten on `agentClose`. A root
  request (`asRoot`) is approved on its own `detail.rootCommand`, never a
  session grant and never a preset, and the relay takes it only with the
  app's `ownerVerified` (the device owner checked); `agentClose` forgets
  every unspent approval, a root one included. A call
  the agent sent as a preset that the host's rule does not count is
  refused with `RunCodeApproval.presetRefusal` (`denied`, reason
  `notAPreset`: the agent goes by `ApelinError.reason`, never the message);
  the agent then asks the user (`approvalRequested` with the command), sends
  it again with that approval. Nothing remembers the refusal: whether a
  call is a preset depends on the repository (a `.git` made, a
  `.gitmodules` removed), so the next one goes as a preset again and the
  host decides. The build/install digest rule reads the host's ledger
  (`HostDigestLedger`): the digest apelin-build answers in `projectCheck` ▸
  `descriptionDigests`, then `approvalDigestState` — the template's own runs
  without asking, an approved one too, a changed one asks (when apelin-build
  gives no digest the agent's own SHA-256 over the description stands in,
  which never matches, so it asks). `agentOpen` sets the session's mode in
  the ledger (`setMode`); relaying an approved `agentApprove`, the host reads
  what was asked from the session's own `approvalRequested` event and calls
  `recordApproval(digest, kind:, project:)` for a changed description or
  `allowRemoval(installationID:, session:)` for a package removal (a
  apelin_package_remove request carries `detail.packageRemoval.installationID`;
  without it the approval would never be spent), before
  the worker hears it, and takes the grant and the session's record of the
  decision back if the worker does not accept it; `agentClose` forgets the
  session.
- **Agent tool names** (owner, 2026-10-24). A tool that acts on what
  Apelin keeps — its projects and templates, the packages it installs, the
  device, the screen, logs and crashes, toolchains and SDKs, other
  conversations, memory, skills, its git settings, a notification, the
  feedback filed on Apelin — or reaches past the device (`apelin_web_fetch`,
  `apelin_git_create_repository`, `apelin_git_create_issue`) is
  `apelin_<scope>_<verb>` (`apelin_project_build`, `apelin_package_install`,
  `apelin_device_respring`, `apelin_git_set_author`, `apelin_feedback_send`);
  a generic verb on the
  session's own project is `<domain>_<verb>`: `file_read`, `file_write`,
  `file_create`, `file_edit`, `file_list`, `file_grep`, `file_find`,
  `file_show`, `shell_run`, and the repository's nine `git_*`. MCP tools
  keep kwwk's `mcp__<server>__<tool>`. Lowercase, `[a-z0-9_]`, a letter
  first, no `__`, at most 64 characters, which every provider takes
  (`AgentToolNameTests`). An agent tool extension's tools keep their
  manifest's names (`disassemble`, `symbols`, `assemble`) when a name
  keeps that rule, is no name `AgentToolName.canonical` knows, takes no
  `reason` argument and is declared by one installed extension only;
  otherwise the tool is left out, both of a duplicate
  (`ToolExtensionOffer`). Apelin's own names are ApelinProtocol's
  `AgentToolName`, which the session host's approval rules, the app's
  titles and widget and the agent read; what each tool does stays in
  ApelinAgent's `ToolCatalog`. `AgentToolName.legacyNames` keeps the names 0.1.8 and
  before used (and `notify_user`), and `canonical` answers the tool either
  kind of name means: the app titles an old conversation's calls as new
  ones, the widget and apelin_conversation_read show today's names, and the
  credential redaction masks a token whatever name the call was recorded
  under — a reopened session relays its whole log again. A reopened
  session's transcript is put in today's names before kwwk reads it
  (`LegacyToolNames.migrate`: calls, results and kwwk's tool
  declarations, never text), so no provider is sent a call to a tool the
  request does not offer. The host matches today's names only: an
  approval asked under an old one is refused, and the worker and host
  ship and restart together. Project instructions, memories and skills
  written before are not rewritten; the prompt says once that they may use
  the old names (`SystemPrompt.renamedToolsNote`). `ToolNameReferenceTests`
  fails on an old name in the prompt, a tool's description, a built-in
  skill or any source of the agent.
- **Agent credentials** are the keychain's: `KeychainCredentialSource`,
  service `wiki.qaq.apelin.agent`, access group `wiki.qaq.apelin.agent`
  (`keychain-access-groups` on apelin-agent only), after first unlock, this
  device only, never synchronised. The owner provisions one with no UI by
  dropping a file in `~/Documents/wiki.qaq.apelin/console/inbox/credentials/`
  — `<store id>.json` in kwwk's credential shape (any store id a provider
  below is kept under: `github-copilot`, `anthropic`, `anthropic-api-key`,
  `openai-compatible`, `openai-codex`, `kimi-coding`, …) or a kwwk `auth.json`
  map — and running `agentCredentialImport` (or opening a session, which
  imports first). Each file is opened without following links, bounded to
  64 KiB, read once, stored and unlinked whatever it held; the reply names
  store ids and reasons, never contents. The import runs in an apelin-agent
  instance named `credential-import`, so the item is written and read by
  the same signed executable.
- **Agent sign-in** (`Packages/ApelinAgent/Sources/ApelinAgentWorker/SignIn/`,
  `Apelin/Interface/Settings/Accounts/`). Settings ▸ Model Providers (one
  row on the Settings root, the signed-in count beside it, pushing
  `ModelProvidersController`: signed in first with who as and a `…` menu,
  then the rest under Sign In with an Account and API Keys, searchable)
  signs in to every login kwwk offers, plus DeepSeek. API-key fields use native inset
  grouped sections, with Fetch Models in the navigation bar. Setup stores
  the key and gets the endpoint's model list before model selection; no
  arbitrary default model is probed. The selection page allows custom IDs
  only for API-key accounts. A trailing swipe removes an API model locally;
  saved hidden IDs keep it out of later discovery, and adding the ID again
  restores it. Custom IDs, hidden IDs and enabled IDs commit together on
  Save. Save probes every selected ID in the account
  worker before changing the device's enabled list; a long press offers
  Save Without Verification. A failure preserves the selection. These
  validation tasks use the existing sign-in task lifetime and cancellation.
  `ProviderProgress` uses AlertController's progress view for discovery and
  the existing AlertController-backed ProgressCard for cancellable work;
  Cancel stops both the UI task and backend task. Both dismiss before success.
  OAuth has no editable key, endpoint or custom-model controls. After OAuth,
  users only select enabled models; Copilot applies the selected IDs' policy
  opt-ins before saving, and a refusal does not silently count as activation.
  `agentModelList`, `agentModelActivate` and `agentModelProbe` are app-only
  operations forwarded to the credential worker. The last one answers only
  `healthy: Bool`: it verifies one model with that configuration's saved key
  and a twelve-second deadline, so neither the key nor the provider's reply
  reaches the app; a timeout or a refusal is red, not an error dialog. Every
  test button and the sidebar's health check use it. `agentAPIConfiguration` is
  also app-only: the explicit
  Edit Configuration form receives the stored API key and endpoint in a direct
  reply, keeps the key secure while editing, and prefills every saved field.
  Account lists and task events remain secret-free; the console refuses this
  operation before sending it, so no key reaches its output or logs. DeepSeek's official
  Anthropic-compatible endpoint maps to the DeepSeek model family, not the
  Claude catalog; API-key discovery reads the endpoint's model-list API.
  `EnabledModels` owns only local, non-secret selections and custom IDs;
  sign-out clears them. The chat picker (`ChatModelPickerController`) is a
  sheet of the enabled configurations, each opening its own models, with a
  search reaching every model of every configuration, and it opens
  Model Providers when there are none. API-key model IDs need not occur in
  kwwk's static catalog; OAuth IDs remain restricted to that provider's list.
  Each login is an `AgentProvider` case kept
  under one store id (`AgentProvider.storeID`), with kwwk's own flows:
  every subscription `OAuthSubscriptions.providers` names, through
  `OAuthSubscriptions.login` (public KWWKAuth API; for Copilot kwwk's
  model policy activation after selection) — a device code for
  GitHub Copilot, Kimi For Coding and Grok; Safari with kwwk's loopback
  listener for Claude Pro or Max, ChatGPT Codex, Devin and OpenRouter; a
  page kwwk polls for Cursor, Qoder, Qoder CN, WorkBuddy, WorkBuddy AI, Z.ai
  and BigModel; Kiro's own listener — and every API-key entry of KWWKCli's
  `loginProviders` (Anthropic, OpenAI, Google AI Studio, OpenRouter,
  OpenAI-compatible), its fields mirrored once in `SignInKeyForms` (KWWKCli
  is an executable target), stored in kwwk's API-key shape (the key as
  `access`, no refresh, never expiring, `baseUrl` and `defaultModel` as
  extras — what KWWKCli's internal `apiKeyCredentials` writes, so it is
  rewritten in `AccountDesk`). DeepSeek adds an API-key form and its own
  `deepseek-api-key` credential item, separate from `openai-compatible`.
  Display order is Apelin's `AgentProvider.signInOrder`, independent of
  kwwk's registration order;
  `AccountDeskTests` fails when kwwk gains a subscription or a stored
  provider (`providerDirectory`) the table lacks, or when a provider here is
  one neither kwwk nor Apelin can register for a session. OpenRouter signs in both ways
  under one store id: `AgentAccount.alternativeMethods` names the key form
  beside its browser sign-in, and `agentSignIn{provider, method}` picks one
  (any other method is refused `badRequest` before the task is accepted).
  Kimi binds a grant to a device id: kwwk records it in the credential
  (`deviceId`), a sign-in again reuses the recorded one, a first one makes a
  new one (`KimiIdentity`), and neither the sign-in nor a session's refresh
  ever reaches kwwk's `~/.kwwk/kimi-device-id` (sessions build their
  `OAuthManager` with `KimiIdentity.refreshers()`). Sessions can use every
  provider: the first four keep their `ProviderConfiguration` cases, every
  other is `.stored(storeID:, model:)`. `ProviderRegistration` is shared
  by account verification and conversations: it uses kwwk's registration
  and transports, adds DeepSeek, and applies DeepSeek's catalog capabilities
  to its official Chat Completions endpoint. Unknown models keep their
  existing capabilities; model names alone never identify a provider. The
  app cannot write the keychain group, so every flow runs in apelin-agent's
  `credential-import` instance (`AccountDesk`), which stores the result
  where the sessions read it. `agentSignIn{provider, method?}` (app only) is a task
  of kind `signIn`, read with `agentAttach`, never resumed, one at a time
  (a new one ends the old `cancelled`, freeing its port) and ended `failed`
  after 15 minutes (`AgentSignInRequest.timeoutSeconds`). Its events carry
  only what the user must see or open: `deviceCode` {code, verificationURL,
  pageHoldsCode}, `authorize` {url, acceptsCallbackURL — false for a page
  kwwk polls and for Kiro, whose listener is kwwk's own}, `input` {fields:
  [{key, required, secure, defaultValue?, placeholder?}]}, then `state`.
  `agentSignInRespond{taskID, values}` hands back, once, the typed fields
  (`apiKey`, `baseUrl`, `defaultModel`) or a pasted `callbackURL`; the host
  checks the task is a running sign-in and forwards it to the running
  worker without keeping or logging it; a value that will not do is
  refused `badRequest` naming the field, never quoting it, and the flow
  goes on waiting. `agentSignInCancel{taskID}` is the host's cancel for
  that kind only. `agentAccountList` answers every provider, in kwwk's
  order, with `signedIn`, the method and any `alternativeMethods`, a typed
  key's endpoint host as `account` (its form's default when none was
  given) and `expiresAt` only for a sign-in nothing renews (Devin's
  session) — never a secret; `agentSignOut{provider}` deletes the item.
  Anthropic's API key and the OpenAI-compatible endpoint keep several
  configurations, each under a keychain id of its own (`AgentProfileID`):
  the provider's own, which a single sign-in has always used and which is
  unchanged for every saved one, and an added `canonical.uuid`, made by
  `AgentProfileID.make`; every other provider keeps one sign-in and has no
  id beyond its store id. Settings ▸ Model Providers lists each signed-in
  configuration on a row of its own, titled by the name the reader gave it
  (`AgentAccount.name`, kept beside the credential as `apelinProfileName`:
  never a secret, never sent to the provider; absent for the provider's
  own), and its `...` menu offers Add Configuration beside Enable Models,
  Sign In and Sign Out — a name and then the same sign-in page, whose key
  saves to that configuration. The screen's `+` offers the same for the
  providers that keep several (Anthropic and OpenAI-compatible, in kwwk's
  order, once the listing has arrived), so a second key needs no saved one
  first. A name given there is kept in a device preference
  (`PendingConfigurations`, a name and the id beside it, never a secret)
  until the keychain has that id: a configuration named but not yet given a
  key still has a row, under the provider it is a configuration of, saying
  it still needs a credential — tapped to return to its sign-in page and
  swiped to take the name away. Once the listing carries the id the entry
  is forgotten, its own name having come back with the credential, and
  signing out an added configuration puts it back, since a sign-out is a
  key given up rather than the configuration itself.
  `agentSignIn{provider, method?, profileID?,
  profileName?}` writes there: a name given now stays with the
  configuration, one absent keeps the name it already had, and an id that
  is no configuration of `provider` is refused `badRequest` before the task
  is accepted. `agentAPIConfiguration`, `agentModelList`,
  `agentModelActivate`, `agentModelProbe` and `agentSignOut` take the same
  `profileID`, so a probe never falls back to the provider-wide key when the
  row belongs to an added configuration. `agentSignOut` deletes only that
  configuration's item. `EnabledModels`
  keeps enabled, custom and hidden IDs per `AgentAccount.id`, so two keys
  pick their models apart; the provider-wide key a single sign-in wrote is
  read for the provider's own configuration and cleared with it. A session
  carries the choice as `AgentOpenRequest`/`AgentPromptRequest.profileID`
  and `SessionModelChoice.profileID`; the worker hands the session that
  configuration's credential under the provider's own store id
  (`DeliveredCredentialSource`), an API key that is never refreshed, so two
  keys or two endpoints run side by side, and the provider's own (nil)
  reads the keychain as it always has. The chat's picker keeps
  `ComposerModelSelection.profileID`, so a conversation's next run reads the
  key its model was chosen under.
  The saved API key appears only in the app-only `agentAPIConfiguration`
  reply requested by Edit Configuration; it is never an event or log. No
  refresh token or authorization code is exposed; the device code is the one
  thing the flow shows. A loopback redirect is the URI kwwk registered for
  that provider (Claude's `http://localhost:53692/callback`, Codex's port
  1455, Devin's `127.0.0.1:59653`, OpenRouter's port 53693): kwwk's NIO listener in
  the worker, through kwwk's `loopback` seam (`PasteableLoopback`), answers
  Safari on the same device, and is raced against the redirect address
  pasted from Safari's address bar for a device where it cannot. No
  ASWebAuthenticationSession: the redirect is a plain loopback URI, not a
  scheme the app could claim, and Safari keeps the provider's own sign-in
  cookies. Proven on the Mac by `AccountDeskTests` (fake flows and
  listener, an in-memory store, no secret in any event: a device code that
  is typed and one that is only checked, Kimi's device id, a loopback with
  a paste, a polled page, every key form, OpenRouter both ways, kwwk's
  lists covered); on a device by `Documents/Console/scripts/accounts.json`
  (start, read, refuse and cancel a device code, a loopback, a polled page
  and two key forms; signs nothing in) and, by name,
  `a2-api-key-sign-in.json` (a placeholder key in and out again, which
  replaces the device's openai-compatible sign-in); the real sign-ins by
  hand.
- **Diagnostics** (`Apelind/Dispatch/{Logs,Diagnostics}Handler.swift`,
  `Packages/ApelinDiagnostics/Sources/{ApelinDiagnosticsWorker,ApelinLogReaderWorker}`).
  A `logStream` with a `filter` opens a task on apelin-diagnostics (icli as
  mobile) and answers its first batch; one with `stream` reads on. The worker
  reads its first second before accepting, and answers `denied` when the
  live log is not readable as mobile — only then does the host start
  apelin-log-reader (root) with the same request. Either streams `log`
  events {time, process, pid, subsystem, category, level, message} as they
  arrive, with no gap, for `windowSeconds` (default 30, 1–600) or `limit`
  (default 1000, 1–5000, then `truncated`), then `state` `succeeded`. The
  root reader keeps one LoggingSupport live stream open for the window;
  apelin-diagnostics keeps one icli `SyslogStream` open for it. icli
  filters by subsystem (dotted children), category, pid, message and level
  before anything counts; process (icli's is a substring, Apelin's the
  whole name) and `since` stay Apelin's, and every entry passes
  `LogFilter.matches`. icli's stream ending `interrupted` in the first
  second with nothing heard is `denied`; later, `truncated`
  {`reason: source`}. A streaming call belongs in icli, not beside it —
  `SyslogStream` is that call.
  Crash report ids are file names in icli's three crash directories.
  `crashOpen` is the host's own (open as root, `O_NOFOLLOW`, canonical parent
  equal to one of the three, regular, ≤ 16 MB, read-only descriptor);
  apelin-diagnostics asks it for a report mobile cannot read.
  `crashSymbolicate` decodes the report with ApelinCrash, symbolicates
  against every dSYM in `Builds/<projectID>/` (and the project folder) by image UUID (no image is
  opened by a path a report names) and ranks suspects. `confirmLoaded` is a
  task (kind `confirmLoaded`, read with `confirmLoadedAttach`) the session
  host owns, so the respring it may trigger — which takes the app down, not
  apelind, its session host or the worker — cannot lose the answer. The
  worker checks the request before accepting, then emits `stage`
  {`listening`, `trigger`} and ends with `state` `succeeded`
  carrying the `ConfirmLoadedResponse` as `result` (the check ran; whether
  it found the tweak is `result.loaded`), kept on disk with the task whether
  or not anyone is attached; `ApelinService.confirmLoaded` starts it and
  reads it to the end. The evidence is the marker `ApelinLoaded <buildID>`
  under the package id's subsystem, heard on the live log, which starts
  listening before an optional `trigger: respring` (the host's respring,
  icli's FrontBoard relaunch when the host has none); the live log has no
  history on iOS (icli and the root reader stream only; `OSLogStore` is
  current-process only; there is no `log` tool), so a marker logged at the
  target's launch is seen only with the trigger, or with the target
  relaunched during the window. The filter from `apelin-project.json` is
  checked statically. The image list is **never read** (the evidence says
  `notRead`, naming no iOS version, since it holds on every one): reading
  SpringBoard's image list panicked the iOS 27.0.1
  kernel on 2026-10-17, twice with the task-port read of dyld's image
  infos in place and once more through the region-path walk
  (`proc_pidinfo PROC_PIDREGIONPATHINFO`) alone. Both readers and
  `com.apple.system-task-ports.read` are gone; `imageCheck` still decodes
  and is refused with `badRequest` before the task is accepted
  (`Documents/Console/scripts/i3-image-check-refused.json`). `uiAction` with a
  `targetID` waits up to 3 s for that app, not just any app, to settle as
  the verified foreground app, and runs only then; `tapElement` waits up to
  3 s for its element (icli's `waitForElement`) and taps once; `type` goes
  at icli's own 30 ms a character and answers `typedTextMatches` and
  `fieldValues`, the values the visible elements took on while it went in
  (icli names no text-field role), so lost characters show.
  `press` is `wake`, `home` or `lock` (IcliKit's `pressButton`, `lock` its
  `power`; 2026-10-29). While the device is locked or its screen is off,
  the UI tree and every action but a wake answer `conflict`, saying which
  and that a wake comes first. A wake runs on either and answers what it
  left (`locked`, `screenOff`): a device without a passcode is past its
  lock screen, one with a passcode stays on it for the user to unlock.
  Nothing in Apelin asks for, keeps or types a passcode: not icli 0.11.0's
  `unlockDevice`, nor its `device passcode`, which the `apelin-icli` skill
  tells the agent never to run. IcliKit 0.9.0 already has the press and the
  wake, with the same iOS code as 0.11.0, so the pin stays. An agent's
  action never reaches Apelin itself (`AgentUIActionRules`): the host sets
  its `refusedBundleIDs` to `wiki.qaq.apelin`, whatever the agent sent, and
  apelin-diagnostics answers `denied` for a target on that list, before
  reading anything, and for an app on it in front — on the settled read
  the action is then bound to, verified or not, with no target too. It
  holds in every mode, so no approval or preset lifts it: approving or
  changing a setting stays the user's, and a project is deleted with
  apelin_project_delete (Agent sessions), never by taps. The app's and
  the console's actions carry no list, and the screen and the tree stay
  readable. While a session's Ask Before Using the Screen is on (owner,
  2026-10-30; Approvals ▸ The screen), its agent's tree reads and actions
  go only on the approval naming exactly each. Screenshots go back as an
  unlinked temporary file's descriptor, JPEG.
- **The hello** has a five-second bound per attempt, guarded by connection
  generation, retried every second; the fallback to the unprivileged backend
  comes ten seconds after the first miss (`Apelin/DaemonClient.swift`). After
  it answers, the connection stays open — a connected app is work that keeps
  apelind up — and is said hello to again after it drops. Without the
  backend, calls fail with `backendUnavailable` after one fresh hello.
- **The build number** is passed on the xcodebuild line and never written
  back: CI passes its run number, a local build the commit count.
  `Configuration/Version.xcconfig` holds the marketing version and the number
  an Xcode-run build carries; `make set-version` writes both.
- **The SDK tier** (2026-10-29): the app is linked against the iOS 27.1 SDK
  or later (`IOS_SDK_TIER` in the Makefile). The SDK, not the floor, picks
  how an iPhone Duo treats the app: from 27.1 it runs edge to edge, its
  navigation and toolbar items in one vertical bar beside the content (on
  the outer display and the inner one held sideways), and the safe area's
  sides differ; against 27.0 it stays clear of the status bar's edge, and
  against 26 it sits centred with empty space around it. The floor stays
  `IPHONEOS_DEPLOYMENT_TARGET`. `make build` and `make install-app` refuse
  an older SDK (`sdk-tier`), `_package` reads the SDK back from the
  `Apelin.app` it ships (`vtool -show-build`), and CI runs on the
  `xcode-27` image with Xcode 27.1 selected by name, since that image's
  default may be newer. A layout reads size class and the space it has,
  insets each edge by its own safe-area inset, and leaves bars to the
  navigation controllers; nothing asks whether it is on an iPhone Duo.
- **Strings**: one catalogue, `Apelin/Resources/Localizable.xcstrings`, kept
  the manual way — a key Xcode cannot see stays `extractionState: manual`,
  `make check` refuses `stale`. Prune by hand with Xcode closed, passing every
  source root: `Scripts/prune-xcstrings.py Apelin/Resources/Localizable.xcstrings
  Apelin Apelind Shared Widgets Workers Packages`. Never `--delete-orphans`: the
  project has several targets now. The widget extension is a bundle of its own
  and keeps its own, `Widgets/Extension/Resources/Localizable.xcstrings`, the
  same way; the gates run over both. Apelin ships English and Vietnamese only
  (owner, 2026-12-10): the twelve sibling languages — Arabic, German, Spanish,
  French, Italian, Japanese, Korean, Portuguese (Brazil), Russian, Chinese
  (Simplified and Traditional) — were dropped that day, with their `.lproj`
  folders and their catalogue entries, and a device set to any of them now
  shows English. A key goes in with its Vietnamese translation,
  and so does a key of `Apelin/Resources/vi.lproj/
  InfoPlist.strings` (the camera prompt and the three document type
  names): `make check` runs `Scripts/check-translations.py`, which refuses
  a key missing one. The Vietnamese words for a shared English string come
  from the siblings — Fila, Irisin, Xrash, iGhostVT and Inspector.
  xcodebuild never merges a new key into a catalog (only
  the IDE does), so a string added outside Xcode is in no catalog and shows
  in English everywhere: `make build` runs `Scripts/check-catalog-keys.py`
  over the app's and the widget's `.stringsdata`, which refuses a key the
  compiler extracted that its catalog lacks (the Model Providers menu's
  "Edit", 2026-10-29). Put each one in by hand, with its translations.
- **Licenses**: the reviewed discipline (`Licenses/README.md`). A dependency's
  notices land in `Licenses/` and `review.json` in the commit that adds it.
  GPL-family text fails the build except for an entry in `review.json` ▸
  `gplExceptions`, keyed by notice id, text hash and pinned revision, with
  the owner's acceptance. There are two (owner, 2026-10-17). libgit2 is
  GPLv2 with the linking exception, its bundled xdiff
  (LGPL-2.1-or-later) a known, accepted item, linked only into
  apelin-environment. z2d, inside libghostty, is MPL-2.0, unmodified and
  linked statically into the app only. Its GPL wording is only MPL
  section 1.12's definition of "Secondary License", and its notice names
  where the source is, per section 3.2.
  `review.json` `excludedPaths` names, per pin, folders its own manifest
  never compiles (libpng and zlib's `contrib`, libpng's `ci`); the collector
  does not walk them. A component compiled from a checkout with no license
  file (BoringSSL in swift-nio-ssl) or kept under a name the collector does
  not walk (icli's ios-mcp notice) gets a `Licenses/<name>/` folder. So does
  vendored source: Runestone (`Runestone`, `tree-sitter`,
  `TreeSitterLanguages`, one `tree-sitter-<language>` per grammar), each
  folder the same text as the `LICENSE` beside the source, which `make
  check` compares. So does every component inside a prebuilt binary the
  app links, found by reading the binary rather than trusting its
  wrapper's LICENSE: each component of libghostty.a (`ghostty`,
  `ghostty-*`, with FreeType taken under the FTL, not GPLv2); and each
  SwiftMath font (`font-*`, OFL-1.1 or GUST), whose `OFL.txt` and
  `GUST-FONT-LICENSE.txt` the collector does not walk. The glyph sets in
  libghostty's embedded Symbols Nerd Font are covered too, one
  `ghostty-nerd-fonts-*` folder per set in Nerd Fonts 3.4.0's
  `license-audit.md`. `binaryRevisions` holds libghostty-spm, so an
  upgrade means reading it again.
- **UI dependencies** (owner, 2026-10-17: bundle everything, package size
  does not matter). The app target alone links DisplayLink, ListViewKit,
  Litext and LitextAnimation, MarkdownView and MarkdownParser, Runestone's
  Runestone, RunestoneLanguageSupport and RunestoneThemeSupport, and
  libghostty-spm's GhosttyTerminal and GhosttyTheme (`upToNextMajor` from
  2.2.2026101502, the same as iGhostVT). Through them come SwiftMath,
  swift-cmark, LRUCache and swift-collections, still the one pin kwwk
  shares. Everything is static, so nothing new is a dylib. The one
  `@rpath` library the app gains is `libswiftCompatibilitySpan.dylib`,
  which Xcode embeds in `Apelin.app/Frameworks/`.
- **Runestone is vendored and trimmed** (owner, 2026-10-17, the way Irisin
  does it): `Packages/Runestone` is simonbs/Runestone 0.5.2 from source,
  from Irisin's copy (the Xcode 27 `TreeSitter.h` fix, typed pointers,
  `EditMenuController`, themes in code), with the Tree-sitter runtime and
  only the grammars Apelin highlights: C, C++, Objective-C, Swift, Bash,
  Python, Ruby, JSON, YAML, Markdown and Markdown inline, XML and Make. The
  last three are upstream tree-sitter-grammars at ABI 14 (Make's parser
  regenerated with the 0.24.7 CLI; README.md there says how).
  tree-sitter-comment and -regex went too: nothing kept injects them.
  `RunestoneLanguage(fileName:)` is the one file → language lookup;
  Logos (`.x`, `.xm`) and `.h` read as Objective-C, a `control` file as
  YAML; `RunestoneLanguageProvider` serves Markdown's fences and a
  Makefile's recipes. The queries are compiled in as string literals, so
  the only resource bundle is Runestone's own `Runestone_Runestone.bundle`
  (theme colours, strings, privacy manifest), which Xcode copies beside
  the executable and the packager requires. The package has no tests:
  it has no Mac build (UIKit), so `make harness` skips it, and a grammar
  of the wrong ABI or a query with a predicate Runestone drops fails
  silently, as plain text. After touching it, put the app on a vphone
  (`make vphone-app`) and open a file of each language it changed, and
  one that injects it, to see them coloured. A grammar put back is paid
  for in the binary: add one as README.md says, with its notice, and
  look at it on the vphone.
  The product links whole whether or not anything imports it (Swift
  metadata keeps `RunestoneLanguage` alive): on 2026-10-17 the shipped
  app binary went from 14.9 MB without Runestone to 30.7 MB with these
  thirteen, Objective-C's tables the largest (5.5 MB of object); the
  xcframework with all 38 languages in use made it 55.0 MB.
- **The root** is laid out as ChatGPT's and FlowDown's (owner,
  2026-10-21): `RootInterfaceController`
  (`Apelin/Interface/Root/`), a container of its own, no
  `UISplitViewController`, with the sidebar's navigation controller and
  `DetailNavigator`, whose picked page — `ChatController` or the icon —
  is the stack's root. The window's horizontal size
  class and width pick the layout, never the idiom or a device's size.
  Regular with room for 340 pt of sidebar beside a page 402 pt wide, an
  iPhone's (an iPad, an iPhone Duo's inner display held sideways): a 340 pt
  sidebar beside the navigator, hidden or brought back by the button first
  on the navigator's bar. Compact, or regular without that room (an
  iPhone, the Duo's outer display, its inner display held upright: 669 pt,
  where the sidebar beside it left the page 329 and, at the 27.1 SDK tier,
  no room for the page's title): the navigator is the screen and the
  sidebar a drawer under it, the window's width less 64 pt (at most 400): the same
  button (`line.3.horizontal`) or a pan to the right on a root page slides
  the page aside, dimmed; a tap or a pan to the left on the shade, VoiceOver's
  escape, or picking or starting a conversation slides it back. A pushed
  page keeps its back button and swipe; the drawer opens from the root.
  While the sidebar is out of sight a New Chat button is last on a root
  page's bar. The sidebar reports what is picked through `onSelect`. The sidebar holds the current project's
  conversations (owner, 2026-10-19, 2026-10-21): its bar is the project's
  name as a plain navigation title at the leading edge (`.editor` style),
  and a plus on the right whose menu (owner, 2026-10-22) is New Chat, as
  the toolbar's, and New Project, as a form sheet. Under
  the bar a search field, hidden until the list is pulled down, filters
  chats ("Search chats"). Its toolbar is New Chat on the left, with the
  Projects folder immediately left of Settings (a gear) on the right.
  The button shows the selected project's icon, or the folder in General Chat,
  with its current selection in the accessibility value. Its uncached menu has
  a fixed order: General Chat, a separator, the project names, a separator,
  and All Projects, which opens the management sheet. The projects are
  listed newest first (owner, 2026-10-30, issue #22; `ProjectMenuOrder`,
  tested in `Tests/ChatTranscript`), a project as new as the latest
  conversation the reader started or wrote in it (`lastInteraction`) or
  its folder's creation, whichever is later: the five newest, and the open
  project wherever it falls, then the rest in a More Projects submenu,
  shown only when there are more. Menu rows have no icons
  except the system's selected checkmark. The toolbar is
  glass on iOS 26 and the toolbar's blur before it. Before iOS 26 the
  accent is black in the light and white in the dark, the window's tint
  and AlertController's (`AppAccent`; owner, 2026-10-22); with Liquid Glass
  it stays the system's blue. With no project open
  the title is "Apelin" alone, with no subtitle (owner, 2026-10-21) and
  no menu, and New Chat starts a temporary
  conversation, as ChatGPT's temporary chat: it belongs to no project and
  is kept in `~/Documents/wiki.qaq.apelin/Temporary/<conversation>/`,
  its working folder too. `agentOpen.temporaryID` names that UUID; the host and worker both check the canonical direct child before using it. Below the bar
  the conversations in the system's inset grouped table, cells and
  headers as they come (owner, 2026-10-21: simple and native), a picked
  row's ground black at 0.1 (white in the dark) rather than the system's
  darker grey — a
  title on one line each, with a system activity indicator at the trailing
  edge while `ChatSummary.isWorking` is true (and "Working" as the row's
  accessibility value). `SidebarController.refresh()` reconfigures a row
  whose title or working state changed without changing selection or order; the runtime derives working state from prompt/finished events.
  The saved conversation is restored at launch; an iPhone, or any drawer
  layout, without one creates a new chat only after its project selection
  is restored. New Chat reuses the project's untouched conversation (no
  events, session, draft text or attachments, not pinned) instead of adding
  another empty row, and a launch drops untouched ones other than the saved
  one. Switching projects opens the project's most recent conversation
  without closing a drawer; only a row or New Chat the reader picked puts
  the drawer away. A drawer always has a conversation behind it: an empty
  project, deleting the picked conversation, or a window narrowing onto the
  icon starts one. The drawer's pan yields to content scrolled sideways (a
  code block, a table, the attachments) and to a text selection. Pinned
  conversations come first, the rest under the day the reader last started
  or wrote in each (Today, Yesterday, the weekday
  within the week, then the date), newest first (owner, 2026-10-29:
  `SidebarOrder` by `ChatSummary.lastInteraction`, saved as `updated`).
  New Chat sets that time, on an untouched conversation it reuses too, and
  so does each message the reader sends, a queued one included, the moment
  Send is tapped; nothing the agent or another conversation does changes
  it — output, a title, an approval asked, a message
  `apelin_conversation_send` delivers, a compaction, a reopened session's
  replay —, nor do picking a row, Approve, Deny, Stop, pinning or
  renaming, so the list holds still while conversations work in the
  background. A conversation an agent opened keeps the time the app took
  it in (`ChatAdoption`) until the reader writes in it. A leading swipe pins, a trailing one
  deletes, a long press offers the same actions, and an empty list shows a filled symbol, its
  words left to VoiceOver. Every conversation listed offers Delete,
  whatever it is called or holds (owner, 2026-10-30, `ChatRowAction`: an
  untitled one — a first message on its way, a draft, a pinned New Chat,
  one an agent opened before it had a title — swiped to Stop alone while
  it worked, and at rest to UIKit's default Delete, which does nothing
  here, its swipe answering nil); one at rest goes at once. One still working — a turn, a
  compaction, an approval waiting — has Stop beside Delete, and its Delete
  asks first: Stop and Delete stops the run as Stop does, then deletes
  (`ChatDeletion`). Settings and the picker are form
  sheets through Xrash's `presentAsFormSheet` (`Interface/Components/`). The
  list contains only persisted conversations; no sample conversation is injected at launch.
  `ChatRuntime` owns drafts, session IDs, task cursors and histories; each chat is atomically saved under `Chats/`. A chat is removed from memory only after its session closes (an absent session is already closed) and its file is deleted; later queued saves cannot restore it.
  Projects are read from validated project folders, and the picker refreshes them on appearance. Its swipe and context menu can delete a project after confirming its name: close its chat sessions, remove only its real direct-child directory in `Projects/` without following links, then remove its chat histories. A project whose folder goes some other way — an agent's apelin_project_delete, a command, another app — takes its conversations with it the same way (`DeletedProjects`, `ChatRuntime.forgetDeletedProjects`), at launch and on each change `ProjectCatalogMonitor` reports: banners withdrawn, any session the host left open closed, histories removed, and the sidebar on General Chat when it showed that project; a `Projects/` that does not read takes nothing. With nothing picked the detail column shows
  the app's icon (`NothingSelectedController`) beside the sidebar; behind a
  drawer it is always a conversation. The placeholder cross-fades into a
  selected page, and the first transcript layout jumps to the bottom without
  animating. Never hide a
  `UITabBarController`'s bar to simulate that hierarchy.
  *The conversation page* (`Apelin/Interface/Chats/`, owner, 2026-10-21)
  is made once: the root keeps one `ChatController`, picking a
  conversation hands it over with `use(_:)`, and the navigator shows it
  again only when something else is its root. Switching never builds a
  page: the bar's title — the system's bar, its `titleView` a
  `ChatTitleView` drawing the name in the bar's own headline at the
  default size, `.label`, through Litext's `LTXAnimatableLabel` — rolls to
  the new name with `LTXNumericTransitionAnimator` and its `policy`
  (only on screen; a page coming back shows its name at once); the
  message list is replaced with a new ListViewKit `ListView<ChatMessage>`
  before applying the new conversation's live event rows, without transition
  animations or retained rows from the previous chat; and the
  composer's draft is kept per conversation on disk and put back, so
  nothing typed in one shows up in another. User text sits in a trailing,
  content-sized bubble with 12 pt padding and corners and a 10–15% accent
  gradient, following FlowDown. Its width leaves another 20 pt on each side
  inside the list insets before applying the 800 pt cap; text measurement and
  layout use that same limit. Assistant text uses MarkdownView for headings,
  lists, code, tables and math. Neither MarkdownView nor Litext makes text
  an accessibility element, so `ChatMarkdownView` makes its document label
  one, labelled with the rendered text and each attachment (a list marker,
  a code block, a table) as it would be copied (`spokenText`), worked out
  only for a view in a window, never for the one measuring rows; the view
  stays a container, so a code block's and a table's own controls are still
  reached. Without it VoiceOver, and any reader of the accessibility tree,
  found no reply text at all. Received images use an aspect-aware album with
  2 pt gutters (single, paired, leading portrait and balanced rows); Quick Look
  opens the selected image and pages through its album. `title` is still set, for
  the back button and the window. The title view asks the bar for all
  its room, so its frame holds still while the names roll, and places
  the text itself: centred on the bar as the bar's own title is, slid
  aside only as far as the items need, and cut with an ellipsis (Litext
  has no truncation); it is one header element named by the title. The
  composer (`Chats/Composer/`) is FlowDown's rich editor brought across
  (below, *Lists and rich text*): `ComposerView` stacks its bands
  (`ComposerSectionView`, the text band `ComposerInputView` alone for
  now; the attachments bar, quick settings bar and control panel join
  `sectionSubviews`) on one rounded ground — `UIGlassEffect` on iOS 26, a
  card with a plain layer shadow before it (no ColorfulX) — and publishes
  its height. The text band keeps FlowDown's three layouts (at rest,
  focused and empty, with text: More gives way to Send), return, ⌘
  return and ⌥ return by `ComposerBehavior`, a pasted image or a paste
  over 512 characters handed to the delegate, and its edit menu. Its
  icons are SF Symbols on `ComposerIconButton`, an element with the
  button trait and the name of its action. It
  sits on `view.keyboardLayoutGuide`, no wider than 750 pt and centred in
  the safe area (centred on the page, a vertical bar's inset on one side
  took the same width off the other), on a ground that reaches past the
  page's foot, and the list's bottom
  inset follows it. Its actions reach `ChatController` through
  `ComposerView.Delegate`; Send shows the message at once, a local row
  under the draft's UUID, and empties the composer; the host's `prompt` or
  `queued` event with that id takes the row's place. Until then the message
  is kept on disk (`ChatRecord.sending`), and a launch puts one never echoed
  back in the draft. A failed send removes the row and puts the draft back
  in an empty composer. Only one submission is accepted
  at a time; switching conversations invalidates its completion so a late
  reply cannot touch the incoming draft. More uses FlowDown's inline
  ControlPanel and GiantButton layout, with its camera, photo, file and web
  artwork; it closes on editing, send and conversation changes. The panel's
  published state alone drives the plus/close icon. Items dropped on the
  composer's card (FlowDown's drop, tinted while a drag is over it) are
  read as a pick from Files is, an image as a photo; a folder, a drag from
  Apelin itself or a drop while a request covers the input is refused
  (`ComposerDropPolicy`). Attachments use its
  horizontal preview layout, removal and Quick Look; camera, Photos and
  Files use system pickers, and web text uses FlowDown's ScrubberKit at its
  pinned revision. Live assistant text uses `MarkdownStreamView` with a stable message identity and immediate first fill, so only streaming additions fade in. Each turn is followed while a reader can keep up (`TurnFollowing`): from its user message (a local row just sent, a message a run took, or one another conversation sent) the list follows new output to the end of the turn while the reply streams at no more than 50 tokens a second. The pace is the reply's estimated tokens (`TokenEstimate`: about four ASCII characters to a token, a token to each other character, so Chinese and English both count sensibly) over the time since its first text, judged once a second of it has passed; the first update marks the start and does not count, so neither the first coalesced chunk nor a backlog reads as speed. Faster than that, the turn is followed only until its message reaches the top of the visible area, under the bar's blur, at most a page; the list then holds still while the reply grows below and the downward chevron above the composer shows (Liquid Glass on iOS 26, the system material's blur before it). The chevron scrolls to the latest content once and does not follow again; a drag ends following for the turn, and reaching the bottom does not bring it back: only the next turn does. A message a running turn will take later is shown once on Send and starts no turn until it is taken. The chat header uses a 1 pt private `variableBlur` CAFilter with an alpha-gradient mask on an owned `CABackdropLayer`, following VariableBlur; the old transcript opacity mask and the system top scroll-edge effect are removed. Drafts persist their attachment bytes; submitted and received files are stored in the chat workspace. User attachments sit above the bubble with the same trailing edge. Image previews, PDF first pages and supported Quick Look thumbnails use the same album layout as assistant images; text and other files use document cards with a filename and up to three lines of text, preserving single line breaks and collapsing consecutive blank lines in at most eight passes over the 220-character preview. Each card is capped at the smallest of its natural content width, its user bubble’s width and 350 pt; size labels are omitted. All user attachment previews stay within the maximum user-bubble width. Each image album and document card is at most 30% of the window height; album fitting preserves tile proportions. An album is also no larger than its images (owner, 2026-10-30, issue #20; `MessageImageLayout.frames(aspectRatios:naturalSizes:…)`): shrunk until the image it enlarges least is drawn at its own size, one of its pixels (the original's, read by ImageIO, not the thumbnail's) to each of the screen's (`displayScale`), but no tile under 32 pt on its shorter side, and never larger than those limits, so an icon stays small and sharp while a photo or a screenshot fills the limits as before; an image of unknown size (a PDF page, a Quick Look thumbnail) keeps its album as large as the limits, and a small album's corners round as an icon's. Card borders use the user bubble’s background tint. Attachment changes cross-fade, while ordinary reconfiguration does not. Presentation thumbnails are bounded and cached separately from the original attachment, which remains unchanged for sending, persistence and Quick Look. Ordinary blocks share a 16 pt gap. Unordered, ordered and task-list items use MarkdownView’s independent list spacing with no extra item gap, retaining the renderer’s 4 pt wrapped-line spacing; the transcript normalizer preserves this instead of replacing it with 16 pt. An empty body adds neither height nor spacing. Imports are bound to a chat and draft ID, so a late result cannot
  land in a newly cleared draft. The model control is below the input, with
  the exact FlowDown BlockButton geometry and original editor SVGs, with
  reasoning choices from kwwk's supported-thinking-level metadata; High is
  selected by default when supported. The UI offers only supported Low,
  High and Max levels, never Off. Unknown
  custom models do not get guessed levels. Beside it, Speed (a bolt) offers
  Standard and the faster tiers kwwk's catalog lists for the model
  (`AgentAccount.serviceTiers`: Codex's `priority`, shown as Fast, and
  `ultrafast`); a model that lists none shows no Speed, and Standard sends
  no tier. kwwk also drops a Codex tier the model does not list. Each
  control keeps its own `UserDefaults` value, shared by every conversation
  and restored on launch, and a change notifies every open composer:
  `ComposerModelSelection.current` the provider and model with the
  catalog's last supported-level and tier snapshot; `ComposerModelPreferences`
  the reader's effort and Speed (owner, 2026-10-24: Ultrafast must not
  vanish on its own), written only by the reader's pick. The catalog decides
  what is sent — the saved effort where the model offers it, else High, else
  its strongest; the saved tier where offered, else Standard — never what
  is saved, so a model that lacks a pick, or a catalog that briefly lists
  nothing, leaves it for the next model that offers it. A signed-in account
  whose sign-in did not read this time keeps its model rather than losing
  it to another account's. Return and long-paste preferences
  (`ComposerBehavior`) are also global `UserDefaults` values. Beginning to
  type takes the catalog's levels and tiers for the saved model again.
  Model, effort, Speed and Stop blocks fade and reposition on the composer's spring, including
  when the import panel hides or restores the row; Reduce Motion applies
  changes immediately. `AgentOpenRequest.reasoningEffort` and
  `serviceTier` reach the worker's session configuration. The stop control's icon, text
  and border are red. It takes a
  live output cancellation callback and stays hidden without one. Settings stores a global `AgentPermissions.mode`,
  default relaxed, one of Strict / Relaxed / Full (严格 / 宽松 / 完全), with a
  confirmation when changing into Relaxed from Strict, and, for Full, a
  confirmation that root runs without asking followed by `DeviceOwnerCheck`
  (Face ID, Touch ID or the passcode; a device with no passcode passes);
  leaving Full asks nothing. Under the modes, on the same page, a switch
  keeps `AgentPermissions.asksBeforeScreen`, Ask Before Using the Screen,
  default on (owner, 2026-10-30), its footer saying it covers opening apps
  and links and reading and acting on the screen, by the screen tools or
  icli, in every mode; it rides on every `agentOpen` and `agentPrompt` as
  the mode does. The composer's approval card
  (`ApprovalCardText`) says, under its title, the reason the agent gave the
  call (from its `toolCall`), why the gate asks, a changed description's
  diff, then the arguments by name through the same `ToolCallDetail` the
  trace sheet uses — a shell_run's argv as its command line
  (`CommandLineText`: plain words as they are, the rest single-quoted, a
  character that does not show escaped in `$'…'`, so two argvs never read
  the same). Display only: the approval stays bound to `detail.command` or
  `detail.rootCommand` and `workingDirectory`, and the command and directory
  the card shows are those, never the call's own arguments where they
  differ. It marks a root
  request with a red *Runs as root* line, which stands for the gate's
  sentence and the `root` argument, both left out (VoiceOver reads it; the row's
  accessibility value is "Root Approval Required"), and Approve on it runs
  `DeviceOwnerCheck` before `agentApprove` carries `ownerVerified`; on a
  failed or cancelled check nothing is sent and the request stays pending
  (an `SPIndicator` says so). Deny never checks.
  The runtime reads that mode when opening a session, and reads the global model, effort and tier on each send (changes apply between runs). The transport's explicit approval mode and host safeguards remain authoritative. A single summary groups consecutive thinking and tool steps, with body-size labels at 50% label
  colour; an unfinished thought shimmers unless Reduce Motion is on, a
  finished one names seconds and tool count. Tapping opens a live-updating trace form sheet (`TraceController`; owner, 2026-10-28), the system's inset grouped list with one row per step, newest first (the plan bar above the composer lists the same run's steps the same way) — thought, call, approval —, no icons: a `subtitleCell` titled by the step's kind ("Thoughts", the call's title as the transcript names it, the approval's operation) over one line of its detail (`TraceStep`, tested in `Tests/ChatTranscript`: a thought's start with its white space folded; a call's file or folder, command, script or pattern, else the reason the agent gave it, else its result; an approval's decision), each cut to one line, and a disclosure indicator on a step that has more. VoiceOver reads the two lines; nothing labels them again. The row pushes the step's page (`TraceStepController`): a thought's text, a call's arguments and output, or what an approval asked, as plain, selectable body text (Litext's `TextLabelView`, never Markdown) that VoiceOver reads as one element. As the run goes on, steps are added and rows reconfigured in place, a step that did not change is not read again, and an open page takes its step as it grows, where the reader left it; its selection goes only when its step changes. A call's arguments arrive as one line of JSON, so they are decoded for the page (`ToolCallDetail`, tested in `Tests/ChatTranscript`): each argument's name on a line of its own, set smaller in the secondary colour, its value under it — a string as itself, line breaks and quotes and all, so a written file reads as the file, anything else as compact JSON —, the reason first unless it only repeats the title, then the short values, then the long ones, by name within each, and last the result under "Result". Arguments that are not a JSON object show as they came. `TraceBody` builds the text and keeps nothing; the page open holds the one text it shows and the height it takes at its width (`TraceStepController`), so a long file is decoded and laid out once while its page is open, never cut short, and closing the page frees it. Main transcript headers have no icons either, except the count on the turn's latest summary: at the trailing end of its title line, the output tokens the run has received (`received`; `ReceivedTokensView`), grouped as the locale groups them, its digits one width, then a plain `arrow.down` drawn at the figure's font — "653 ↓" at the row's right edge (owner, 2026-10-25) —, both at the title's 50% label colour; right to left the arrow is at the left edge and the figure on its right. The title's first line fades out over 20 pt before it (a mask on the title's own container, the shimmer staying the title's mask), so a long title runs under the count instead of into it. The figure climbs rather than jumps (`TokenClimb`, tested in `Tests/TokenClimb`): straight from what it shows to each new count, arriving five seconds after the count came while the summary runs, and half a second once the reply after it has begun — the transcript keeps the count on the summary above the reply the run is writing (`ChatMessage.receivedSettles`) until the run ends —; it is drawn again at most ten times a second with Litext's numeric roll, starts from nothing when it appears on the same summary, and on another summary, off screen or under Reduce Motion is there at once. It fades in and out with the summary's run, and is the title's `accessibilityValue` ("1,234 tokens received", the count it is climbing to), the view itself hidden from VoiceOver. A session from before the count shows none. Under a running summary, the line of its newest call (Live chat and project UI ▸ `ToolCallBannerView`). Only provider-supplied reasoning
  belongs in those entries. `ChatMarkdownView` uses a 16 pt block gap shared with the gap between cells,
  removes extra heading top space and the trailing empty paragraph so gaps
  match between cells. Pending approvals use `ComposerApprovalSection`
  in place of the input, sharing its rounded background. The draft and
  attachments are preserved while the editor, import controls and model,
  effort and Stop row are hidden. Approval always stacks its content above
  the full-width action row, with equal-width Deny then Approve buttons.
  Both actions have tinted fills; only Approve has a border and semibold
  text. Opening and closing, one card morphs between the input's height
  and the section's on the composer's spring: the section is laid out
  before it is revealed and cut off at the card's edge, never collapsed to
  nothing, the bands it covers keep their own heights while they fade, and
  the model row's blocks keep theirs, so nothing inside is squeezed; the
  section keeps its text through its fade-out, and a request replacing
  another cross-fades its text. Approvals appear only in the trace, as a row naming the operation over its decision. The next pending request replaces the section; it collapses
  after the last decision. Test conversations are temporary fixtures created and
  removed by the test driver; no preview-only approval or Stop handlers ship. `updateMessages`
  follows a turn's output to its end, or for at most a page when it streams
  faster than 50 tokens a second, and never after a drag; a
  keyboard or composer height change keeps a reader at the latest message
  there and leaves any other where it was. A reader at the latest message when the page changes width (the
  sidebar opening or closing) is kept there while the rows wrap again and
  are measured, until a drag. A reader anywhere else is put back on the
  line they were reading (owner, 2026-10-30; `readingPlace`): the row the
  line under the bar crosses and how far into it, taken before the list
  takes the new width and set again once that row is measured at it, so a
  long reply that wraps taller or shorter around the reader does not carry
  the text they were on off the screen; a drag or another conversation
  forgets it. The message list is explicitly registered as the
  navigation bar's top content scroll view. `ChatTopBlurView` owns the masked
  backdrop and a matching page-color frost behind the status bar and navigation
  controls: radius 1 pt, linear alpha mask, linear page-color frost from 1.0
  to 0, and height equal to the top safe area plus 20 pt. The system top edge
  effect is hidden on iOS 26. Image albums use
  the user bubble's accent gradient with a 1 pt inset and concentric continuous
  corners; that inset is included in their width and height limits. Transcript
  rows do not clip selection handles. Text selections retain the system menu;
  a system response with only Copy/Select All receives Look Up, Share and,
  from iOS 17.4, the public translation presentation.
- **The sibling wheels** (owner, 2026-10-17): the app target, and only it,
  links the toolkit Irisin, Fila, Xrash and iGhostVT share, with Irisin's
  pins and requirement shapes (`upToNextMajor`), all static, so that code
  ported from them compiles as it is. One reason each:
  *SPIndicator* 1.6.5 is the floating one-line confirmation ("Copied",
  "Deleted") every sibling shows; UIKit has none, and one by hand is a
  window, a queue and haptics. *AlertController* 3.0.0 is the siblings'
  alert, with input fields and progress, which `UIAlertController` cannot
  host; it runs `String(localized:)` on every title and message, so pass
  it catalogue keys, never already-localized text. *Then* 3.0.0 is the
  `.then {}` the siblings' view code is written in. *SnapKit* 6.0.0 is
  their Auto Layout DSL; `remakeConstraints` and `updateConstraints` keep
  each view's constraints in one place where anchors would leave them to
  be tracked by hand. *SwifterSwift* 8.0.0 (the `SwifterSwift` product,
  the only one) was asked for by the owner; never add an app extension
  with a name it already has, or the call becomes ambiguous. *Dog* 0.1.2
  is the siblings' persistent journal: the live log keeps no history on
  iOS, so a file is the only record of an earlier launch a user can send.
  Not taken: SDWebImage and ScribbleLetterView, which nothing needs yet,
  and GlyphixTextFx (owner, 2026-10-17): Litext's animated text covers
  the same `numericText`-style transition.
  **Dog's journal** is `~/Documents/wiki.qaq.apelin/Journal/Dog_<date>_<id>.log`:
  `AppJournal.start()` calls `Dog.shared.initialization(writableDir:
  DataFolder.app.root)` once, early in `didFinishLaunching`, after making
  `Journal/` with `makeLevels` (so a missing data folder is an NSLog line,
  never a folder Dog makes), and writes a launch header. `DataFolder.app`,
  not `DataFolder(home: NSHomeDirectory())`: on roothide `NSHomeDirectory()`
  is the system's `/var/mobile`, not the bootstrap's. Never call it with no
  argument: its default is `.documentDirectory`, which for an app with no
  container is mobile's shared `~/Documents`, and the journal would land in
  `~/Documents/Journal`. Dog keeps 128 files by default and mirrors every
  line to the unified log under its own subsystem, `com.lakr233.dog`. It
  is the app's alone: apelind and the workers never link it and keep their
  own logging, and no task, scope or operation reads the journal.
  Settings ▸ About ▸ Logs (`Apelin/Interface/Settings/Logs/`) reads it
  back: every launch Dog keeps (`JournalFiles`, tested by
  `Tests/Journal`), this one first, each opening Irisin's log page
  (`LogViewerController`: level and category filters, Errors Only, Share as
  a `.log` file, row Copy; the running launch is followed and can be
  Cleared from view); an earlier launch's file can be deleted.
- **Release notes** live in `Documents/Releases/<version>.md`, written before
  the tag.
- **Before every push, tag or release**, an agent reads the diff, the staged
  payload tree and `strings` of the built binaries for credentials, private
  keys, home or scratch paths, device identifiers, hostnames and addresses.
  Nothing goes out until it comes back clean. No device hostname, serial, UDID
  or LAN address goes into docs, commit messages or release bodies.

### Projects and builds (apelin-build, 2026-10-17)

- **Documents** (`ApelinProject`) go through `StrictJSON` (UTF-8, no BOM,
  no duplicate member, integers only within ±(2^53−1)), then the schemas
  themselves, embedded by `Packages/ApelinKit/Scripts/embed-schemas.py` and
  held to `Documents/Schemas/*.schema.json` by a test, then the rules beyond
  them — `Documents/Schemas/Tools/apelin_schema.py` ported message for
  message. Canonical JSON and both approval digests are byte-identical to
  it: the fixtures, the edit table, and every shipped template instantiated
  by both and compared file by file are in `ApelinProjectTests`.
- **Extensions** are scanned from `<install root>/usr/share/apelin/development/`
  on every `extensionList`; each is checked alone and a bad one, or both of
  a duplicate id, is listed with its problems and never offered.
- **projectCreate** stages beside `Projects/<name>/` (`.<name>.creating-…`)
  and moves in with `renamex_np(RENAME_EXCL)`. Apelin supplies `projectName`,
  `projectID` and the `template*` values; `bundleID` and `packageID` default
  to `local.apelin.<name as a slug>`, an `identifier` parameter named
  `productName` to the name's words joined and capitalised (`I3 Chain Tweak`
  → `I3ChainTweak`, so two projects never install the same file),
  `deploymentTarget` to 16.0,
  `architectures` to the manifest's, toolchain and SDK to the registry's
  defaults. The answer carries `descriptionDigests` {build, packaging},
  which the session host's approval ledger records as the template baseline
  for that project ID, and `baseline` (`ProjectBaseline`: the same digests
  with both descriptions' canonical JSON and the template, for a diff);
  nothing in the project folder holds either. `projectCheck` answers
  `descriptionDigests` of the project as it is now, absent when a
  description cannot be computed. With `purpose: distribution` (and an
  optional `bootstrap`) it adds `distribution.*` warnings (`DistributionCheck`
  in ApelinBuild: template placeholders, the template's first version, a
  `local.apelin.` identifier, an app without an icon, a version already
  packaged for the target), never an error; the distribution page and the
  agent's `apelin_project_check_distribution` tool read them (`Documents/Distribution.md`).
  Its answer carries the `environment` binding it checked; with
  `environment` {toolchainID?, sdkID?} in the request it checks the
  project as if bound to those registered components instead — digests
  the registry's, an unregistered one `notFound`, nothing written; a
  project file that does not read answers its own check, with no
  binding — which
  is how the agent's apelin_project_set_environment is judged before it writes
  (`ProjectCheck.binding`, `run(projectID:environment:)`).
- **The environment** apelin-build reads through `EnvironmentRegistry`
  (`ApelinProject/Environment`); on the device that is `EnvironmentStores`,
  apelin-environment's own files read as they are — `Environment/Toolchains/registry.json`
  and `SDKs/.registry/<id>.json` — without linking ApelinEnvironment. A
  toolchain's binding digest is `sha256:` + its `contentDigest`, an SDK's
  `sha256:` + its tree `digest`; a component counts only if its self-check
  passed; tools are `<path>/usr/bin/<tool>` (or the CLT's
  `Library/Developer/CommandLineTools/usr/bin`). A project builds only
  against the toolchain and SDK whose ID *and* digest it is bound to.
- **A build** (`ApelinBuild`) has one ID: the host's task ID, which is
  `APELIN_BUILD_ID`, the artifact ID and what `confirmLoaded` takes. Its
  layout comes from the assignment — mobile's home inside the install root
  is roothide, otherwise rootless — and it builds only that one. Outputs live
  in `~/Documents/wiki.qaq.apelin/Builds/<projectID>/<buildID>/` (objects,
  slices, products, dSYMs, `build.log`, the deb), never in the project. Tools
  are the registered toolchain's `usr/bin/<tool>`, posix_spawn'd by argv,
  stdin `/dev/null`, `POSIX_SPAWN_CLOEXEC_DEFAULT`, a process group each
  (cancel kills the group). clang gets `-isysroot <SDK>`, `-arch`,
  `-mios-version-min`, `-O`, `-g`, `-fobjc-arc`, `-Wall -Wextra`,
  `-Werror=unguarded-availability-new`, `-fvisibility=hidden`,
  `-ffile-prefix-map=<project>=.` and the `APELIN_*` defines, run in the
  project folder with relative sources. Signing is `ApelinCodeSign`, no ldid:
  byte for byte what `ldid -Hsha256 -S[entitlements]` writes. It is the one
  signer: the toolchain retarget (`Packages/ApelinToolchain`,
  `MachOImage.signed`) lays out its own slice but builds the blobs with the
  same `LdidStyleSignature` and `LdidEntitlements`, which Irisin's seven
  device fixtures there hold too; never a second copy. Script steps
  run with the bootstrap's own interpreter, in the project folder, as
  mobile; Confirm reviews them through the build digest before `buildStart`.
- **Its task events**: `stage {stage, product?}`, `log {line}`, `diagnostic`
  (a `ProjectDiagnostic`; clang and ld lines parsed to file, line, column,
  severity), `artifact` (a `BuildArtifact` with `path` — the deb, inside
  `~/Documents/wiki.qaq.apelin/Builds/` —, `projectID` and
  `packagingDigest`, which the host's ArtifactRegistry records), and a final `state` that, on
  success, also carries `artifactID`, `digest`, `buildID`, `packageID`,
  `version` and `bootstrap`.
- **The artifact** is registered at `~/Documents/wiki.qaq.apelin/Builds/artifacts/<artifactID>.json`
  (`ArtifactRecord`): the deb's path and `sha256:` digest, both description
  digests as built, the products with their digests and UUIDs, the dSYMs,
  the regular files and links the deb installs as dpkg lists them
  (`packageFiles`, fewest components first, at most 256), read back from
  the deb by both builds,
  and `loadCheck` (`BuildLoadCheck`: marker `ApelinLoaded <buildID>`,
  subsystem the package ID, the dylib and its filter plist — `<dylib name>.plist`
  beside it — logically and under this install root, the filter). The file
  is mobile's: `installPackage{artifactID, digest}` copies the deb to the
  host's private staging and refuses it unless the copy's digest is the one
  asked for.
- **The deb** is written by `DebPackageWriter`, never dpkg-deb: the logical
  layout through `PackageLayout`, `Depends` from `firmware (>= deployment
  target)`, `depends` and `dependsByBootstrap`, `Icon` after `Name` from
  `package.icon` (an https URL, none without it), maintainer scripts with
  `@PREFIX@`/`@ROOTFS@` filled and `sh -n` passing, `control.tar.gz`
  (`controlCompression = .gzip`, which the host reads) and `data.tar.zst`. ApelinDebArchive brings
  `libarchive.xcframework` into apelin-build, reviewed in `Licenses/`.
- **Workspace builds** (owner, 2026-10-23: an imported repository stays
  external and keeps its own build; it is never converted to a description).
  A workspace declares one script in its manifest, `"external": {script,
  interpreter?, arguments?}` (`ExternalBuildDeclaration` in ApelinProject:
  a regular file inside the project by canonical path, `sh` by default or
  bash, zsh, python3, perl, at most 32 one-line arguments, nothing else).
  `buildStart` on a workspace runs it in apelin-build (`ExternalBuild`): as
  mobile in the project, the bootstrap's interpreter, stdin closed, its own
  process group, 30 minutes at most (a cancel or the timeout kills the
  group), the output the build log; with the development environment
  shell_run gets and `APELIN_BUILD_ID`, `APELIN_BOOTSTRAP`,
  `APELIN_ARCHITECTURE`, `APELIN_PREFIX`, `APELIN_CONFIGURATION`,
  `APELIN_PROJECT_ROOT` and `APELIN_PACKAGE_DIR`, a fresh folder in
  `Builds/<projectID>/<buildID>/`. Exactly one regular `.deb` there, whose
  control names a Package, a Version and the bootstrap's Architecture,
  becomes the artifact (`ArtifactRecord` with `buildSystem: external`, no
  build digest, binding or template), reported by the same `artifact` and
  `state` events, so installPackage, removal, crash lookup and
  confirmLoaded work as for any build; Apelin neither compiles, signs nor
  packages for it. Its packaging digest is cut from the package
  (`apelin.external-packaging`: the control file but `Version`, every
  other control member's digest, each data member's path, kind and mode),
  so an install asks once and again only after one of those changes.
  confirmLoaded reads a workspace build's load check from its record (one
  dylib in MobileSubstrate's folder with its filter beside it). A
  workspace's `projectCheck` answers `buildSystem: external`, no digests,
  and passes when the declaration reads. Under Confirm the host lets an
  agent's workspace build through only by spending an approval the app
  gave that session for exactly it (`detail.externalBuild` {projectID,
  configuration, bootstrap?}, `AgentExternalBuildRules`): one approval
  builds once, never for the session, since the script runs whatever the
  repository holds. ManagedPackagePolicy still refuses installing over a
  package Apelin did not install. A workspace is distributed like any
  project (owner, 2026-10-24): a release build per bootstrap, its package
  exported from the distribution page. Having no description to check
  before, the release build reads the package it wrote
  (`DistributionCheck.packageFindings`) and reports `distribution.*`
  warnings: a `local.apelin.` identifier, a version already packaged for
  the target, a package other than the other target's latest release.
  apelin_project_check_distribution counts any check error as not ready and, for a
  workspace, notes that the build checks the package. Tested by
  `ExternalBuildTests` (the declaration, the script's environment, one
  package, the failures, the timeout, the release findings, a workspace
  rewritten as a description), the agent's
  `ExternalBuildToolTests` and the session host's approval checks.
- **Tested** by `make harness`: the schema fixtures and the reference
  implementation, `ApelinCodeSign` against ldid's own output
  (`Packages/ApelinFormats/Tests/ApelinCodeSignTests/Fixtures/build.sh`), and
  the tweak template built with Xcode's tools and iPhoneOS SDK into a
  roothide and a rootless deb read back by dpkg-deb, codesign and ldid. On a
  device: `Documents/Console/scripts/i3-chain.json` (create → check → build →
  install → confirmLoaded with `trigger: respring`; delete
  `Projects/I3 Chain Tweak` before running it again).
- **Distribution repository** (owner, 2026-10-25;
  `Operations/Distribution.swift`, `ApelinEnvironment/Distribution/`,
  `Apelind/Dispatch/DistributionHandler.swift`,
  `Apelin/Interface/Settings/Git/DistributionRepository*`). The user's own
  package repository: a GitHub repository of theirs that GitHub Actions
  indexes and GitHub Pages serves as an APT source
  (`https://<owner>.github.io/<name>/`), laid out after
  owngoal-dev/owngoal-packages trimmed to committed packages
  (`DistributionTemplate`: `debs/`, `depictions/`, `index.html`,
  `CydiaIcon.png` (Apelin's icon), `sileo-featured.json` (a file name
  Irisin reads too), `scripts/update-repository.sh` indexing `debs/` with
  apt-ftparchive and drawing the home page's QR code with qrencode for the
  address `configure-pages` answers, and
  `.github/workflows/update-repository.yml` building and deploying Pages
  on every push to the repository's branch). The home page is the
  repository's card as the app draws it, centred, with Open in Irisin…
  under it; everything the template writes points to Irisin alone (owner,
  2026-10-26: no Sileo or Zebra).
  apelin-environment serves it, holding the github.com sign-in: GitHub's
  API (`GitHubAPI`: the account, its own repositories, creating one, Pages
  with `build_type: workflow`) is called with that token, and the clone
  fetches and pushes with it as any remote does. Its clone is an ordinary
  workspace project, so its conversation maintains it with the file and
  git tools (the `apelin-package-repository` skill); the link is
  `Settings/distribution.json`, read only while its project is there.
  `distributionRepositoryCreate{name, owner?}` (a task: `creating`,
  `preparing`, `pushing`, `publishing`) makes a public repository — on the
  account, or in the organization `owner` names (`POST /orgs/<owner>/repos`),
  which the app asks for first when the account has any —, the project with the
  template, its first commit and push, then Pages, and links it; once
  GitHub has the repository a failure says Link finishes the setup.
  `distributionRepositoryLink{fullName}` (`fetching` first) takes the
  project whose origin it already is, else clones it into a new workspace
  — an empty repository is set up as a new one —, adds the template files
  it lacks without overwriting any, commits and pushes those, switches or
  turns on Pages and links it. With `overwrite` (Update Repository…, after
  a warning that it replaces them) it also replaces the files the template
  maintains (`DistributionTemplate.maintained`: the home page, README,
  icon, workflow and index script) whose bytes differ, by a rename over
  each, never through a link; packages, depictions and banners are left. A Pages refusal (a private repository on a
  free plan) is a warning; the repository is set up either way.
  `distributionPublish{files, digests?, repository?}` (`fetching`,
  `preparing`, `pushing`) takes `.deb` files under the data folder's
  `Builds/` (≤ 16, each ≤ 100 MB, which GitHub caps) and needs the
  github.com sign-in, fast-forwards the clone, copies each into the task's
  staging while it is hashed — a file whose bytes are not its `digests`
  entry (`sha256:<hex>`, one per file, else `badRequest`) is `conflict` —,
  names it from that copy's control file as
  `<Package>_<Version>_<Architecture>.deb` (the epoch's colon `%3a`, as
  dpkg-name spells it; two of one name `badRequest`) and judges every name
  in `debs/` — the same bytes again are skipped, other bytes under that
  name `conflict` — before the first goes in, so a refusal publishes none;
  then commits "Publish …" and pushes, a push made even when every package
  was there, which sends a commit an earlier push failed to. A
  `repository` that is not the one linked is `conflict`. The agent's
  apelin_package_publish (Agent sessions) sends both fields.
  `distributionRepositoryList{repositories}` answers the account, the link
  and, asking GitHub, the repositories it can push to, its own and its
  organizations', with those organizations (`/user/orgs`, which the `repo`
  scope may not fill, and every organization owner the list names);
  `distributionRepositoryUnlink` forgets the link only. Its card (Repository
  Card…, `Apelin/Interface/Settings/Git/RepositoryCard/`) is a badge the
  Camera scans to add the source in Irisin: icon, title, the source address,
  a QR code of `irisin://repository/add?url=<source address>` (Irisin's
  `IrisinLink`) and `@<owner>`, every line the body size in SF Rounded,
  bold or regular at half opacity, always light. Save writes it to Photos
  (`NSPhotoLibraryAddUsageDescription`); `…` opens the source in Irisin on
  this device (nothing under the card: an iPad's form sheet has no height
  for it), chooses the icon and edits the title, kept per repository in the
  app's defaults. The app's alone, but for a publish an agent's session
  may start as `AgentPublishRules` allows (CallerPolicy); their tasks are
  not resumed. Settings ▸ Git ▸
  Publishing and the GitHub welcome page create or link one; the
  distribution page's Publish to Repository (the release packages picked
  under Packages, both targets in one commit) and the build page's
  Distribute ▸ Publish to Repository publish verified packages, and with
  none linked open Settings at its Git page instead. Tested by
  `DistributionTests` (a fake
  GitHub and bare repositories on disk: create, link with a file of the
  user's kept and a branch-built site switched, an empty repository,
  publish once and refuse a changed package, a digest that differs and
  two of one name publishing nothing, an earlier commit pushed, the
  refusals); on a device by
  `Documents/Console/scripts/distribution.json` (refusals, unlink and a
  read of the star: nothing is written to GitHub).
  *Feedback* (owner, 2026-10-29; `Operations/Feedback.swift`,
  `ApelinEnvironment/Distribution/FeedbackService.swift`). `feedbackSend
  {title, body}` files a public issue on Apelin's own repository,
  `FeedbackRules.repository` (owngoal-dev/Apelin, never one a request
  names), with the same github.com sign-in (`GitHubAPI.createIssue`); one
  request, not a task. apelin-environment checks the text first, before
  the sign-in is read: a title of one line of at most 120 characters, a
  body of at most 16 KB, and none of the shapes `FeedbackRules` refuses —
  a token or key, a home or install path (mobile's home, the install root
  as the host gave it, roothide's `.jbroot-`, an app container), a local
  address or `.local` name, the device's own host name, a UDID, serial or
  MAC address — `badRequest` naming the kind, never quoting it. The check
  reads shapes and proves nothing; Strict showing the whole text is the
  safeguard. Below the body it writes the footer itself, "Sent with
  Apelin <version> (<build>) · iOS <version> · <bootstrap>", the version
  from `<install root>/Applications/Apelin.app/Info.plist` (`BoundedFile`)
  and no model, name or identifier. Without a sign-in, `denied` with
  reason `authenticationRequired`. The app's and the agent's, as
  `AgentFeedbackRules` lets it through. Tested by `FeedbackTests` and
  `FeedbackRulesTests`; the console's `distribution.json` sends an empty
  title, refused before anything reaches GitHub.
  An issue there is read and, when the signed-in account opened it,
  edited (owner, 2026-10-30): `feedbackRead {number}` answers {number,
  url, title, body, footer?, author, state, isAuthor}, the body split from
  the footer it ends with (`FeedbackRules.split`, `\n` or GitHub's `\r\n`);
  a pull request, or an issue GitHub moved elsewhere (its `html_url` not
  this repository's), is `notFound`. `feedbackEdit {number, title?, body?,
  expectedTitle, expectedBody}` checks only the fields that change
  (`FeedbackRules.editProblem`: the same shapes, a body ending in a
  footer refused, nothing changing refused) before the sign-in is read,
  refuses another account's issue `denied`, reads the issue again and
  writes nothing unless its title and body are still exactly the expected
  ones (`conflict`), so an edit the user made on GitHub meanwhile is never
  overwritten; then it `PATCH`es only those fields, the footer kept below
  the body as it was, never written again with this device's version.
  Answers {number, url, title, body}. Both the app's and the agent's.
  Tested by `FeedbackEditTests`; `distribution.json` reads issue 0 and
  edits a title to nothing, both refused before GitHub.
  *The star* (owner, 2026-10-29; `Apelin/Interface/Feedback/`). Once the
  reader has signed in with GitHub, builds that complete ask "Do You Like
  Apelin?" — "Please star us on GitHub. It helps us go further.", Maybe
  Later (下次一定) beside Star Now (立即标记) — and Star Now stars
  `FeedbackRules.repository` with that sign-in (`feedbackStar`,
  `PUT /user/starred/…` with an empty body), then says Thank You, or
  GitHub's refusal in a notice. `StarPromptState`, kept as JSON in the
  app's defaults, paces it: after ten builds, again ten builds after each
  Maybe Later, three times at most; Star Now ends it for good, whatever
  GitHub answers. `StarPrompt` counts only builds that complete while
  `gitSettings` names a github.com sign-in: each apelin_project_build
  result a conversation reads for the first time whose answer says
  `succeeded` (`CompletedBuilds`, so a reopened session's replay counts
  nothing again) and each distribution build. When an ask is due it reads
  `feedbackStarState` in the background (`GET /user/starred/…`, 404 being
  no star), at most once a day, and an account that has starred Apelin is
  never asked. While the app is in the background, an alert or a
  presentation is coming or going, the read fails or UIKit does not take
  the alert, it asks nothing and waits for a build on a later day. Both
  operations are the app's alone, no worker's (CallerPolicy), and the
  console refuses `feedbackStar` before sending it: a star on the
  reader's account comes only from their tap. Tested by `FeedbackTests`
  (the read, the empty PUT, the sign-in), the console's tests, and
  `CompletedBuildsCheck` and `StarPromptStateCheck` in the transcript
  harness.

### Product (decided 2026-10-16)

- **Toolchain**: no Apple binary is redistributed and no LLVM is built.
  The device fetches Apple's Command Line Tools package itself (no Xcode, no
  Apple ID), unpacks it and retargets the tools to iOS on the device — the
  platform, the flattened framework paths, the Swift shims, the signature.
  The tools being retargeted are macOS binaries, so that editing is our own
  code, not `vtool` or `install_name_tool`. Exporting a retargeted toolchain
  and importing one sent from elsewhere is a transfer file (`.apetc`,
  Decisions ▸ Transfer files), user to own device.
- **Swift** is in v1, optional at toolchain setup; templates default to ObjC.
- **SDK**: the Command Line Tools carry no iPhoneOS SDK. The SDK manager
  downloads one from `owngoal-dev/iOS-SDKs` — a detached fork of
  `xybp888/iOS-SDKs` we maintain and credit, one SDK per branch — or another
  source the user adds, or takes a file, identifies it from `SDKSettings.json`
  and its `.tbd` targets, and registers it. No Apelin package carries an SDK.
- **Git** is libgit2, built and kept as `Lakr233/libgit2.xcframework` the way
  `Lakr233/libarchive.xcframework` is.
- **Agent**: option C — the session host spawns `apelin-agent`, running as
  mobile and linking KWWKAgent; the app renders its structured events.
- **Credentials** live in the keychain, this device only, never synced, in
  Apelin's own items; nothing is shared with kk or `~/.kwwk`. Exporting a
  signed-in state comes later.
- **Approval** has three modes (owner, 2026-10-24). *Relaxed* runs everything.
  *Confirm* lets every
  edit inside the project through — never one in a git directory, which no
  mode writes —, plus a preset list of reads and commands
  (respring among them); any other system tool or binary is confirmed at
  every step. Under *Confirm*, a build or install whose build or packaging
  description matches the project's template runs without asking; a changed
  one is reviewed on its first run after each change, the approval bound to
  that description's digest and kept by the session host. A toolchain
  setup or an SDK import asks every time, and so does any conversation
  call that reaches another project, and so does deleting another project
  (owner, 2026-10-29), and so does publishing packages to the user's
  package repository (owner, 2026-10-29), and so does editing a feedback
  issue or opening an issue on a repository the user chose (owner,
  2026-10-30); none is ever granted for the
  session, and the host spends the one approval (owner, 2026-10-22). An
  MCP tool and an agent tool extension's tool ask at every call too,
  whatever the extension declares its risk to be; those two may be
  granted for the session.
  Switching a project's toolchain or SDK is a project edit. The UI and the
  agent call *Confirm* Strict (严格模式; owner, 2026-10-22); `ApprovalMode.confirm`
  and every stored or wire value keep the name.
  *Full* (完全) is Relaxed plus one thing: a `shell_run` as root runs without
  asking. A command as root (`shell_run` ▸ `asRoot`) is the one thing Relaxed
  and Strict both ask about, every time, on a card that says *Runs as root*;
  Approve on it is answered only after LocalAuthentication's
  `.deviceOwnerAuthentication` (Face ID, Touch ID or the passcode) passes, or
  the device has no passcode — Deny needs none —, and the host takes the
  decision only with the app's `ownerVerified`. A root command is never a
  preset and never granted for the session; the host runs it only in Full,
  or against one single-use approval bound to that exact command and
  directory as a *root* request (`detail.rootCommand`, never
  `detail.command`). Root is for a step of the user's task that needs uid
  0 (owner, 2026-10-30): a dependency install (`irisin-cli install --yes
  <id>`), irisin-cli's questions and `--dry-run --yes`, which Irisin answers
  only as root (apelin-package-dependencies skill), or another step only
  root can take — never the project's own build, install, removal or a
  respring, never to get around a refusal or an approval, never Apelin's,
  Irisin's or the bootstrap's own packages. The prompt has the agent say
  first what a root call runs and why, request root when the user asks it
  to, and, in every mode, Full included, make a change outside the
  project (deleting, overwriting or moving files, a system or bootstrap
  setting, a launch daemon, another package) only with the user's
  explicit go-ahead for exactly it. Switching into Full is a confirmation that
  says root will run without asking, plus the same owner check; leaving it
  asks nothing. The wire value is `full` and old stored values still decode;
  `ApprovalMode.asks` is true for Strict alone.
  *Ask Before Using the Screen* (owner, 2026-10-30: asked to
  report a problem upstream, an agent opened the issue page in Safari with
  `icli url open` and read the UI tree twice, never asking) is a setting
  beside the mode, on by default, that holds in all three: while on, the UI
  tree, every UI action and every `shell_run` that runs icli (or uikittools'
  `uiopen` or `uishoot`) ask on a card every time, whatever the presets or
  the icli subcommand, never granted for the session, and the host runs
  each only on the one approval given for exactly it. A request to do a
  task is no consent to open an app, read the screen or act on it: the
  prompt has the agent say what it will open, read or do and wait for the
  user's reply first. Off, those calls go as the mode says. Screenshots
  stay the conversation's rule (2026-10-29).
- **Install** always packages a deb and hands it to Irisin's daemon. irisind
  is changed to accept a peer by its entitlement and an executable under the
  jailbreak root or the system, not by Irisin's own path, and ships in a new
  Irisin release; Apelin depends on that version and installs through it
  from there on. No CLI, no symlinks into the load directory. Nothing in
  Apelin couples to the `apt` or `dpkg` binaries: both are on their way out.
- **Reuse before writing**: everything the five sibling apps already do comes
  across — iGhostVT's terminal, log viewing, Fila's binary parsing and its
  file-descriptor editing through the privileged process, Irisin's signing —
  taken as is where it fits and changed where it does not.
- **In v1**: everything that can be wired in, the terminal and git included.
  Not clangd: the editor is basic editing on Runestone (vendored,
  `Packages/Runestone`), with no completion, hints or jump-to-definition.
- **Projects** live in `~/Documents/wiki.qaq.apelin/Projects/<name>/`, nowhere
  else.
- **Diagnostics** use `owngoal-dev/icli` for everything it can do — logs,
  crash reports, screenshots, the UI tree and actions, respring — and gaps are
  filled in icli, not beside it. The package depends on the icli CLI too
  (`com.icli.icli (>= 0.10.0)`, from apt.owngoal.dev; owner, 2026-10-26),
  which the agent runs through shell_run as the `apelin-icli` skill says —
  dedicated tools first, mobile's commands only, `icli probe` (a
  JavaScriptCore script with Objective-C reflection, in process, read-only
  `api()`, no `proc.run` or `exit()`, never `probe repl`) to look into what
  the device has, and, when it is missing, asking the user to install it
  from `https://apt.owngoal.dev`.
- **Lists and rich text** follow FlowDown: ListViewKit, MarkdownView, Litext
  and DisplayLink. FlowDown is the owner's own code (Lakr233's Inhouse
  Code; owner, 2026-10-21), so it is brought across as it is, whatever
  its licence says; every file taken from it starts with the two lines
  `// Lakr233's Inhouse Code, from FlowDown.` and
  `// I CAN DO WHAT THE FUCK I WANT.`
- **Every package** — the IDE, each development extension, each agent tool
  extension — ships as a rootless and a roothide deb in our repository
  index.
- **Packages**: the IDE is one package and depends on no injection framework.
  The development environment ships as extensions — app, tweak, command-line
  tool and preference bundle support — that the IDE package recommends, so
  they come by default and removing one is not an error. The tweak extension
  depends on an injection framework. Templates from OwnGoal's open-source
  template repositories reach the extensions by a file convention, and the
  app discovers extensions and templates at launch.
- **Not in v1**: source packages (later, when a user links their GitHub, the
  app manages the repository instead), and DCRM in any form.
- **Milestone 1 is the whole chain end to end**: the toolchain set up on the
  device, the SDK manager (download, check, register), project checks, the
  extensions with their templates, then build, sign, package, install through
  Irisin, respring and confirm the tweak loaded. The UI covers daemon access,
  project management and install, on iPhone and iPad with a standard sidebar
  split view, borrowing the five-field apps' designs — a privileged process
  handing back a file descriptor for editing among them.

