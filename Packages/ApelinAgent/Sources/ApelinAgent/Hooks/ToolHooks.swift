import ApelinCore
import CoreFoundation
import Darwin
import Foundation
import os

// FORK-PERSONALISATION: hook vòng đời công cụ (owner, 09/12/2026)
//
// The user's own shell commands around a tool call, read from
// `~/Documents/wiki.qaq.apelin/Settings/hooks.json`. No file, or one that
// does not parse, means no hook at all and the session behaves exactly as it
// did before. The agent never writes that file: the file tools refuse the
// folder (`ToolHooks.protects`), and only the user edits it.
//
// Hooks run at six moments: as the session opens and closes (`sessionStart`,
// `sessionEnd`), around a run's model call (`preModel`, `postModel`), and
// around one tool call (`preTool`, `postTool`). A `preTool` hook guards the
// call: a non-zero exit refuses it and the hook's own output is the tool's
// result, and a hook that fails to run — it ran past its limit, or it could
// not be started — refuses it too when the hook's `onFailure` is `block`,
// while the default `continue` lets the call go on with the failure noted.
// Exit 0 lets the call go on with the hook's output beside the result. A
// `postTool` hook runs after the tool and its output is added to the result.
// Every other event only reports: its hook's words are logged, and nothing is
// refused.
//
// The command runs as the worker's own user (mobile), in the project, with
// `APELIN_TOOL`, `APELIN_PROJECT`, `APELIN_CWD` and `APELIN_TOOL_INPUT` (a
// read-only JSON file of the call) in its environment. `APELIN_HOOKS_ACTIVE`
// marks the child, so nothing it starts runs a hook again.

/// One hook as the file writes it.
public struct ToolHook: Sendable, Equatable {
    public enum Event: String, Sendable, CaseIterable {
        /// The session opens, and once it closes.
        case sessionStart
        case sessionEnd
        /// Before a run asks the model, and after the run's turn has ended.
        case preModel
        case postModel
        /// Before one tool call runs, and once it has finished.
        case preTool
        case postTool

        /// Whether this event runs before the thing it names. Only a
        /// `preTool` hook can refuse what it guards, so only its failure
        /// blocks; the other events only report.
        var runsBefore: Bool {
            self == .preTool || self == .preModel
        }
    }

    /// What a `preTool` hook's own failure does to the call — it ran past its
    /// limit, or it could not be started. A non-zero exit is the hook
    /// answering, not failing, and refuses the call either way.
    public enum OnFailure: String, Sendable, CaseIterable {
        /// The call goes on, and the result says the hook did not finish.
        case `continue`
        /// The call is refused, as a non-zero exit refuses it.
        case block
    }

    public var event: Event
    /// A tool name, or `*` for every tool. A session or model hook names no
    /// tool, so only `*` reaches it.
    public var tool: String
    /// Run with `sh -c`.
    public var command: String
    public var timeoutSeconds: Int
    public var enabled: Bool
    /// What this hook failing to run does to a `preTool`. Ignored by the
    /// other events, which only report.
    public var onFailure: OnFailure

    public func matches(_ name: String) -> Bool {
        tool == "*" || tool == name
    }
}

/// `Settings/hooks.json`, decoded.
public struct ToolHookConfiguration: Sendable, Equatable {
    public static let none = ToolHookConfiguration(hooks: [])
    public static let defaultTimeoutSeconds = 10
    public static let maximumTimeoutSeconds = 60
    /// As much of a hook's output as one result carries.
    public static let maximumOutputBytes = 64 * 1024

    public var hooks: [ToolHook]

    public func hooks(for event: ToolHook.Event, tool name: String) -> [ToolHook] {
        hooks.filter { $0.enabled && $0.event == event && $0.matches(name) }
    }
}

/// Where the file lives and what it says.
public enum ToolHookFile {
    private static let log = Logger(subsystem: "wiki.qaq.apelin.agent", category: "hooks")

    public static func folder(for dataRoot: ApelinDataRoot) -> URL {
        dataRoot.url.appendingPathComponent("Settings", isDirectory: true)
    }

    public static func url(for dataRoot: ApelinDataRoot) -> URL {
        folder(for: dataRoot).appendingPathComponent("hooks.json")
    }

    /// The file's hooks; a missing file is no hooks, and one that does not
    /// parse is no hooks and one log line — never a session that dies.
    public static func read(at url: URL) -> ToolHookConfiguration {
        guard FileManager.default.fileExists(atPath: url.path) else { return .none }
        guard let data = try? Data(contentsOf: url) else {
            log.error("tool hooks: \(url.path, privacy: .public) could not be read; no hook runs")
            return .none
        }
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entries = root["hooks"] as? [Any]
        else {
            log.error("tool hooks: \(url.path, privacy: .public) does not hold a hooks list; no hook runs")
            return .none
        }
        var hooks: [ToolHook] = []
        for entry in entries {
            guard let entry = entry as? [String: Any],
                  let event = (entry["event"] as? String).flatMap(ToolHook.Event.init(rawValue:)),
                  let command = (entry["command"] as? String)?
                  .trimmingCharacters(in: .whitespacesAndNewlines),
                  !command.isEmpty
            else { continue }
            let tool = (entry["tool"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "*"
            let timeout = (entry["timeoutSeconds"] as? NSNumber)?.intValue
                ?? ToolHookConfiguration.defaultTimeoutSeconds
            hooks.append(ToolHook(
                event: event,
                tool: tool,
                command: command,
                timeoutSeconds: min(ToolHookConfiguration.maximumTimeoutSeconds, max(1, timeout)),
                enabled: (entry["enabled"] as? Bool) ?? true,
                onFailure: (entry["onFailure"] as? String)
                    .flatMap(ToolHook.OnFailure.init(rawValue:)) ?? .continue,
            ))
        }
        return ToolHookConfiguration(hooks: hooks)
    }
}

/// The hooks one session may run: where its data folder is, and the install
/// root whose shell a command runs with.
public struct ToolHooks: Sendable {
    /// A session with no data folder (the Mac tests) runs no hook.
    public static let none = ToolHooks(dataRoot: nil, installRoot: nil)

    /// The app's preference domain and the key the Settings switch writes.
    public static let preferencesDomain = "wiki.qaq.apelin"
    public static let enabledKey = "agent.toolHooks"

    // FORK-PERSONALISATION: hook vòng đời công cụ (owner, 09/12/2026)
    /// A lifecycle hook's words — a session opening or closing, or a run
    /// before or after the model — reach the model nowhere, so they are
    /// written to the system log (`apelin_log_read`) rather than dropped.
    private static let log = Logger(subsystem: "wiki.qaq.apelin.agent", category: "hooks")

    let dataRoot: ApelinDataRoot?
    let installRoot: String?

    public init(dataRoot: ApelinDataRoot?, installRoot: String?) {
        self.dataRoot = dataRoot
        self.installRoot = installRoot
    }

    public var fileURL: URL? {
        dataRoot.map { ToolHookFile.url(for: $0) }
    }

    /// `Settings/`, the folder the agent's own file tools never write.
    public var settingsFolderPath: String? {
        dataRoot.map { ToolHookFile.folder(for: $0).path }
    }

    // MARK: - The switch

    /// Whether hooks run at all: the app's Settings switch, on unless the
    /// user turned it off. Read on every call, so a change reaches a session
    /// that is already running.
    public static func isSwitchedOn() -> Bool {
        _ = CFPreferencesAppSynchronize(preferencesDomain as CFString)
        if let value = CFPreferencesCopyAppValue(enabledKey as CFString, preferencesDomain as CFString) as? NSNumber {
            return value.boolValue
        }
        // cfprefsd may keep another app's domain from an unrelated process;
        // the file it is kept in is mobile's too, and this process is mobile.
        let path = NSHomeDirectory() + "/Library/Preferences/\(preferencesDomain).plist"
        if let values = NSDictionary(contentsOfFile: path), let value = values[enabledKey] as? NSNumber {
            return value.boolValue
        }
        return true
    }

    // MARK: - The tools the agent must not write

    /// Whether `path` (project-relative or absolute) is `Settings/` or
    /// inside it: the one folder the agent's file tools refuse, so no tool
    /// call can write a hook that then approves itself.
    public func protects(_ path: String, projectRoot: String) -> Bool {
        guard let folder = settingsFolderPath else { return false }
        let trimmed = path.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        let absolute = trimmed.hasPrefix("/")
            ? trimmed
            : (projectRoot as NSString).appendingPathComponent(trimmed)
        let resolved = CanonicalPath.resolve(folder) ?? folder
        guard let canonical = Self.canonical(absolute) else {
            return absolute == resolved || absolute.hasPrefix(resolved + "/")
        }
        return CanonicalPath.isCanonical(canonical, inside: resolved)
    }

    // MARK: - Running

    /// What one event's hooks said.
    public struct Outcome: Sendable {
        /// A `preTool` hook refused the call: the tool must not run.
        public var blocked = false
        /// Sentences added to the tool's result, in the order they were made.
        public var notes: [String] = []

        public var isEmpty: Bool {
            !blocked && notes.isEmpty
        }

        public static let none = Outcome()
    }

    /// Runs the hooks of `event` that `tool` matches and says what they did.
    /// Never throws: a hook's failure is a note, not a broken session.
    ///
    /// A `preTool` hook guards the call: one that exits non-zero refuses it
    /// (`Outcome.blocked`), and one that fails to run — it ran past its
    /// limit, or it could not be started — refuses it too when the hook's
    /// `onFailure` is `block`, while the default `continue` lets the call go
    /// on with the failure noted. Every other event only reports: its hook's
    /// words are notes, and nothing is refused.
    public func fire(
        _ event: ToolHook.Event,
        tool: String,
        toolInput: String,
        projectRoot: String,
        workingDirectory: String,
        cancelled: @escaping @Sendable () -> Bool = { false },
    ) async -> Outcome {
        guard let dataRoot, !Self.recursionActive, Self.isSwitchedOn() else { return .none }
        let configuration = ToolHookFile.read(at: ToolHookFile.url(for: dataRoot))
        let hooks = configuration.hooks(for: event, tool: tool)
        guard !hooks.isEmpty else { return .none }

        let input = Self.writeInput(
            toolInput,
            event: event,
            tool: tool,
            projectRoot: projectRoot,
            workingDirectory: workingDirectory,
        )
        defer {
            if let input { try? FileManager.default.removeItem(at: input.deletingLastPathComponent()) }
        }
        var variables = [
            "APELIN_TOOL": tool,
            "APELIN_PROJECT": projectRoot,
            "APELIN_CWD": workingDirectory,
            "APELIN_HOOK_EVENT": event.rawValue,
            "APELIN_HOOKS_ACTIVE": "1",
        ]
        if let input { variables["APELIN_TOOL_INPUT"] = input.path }

        var outcome = Outcome()
        for hook in hooks {
            if cancelled() { break }
            let result = await Self.run(
                hook,
                installRoot: installRoot,
                environment: variables,
                cancelled: cancelled,
            )
            let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            let said = output.isEmpty ? "The hook printed nothing." : output
            if !event.runsBefore {
                outcome.notes.append(Self.reportNote(event, result, said: said))
                continue
            }
            if result.timedOut || !result.started {
                let why = result.timedOut
                    ? "ran past its \(hook.timeoutSeconds) s limit and was stopped"
                    : "could not be started"
                if event == .preTool, hook.onFailure == .block {
                    outcome.blocked = true
                    outcome.notes.append(
                        "Blocked by a preTool hook that \(why): the tool did not run.\n\(said)",
                    )
                    break
                }
                outcome.notes.append("The \(event.rawValue) hook \(why); the call went on.")
                continue
            }
            if result.status == 0 {
                if !output.isEmpty {
                    outcome.notes.append("The \(event.rawValue) hook said:\n\(output)")
                }
                continue
            }
            // A non-zero exit is the hook's own answer, not a failure to run.
            if event == .preTool {
                outcome.blocked = true
                outcome.notes.append(
                    "Blocked by a preTool hook (it exited with status \(result.status)): the tool did not run.\n\(said)",
                )
                break
            }
            outcome.notes.append("The \(event.rawValue) hook exited with status \(result.status):\n\(said)")
        }
        Self.logOutcome(outcome, event: event, tool: tool)
        return outcome
    }

    /// What a reporting hook said — one that runs after the step it watches,
    /// or as the session opens or closes, and so can refuse nothing.
    private static func reportNote(_ event: ToolHook.Event, _ result: RunResult, said: String) -> String {
        if result.timedOut {
            return event == .postTool
                ? "The postTool hook ran past its limit and was stopped; the tool had already finished."
                : "The \(event.rawValue) hook ran past its limit and was stopped."
        }
        let status = result.status == 0 ? "" : " (exit status \(result.status))"
        return "The \(event.rawValue) hook said\(status):\n\(said)"
    }

    /// Writes what the hooks of an event said, or refused, to the system log.
    /// For a lifecycle event — a session opening or closing, or a run before
    /// or after the model — nothing else carries the words to anyone, so they
    /// are logged (`apelin_log_read`) rather than dropped.
    private static func logOutcome(_ outcome: Outcome, event: ToolHook.Event, tool: String) {
        guard !outcome.isEmpty else { return }
        let words = outcome.notes.joined(separator: " ")
        log.notice(
            "tool hooks \(event.rawValue, privacy: .public) \(tool.isEmpty ? "*" : tool, privacy: .public): \(words, privacy: .public)",
        )
    }

    // MARK: - The child

    private struct RunResult: Sendable {
        var status: Int32
        var timedOut: Bool
        var output: String
        /// Whether the hook really started. A hook that could not be started
        /// is a failure to run, not a refusal, whatever status it reports.
        var started = true
    }

    /// Hooks of a hook's own children never run: the mark travels with the
    /// environment, so a command a hook starts inherits it.
    private static var recursionActive: Bool {
        ProcessInfo.processInfo.environment["APELIN_HOOKS_ACTIVE"] != nil
    }

    private static func run(
        _ hook: ToolHook,
        installRoot: String?,
        environment: [String: String],
        cancelled: @escaping @Sendable () -> Bool,
    ) async -> RunResult {
        let inherited = Self.environment
        let shell = ToolHookShell.path(installRoot: installRoot, environment: inherited)
        return await Task.detached(priority: .utility) {
            Self.execute(hook, shell: shell, inherited: inherited, overrides: environment, cancelled: cancelled)
        }.value
    }

    private static func execute(
        _ hook: ToolHook,
        shell: String,
        inherited: [String: String],
        overrides: [String: String],
        cancelled: @Sendable () -> Bool,
    ) -> RunResult {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("apelin-hook-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let output = folder.appendingPathComponent("output")
        // The hook runs in the project; a shell that cannot get there gives up
        // rather than run somewhere the user did not mean.
        let script = "cd \"$APELIN_PROJECT\" 2>/dev/null || exit 125\n" + hook.command

        var actions: posix_spawn_file_actions_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else {
            return RunResult(status: 127, timedOut: false, output: "the hook could not be started", started: false)
        }
        defer { posix_spawn_file_actions_destroy(&actions) }
        _ = posix_spawn_file_actions_addopen(&actions, 1, output.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        _ = posix_spawn_file_actions_adddup2(&actions, 1, 2)

        var variables = inherited
        for (key, value) in overrides { variables[key] = value }
        let entries = variables.map { "\($0.key)=\($0.value)" }
        var pid: pid_t = 0
        let spawned: Int32 = withCStrings([shell, "-c", script]) { argv in
            withCStrings(entries) { envp in
                posix_spawn(&pid, shell, &actions, nil, argv, envp)
            }
        }
        guard spawned == 0 else {
            return RunResult(
                status: 127,
                timedOut: false,
                output: "the hook could not be started: \(String(cString: strerror(spawned)))",
                started: false,
            )
        }

        var status: Int32 = 0
        let deadline = Date().addingTimeInterval(TimeInterval(hook.timeoutSeconds))
        var timedOut = false
        while true {
            let waited = waitpid(pid, &status, WNOHANG)
            if waited == pid { break }
            if waited < 0, errno != EINTR { break }
            if cancelled() {
                kill(pid, SIGKILL)
                _ = waitpid(pid, &status, 0)
                timedOut = true
                break
            }
            if Date() >= deadline {
                kill(pid, SIGKILL)
                _ = waitpid(pid, &status, 0)
                timedOut = true
                break
            }
            usleep(20_000)
        }
        let code: Int32 = (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
        return RunResult(status: code, timedOut: timedOut, output: readOutput(output))
    }

    private static func readOutput(_ url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: ToolHookConfiguration.maximumOutputBytes + 1)) ?? Data()
        guard data.count <= ToolHookConfiguration.maximumOutputBytes else {
            let cut = data.prefix(ToolHookConfiguration.maximumOutputBytes)
            return String(decoding: cut, as: UTF8.self)
                + "\n(its output was cut at \(ToolHookConfiguration.maximumOutputBytes) bytes)"
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func writeInput(
        _ toolInput: String,
        event: ToolHook.Event,
        tool: String,
        projectRoot: String,
        workingDirectory: String,
    ) -> URL? {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("apelin-hook-input-\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else {
            return nil
        }
        var object: [String: Any] = [
            "event": event.rawValue,
            "tool": tool,
            "project": projectRoot,
            "cwd": workingDirectory,
        ]
        if let arguments = try? JSONSerialization.jsonObject(with: Data(toolInput.utf8)) {
            object["arguments"] = arguments
        } else {
            object["arguments"] = toolInput
        }
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        else {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
        let file = folder.appendingPathComponent("tool-input.json")
        guard (try? data.write(to: file, options: .atomic)) != nil else {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
        return file
    }

    // MARK: - Helpers

    // FORK-PERSONALISATION: hook vòng đời công cụ (owner, 09/12/2026)
    // The environment the app itself runs with: what a hook's shell inherits.
    // Read through Foundation rather than walking C `environ`, whose pointer
    // type differs between SDKs and does not build as an optional.
    private static let environment: [String: String] = ProcessInfo.processInfo.environment

    private static func canonical(_ path: String) -> String? {
        if let real = CanonicalPath.resolve(path) { return real }
        let parent = (path as NSString).deletingLastPathComponent
        guard parent != path, let realParent = CanonicalPath.resolve(parent) else { return nil }
        return (realParent as NSString).appendingPathComponent((path as NSString).lastPathComponent)
    }

    private static func withCStrings<T>(
        _ strings: [String],
        _ body: (UnsafePointer<UnsafeMutablePointer<CChar>?>) -> T,
    ) -> T {
        var pointers = strings.map { strdup($0) }
        pointers.append(nil)
        defer { for pointer in pointers { free(pointer) } }
        return pointers.withUnsafeBufferPointer { body($0.baseAddress!) }
    }
}

/// The shell a hook's command runs with: the bootstrap's own `sh`, then one
/// on the worker's `PATH`, then `/bin/sh`.
enum ToolHookShell {
    static func path(installRoot: String?, environment: [String: String]) -> String {
        var candidates: [String] = []
        if let installRoot {
            candidates += ["\(installRoot)/bin/sh", "\(installRoot)/usr/bin/sh"]
        }
        // The worker itself lives in the bootstrap (`<root>/usr/libexec/...`),
        // so its own path says where the bootstrap's shell is, even when the
        // shell is not on its PATH.
        if let executable = Bundle.main.executableURL?.resolvingSymlinksInPath().path {
            var folder = (executable as NSString).deletingLastPathComponent
            for _ in 0 ..< 5 {
                candidates.append(folder + "/bin/sh")
                candidates.append(folder + "/usr/bin/sh")
                let parent = (folder as NSString).deletingLastPathComponent
                guard parent != folder, !parent.isEmpty else { break }
                folder = parent
            }
        }
        let search = (environment["PATH"] ?? ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
        for folder in search {
            candidates.append(folder + "/sh")
        }
        for folder in search {
            candidates.append(folder + "/bash")
        }
        candidates += ["/bin/sh", "/var/jb/bin/sh", "/usr/bin/sh"]
        for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate) {
            return candidate
        }
        return "/bin/sh"
    }
}
