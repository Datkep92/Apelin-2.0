import Darwin
import Foundation
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif

public struct SubprocessResult: Sendable {
    public var command: String
    public var status: Int32
    public var standardOutput: String
    public var standardError: String
    public var timedOut: Bool

    public var succeeded: Bool {
        status == 0 && !timedOut
    }

    /// Why a command that was expected to work did not, in one line for the
    /// model: the exit status and the first line the tool complained with.
    public var failureDescription: String {
        if timedOut { return "\(command) did not finish in time" }
        let complaint = Formats.lines(of: standardError).first { !$0.isEmpty } ?? ""
        return complaint.isEmpty ? "\(command) exited with status \(status)" : "\(command) exited with status \(status): \(complaint)"
    }
}

/// Running another program from this one. Foundation's `Process` is not part
/// of iOS, so this is `posix_spawn` with stdout and stderr going to temporary
/// files: no pipe can fill up and deadlock a tool that is being watched.
public enum Subprocess {
    /// Where the bootstrap's own programs are. The extension is installed at
    /// `<prefix>/usr/libexec/apelin/agent-tools/`, so its own path names the
    /// prefix it belongs to; the guesses after it cover a build run from a
    /// scratch folder.
    public static var bootstrapPrefix: String? {
        guard let executable = Bundle.main.executablePath,
              let marker = executable.range(of: "/usr/libexec/apelin/")
        else { return nil }
        return String(executable[executable.startIndex ..< marker.lowerBound])
    }

    public static func searchDirectories() -> [String] {
        var directories: [String] = []
        func add(_ directory: String) {
            if !directory.isEmpty, !directories.contains(directory) {
                directories.append(directory)
            }
        }
        if let prefix = bootstrapPrefix {
            for name in ["usr/bin", "usr/sbin", "bin", "usr/local/bin"] {
                add("\(prefix)/\(name)")
            }
        }
        for name in ["/var/jb/usr/bin", "/var/jb/usr/sbin", "/var/jb/bin"] {
            add(name)
        }
        // roothide's bootstrap lives under a preboot folder whose name changes
        // between boots; the same rule the build scripts use finds it.
        if let preboots = try? FileManager.default.contentsOfDirectory(atPath: "/private/preboot") {
            for preboot in preboots.sorted() {
                let base = "/private/preboot/\(preboot)"
                guard let entries = try? FileManager.default.contentsOfDirectory(atPath: base) else { continue }
                for entry in entries where entry.hasPrefix("dopamine-") || entry.hasPrefix("procursus") {
                    let bootstrap = entry.hasPrefix("procursus") ? "\(base)/\(entry)" : "\(base)/\(entry)/procursus"
                    add("\(bootstrap)/usr/bin")
                }
            }
        }
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for entry in path.split(separator: ":") {
                add(String(entry))
            }
        }
        for name in ["/usr/bin", "/bin", "/usr/sbin", "/sbin", "/usr/local/bin"] {
            add(name)
        }
        return directories
    }

    /// The absolute path of a program, or nil when this process cannot find it.
    public static func which(_ name: String) -> String? {
        if name.contains("/") {
            let file = Paths.info(name)
            return file.isRegularFile && file.isExecutable ? name : nil
        }
        for directory in searchDirectories() {
            let candidate = "\(directory)/\(name)"
            if Paths.info(candidate).isExecutable, Paths.isRegularFile(candidate) {
                return candidate
            }
        }
        return nil
    }

    /// A tool this extension cannot work without, or an error that says what
    /// to install rather than that something failed.
    public static func require(_ name: String) throws -> String {
        guard let path = which(name) else {
            throw ToolFailure("\(name) is not installed on this device; this tool needs it in the bootstrap's PATH", code: .toolFailed)
        }
        return path
    }

    public static func run(
        _ executable: String,
        _ arguments: [String],
        timeout: TimeInterval = 30,
        workingDirectory: String? = nil
    ) throws -> SubprocessResult {
        func temporaryFile() throws -> String {
            let directory = NSTemporaryDirectory()
            let name = "apelin-tool-\(UUID().uuidString)"
            let path = (directory as NSString).appendingPathComponent(name)
            guard FileManager.default.createFile(atPath: path, contents: nil) else {
                throw ToolFailure("cannot make a temporary file in \(directory)", code: .toolFailed)
            }
            return path
        }

        let outputPath = try temporaryFile()
        let errorPath = try temporaryFile()
        defer {
            try? FileManager.default.removeItem(atPath: outputPath)
            try? FileManager.default.removeItem(atPath: errorPath)
        }

        var actions = posix_spawn_file_actions_t(nil as OpaquePointer?)
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, outputPath, O_WRONLY | O_TRUNC, 0o600)
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, errorPath, O_WRONLY | O_TRUNC, 0o600)
        posix_spawn_file_actions_addclose(&actions, STDIN_FILENO)

        var argv: [UnsafeMutablePointer<CChar>?] = ([executable] + arguments).map { strdup($0) }
        argv.append(nil)
        defer {
            for pointer in argv where pointer != nil {
                free(pointer)
            }
        }

        var pid: pid_t = 0
        let started = posix_spawn(&pid, executable, &actions, nil, argv, environ)
        guard started == 0 else {
            throw ToolFailure("cannot start \(executable): \(String(cString: strerror(started)))", code: .toolFailed)
        }

        let deadline = Date().addingTimeInterval(timeout)
        var status: Int32 = 0
        var timedOut = false
        while true {
            let waited = waitpid(pid, &status, WNOHANG)
            if waited == pid { break }
            if waited < 0 {
                throw ToolFailure("waiting for \(executable) failed: \(String(cString: strerror(errno)))", code: .toolFailed)
            }
            if Date() >= deadline {
                timedOut = true
                kill(pid, SIGKILL)
                var ignored: Int32 = 0
                waitpid(pid, &ignored, 0)
                break
            }
            usleep(10_000)
        }

        func read(_ path: String) -> String {
            guard let data = FileManager.default.contents(atPath: path) else { return "" }
            return Output.clamp(String(decoding: data, as: UTF8.self))
        }

        let exitStatus = timedOut ? -1 : (status & 0x7F) == 0 ? (status >> 8) & 0xFF : status & 0x7F
        return SubprocessResult(
            command: ([executable] + arguments).joined(separator: " "),
            status: exitStatus,
            standardOutput: read(outputPath),
            standardError: read(errorPath),
            timedOut: timedOut
        )
    }
}