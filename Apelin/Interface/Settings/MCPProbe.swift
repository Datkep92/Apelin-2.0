import Darwin
import Foundation

// FORK-PERSONALISATION: máy chủ MCP khai báo trong Cài đặt (owner, 2026-12-10)
/// What a test of one MCP server found: the tools it named, or why it could
/// not be reached. One of the two is always set.
struct MCPProbeResult: Sendable {
    var tools: [String] = []
    var error: String?

    var ok: Bool { error == nil }
}

/// A failure the probe itself found, worded for the reader.
struct MCPProbeError: LocalizedError, Sendable {
    var message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}

/// Reaches one MCP server the way the session will — the `initialize`
/// handshake, then `tools/list` — and reports the tools it names or the
/// failure it gave. An http server goes through `URLSession` (MCP's
/// streamable HTTP); a local program is started as a child process and spoken
/// to over its stdin and stdout, exactly as `MCPStdio.swift` runs one in the
/// agent. The app and the worker link no shared MCP client, so this is the
/// app's own small copy, kept to the two requests a test needs.
enum MCPProbe {
    /// The `initialize` params, the protocol version and client the agent's
    /// own stdio client sends (`MCPStdio.swift`).
    static let initializeParams =
        #"{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"Apelin","version":"1"}}"#

    static func test(_ record: MCPServerRecord, timeout: TimeInterval = 15) async -> MCPProbeResult {
        switch record.kind {
        case .http:
            guard let url = record.address else {
                return MCPProbeResult(error: "The address must begin with http:// or https://.")
            }
            return await HTTPProbe.run(url: url, timeout: timeout)
        case .stdio:
            guard let program = record.program else {
                return MCPProbeResult(error: "A local program is needed to run.")
            }
            return await StdioProbe.run(program: program, arguments: record.arguments, timeout: timeout)
        }
    }
}

// MARK: - HTTP

/// The streamable HTTP transport: a POST per JSON-RPC message, the answer
/// either a JSON body or an event stream. The `Mcp-Session-Id` a server
/// hands back is carried on the next request, so a server that keeps one is
/// reached the same way the session reaches it.
private enum HTTPProbe {
    private struct Answer {
        var sessionID: String?
        var error: String?
        var tools: [String] = []
    }

    static func run(url: URL, timeout: TimeInterval) async -> MCPProbeResult {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout + 5
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        do {
            let initialized = try await exchange(
                session, url: url, sessionID: nil, id: 1,
                method: "initialize", params: MCPProbe.initializeParams, timeout: timeout,
            )
            if let error = initialized.error { return MCPProbeResult(error: "initialize: \(error)") }

            // Tell the server the handshake is done; it answers with nothing.
            _ = try? await exchange(
                session, url: url, sessionID: initialized.sessionID, id: nil,
                method: "notifications/initialized", params: nil, timeout: timeout,
            )

            let listed = try await exchange(
                session, url: url, sessionID: initialized.sessionID, id: 2,
                method: "tools/list", params: "{}", timeout: timeout,
            )
            if let error = listed.error { return MCPProbeResult(error: "tools/list: \(error)") }
            return MCPProbeResult(tools: listed.tools)
        } catch {
            return MCPProbeResult(error: (error as? LocalizedError)?.errorDescription ?? "\(error)")
        }
    }

    /// One JSON-RPC message and its answer. `id` nil is a notification, which
    /// is sent and not waited on.
    private static func exchange(
        _ session: URLSession,
        url: URL,
        sessionID: String?,
        id: Int?,
        method: String,
        params: String?,
        timeout: TimeInterval,
    ) async throws -> Answer {
        var body = #"{"jsonrpc":"2.0""#
        if let id { body += #","id":\#(id)"# }
        body += #","method":\#(Self.quote(method))"#
        if let params { body += #","params":\#(params)"# }
        body += "}"

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let sessionID { request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id") }
        request.httpBody = Data(body.utf8)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw MCPProbeError("The server's answer was not HTTP.")
        }
        var answer = Answer()
        answer.sessionID = http.value(forHTTPHeaderField: "Mcp-Session-Id")
        if http.statusCode >= 400 {
            let text = String(decoding: data.prefix(400), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw MCPProbeError("HTTP \(http.statusCode)\(text.isEmpty ? "" : ": \(text)")")
        }
        guard let wanted = id else { return answer }

        let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? ""
        for message in messages(data: data, contentType: contentType) {
            guard let object = try? JSONSerialization.jsonObject(with: Data(message.utf8)) as? [String: Any],
                  (object["id"] as? NSNumber)?.intValue == wanted
            else { continue }
            if let error = object["error"] as? [String: Any] {
                answer.error = error["message"] as? String ?? "no reason given"
                return answer
            }
            let result = object["result"] as? [String: Any]
            if let tools = result?["tools"] as? [[String: Any]] {
                answer.tools = tools.compactMap { $0["name"] as? String }
            }
            return answer
        }
        throw MCPProbeError("The server did not answer the \(method) request.")
    }

    /// The JSON-RPC messages a body holds: one JSON object, or the `data:`
    /// payloads of an event stream.
    private static func messages(data: Data, contentType: String) -> [String] {
        let text = String(decoding: data, as: UTF8.self)
        guard contentType.contains("text/event-stream") else {
            return text.isEmpty ? [] : [text]
        }
        var out: [String] = []
        var payload: [String] = []
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if line.isEmpty {
                if !payload.isEmpty {
                    out.append(payload.joined(separator: "\n"))
                    payload = []
                }
                continue
            }
            guard line.hasPrefix("data:") else { continue }
            var value = String(line.dropFirst(5))
            if value.hasPrefix(" ") { value.removeFirst() }
            payload.append(value)
        }
        if !payload.isEmpty { out.append(payload.joined(separator: "\n")) }
        return out
    }

    private static func quote(_ text: String) -> String {
        "\"" + text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

// MARK: - stdio

/// The local program transport: the command started with its stdin and
/// stdout wired to pipes, spoken to over newline-terminated JSON-RPC. It
/// borrows the shape of `MCPStdio.swift` — the program found the same way,
/// its stderr on /dev/null, and a timeout on every answer — without the
/// session's tool wrapping, since a test only needs the two requests.
private enum StdioProbe {
    static func run(program: String, arguments: [String], timeout: TimeInterval) async -> MCPProbeResult {
        await Task.detached(priority: .userInitiated) {
            Child(program: program, arguments: arguments, timeout: timeout).call()
        }.value
    }

    private final class Child {
        private let program: String
        private let arguments: [String]
        private let timeout: TimeInterval
        private var input: Int32 = -1
        private var output: Int32 = -1
        private var pid: pid_t = 0
        private var pending: [UInt8] = []
        private var nextID = 1

        init(program: String, arguments: [String], timeout: TimeInterval) {
            self.program = program
            self.arguments = arguments
            self.timeout = timeout
        }

        func call() -> MCPProbeResult {
            do {
                try spawn()
            } catch {
                return MCPProbeResult(error: readable(error))
            }
            defer { terminate() }
            do {
                _ = try request(method: "initialize", params: MCPProbe.initializeParams)
                try write(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
                let result = try request(method: "tools/list", params: "{}")
                return MCPProbeResult(tools: tools(in: result))
            } catch {
                return MCPProbeResult(error: readable(error))
            }
        }

        // MARK: The requests

        private func request(method: String, params: String) throws -> Any {
            let id = nextID
            nextID += 1
            try write(#"{"jsonrpc":"2.0","id":\#(id),"method":\#(Self.quote(method)),"params":\#(params)}"#)
            let deadline = Date().addingTimeInterval(timeout)
            var noise = 0
            while true {
                let line = try readLine(deadline: deadline)
                guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
                    noise += 1
                    if noise > 256 { throw MCPProbeError("The program is not answering in JSON-RPC.") }
                    continue
                }
                guard (object["id"] as? NSNumber)?.intValue == id else { continue }
                if let error = object["error"] as? [String: Any] {
                    let message = error["message"] as? String ?? "no reason given"
                    throw MCPProbeError("The program refused the call: \(message)")
                }
                return object["result"] ?? NSNull()
            }
        }

        private func tools(in result: Any) -> [String] {
            guard let fields = result as? [String: Any],
                  let items = fields["tools"] as? [[String: Any]]
            else { return [] }
            return items.compactMap { $0["name"] as? String }
        }

        // MARK: The pipes

        private func write(_ line: String) throws {
            guard input >= 0 else { throw MCPProbeError("The program is not running.") }
            let bytes = Array((line + "\n").utf8)
            var offset = 0
            while offset < bytes.count {
                let written = bytes.withUnsafeBytes { buffer in
                    Darwin.write(input, buffer.baseAddress!.advanced(by: offset), bytes.count - offset)
                }
                if written < 0 {
                    if errno == EINTR { continue }
                    throw MCPProbeError("The program could not be written to.")
                }
                offset += written
            }
        }

        private func readLine(deadline: Date) throws -> String {
            while true {
                if let index = pending.firstIndex(of: 0x0A) {
                    let line = String(decoding: pending[0..<index], as: UTF8.self)
                    pending.removeSubrange(0...index)
                    return line
                }
                let remaining = deadline.timeIntervalSinceNow
                guard remaining > 0 else { throw MCPProbeError("The program did not answer in time.") }
                guard output >= 0 else { throw MCPProbeError("The program is not running.") }
                var descriptor = pollfd(fd: output, events: Int16(POLLIN), revents: 0)
                let milliseconds = Int32(clamping: max(1, min(Int(remaining * 1000), 60_000)))
                let ready = poll(&descriptor, 1, milliseconds)
                if ready == 0 { throw MCPProbeError("The program did not answer in time.") }
                if ready < 0 {
                    if errno == EINTR { continue }
                    throw MCPProbeError("The program could not be read.")
                }
                var buffer = [UInt8](repeating: 0, count: 4096)
                let count = Darwin.read(output, &buffer, buffer.count)
                if count == 0 { throw MCPProbeError("The program stopped.") }
                if count < 0 {
                    if errno == EINTR || errno == EAGAIN { continue }
                    throw MCPProbeError("The program could not be read.")
                }
                pending.append(contentsOf: buffer[0..<count])
                if pending.count > 4 * 1024 * 1024 {
                    throw MCPProbeError("The program sent too much.")
                }
            }
        }

        // MARK: The process

        private func spawn() throws {
            var inputPipe: [Int32] = [0, 0]
            var outputPipe: [Int32] = [0, 0]
            guard pipe(&inputPipe) == 0, pipe(&outputPipe) == 0 else {
                throw MCPProbeError("The program could not be started.")
            }
            var actions: posix_spawn_file_actions_t?
            posix_spawn_file_actions_init(&actions)
            defer { posix_spawn_file_actions_destroy(&actions) }
            posix_spawn_file_actions_adddup2(&actions, inputPipe[0], 0)
            posix_spawn_file_actions_adddup2(&actions, outputPipe[1], 1)
            posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)

            let executable = Self.resolve(program)
            let argv = [executable] + arguments
            let environment = ProcessInfo.processInfo.environment.map { "\($0.key)=\($0.value)" }
            var child: pid_t = 0
            let status = withCStrings(argv) { argv in
                withCStrings(environment) { envp in
                    posix_spawn(&child, executable, &actions, nil, argv, envp)
                }
            }
            close(inputPipe[0])
            close(outputPipe[1])
            guard status == 0, child > 0 else {
                close(inputPipe[1])
                close(outputPipe[0])
                throw MCPProbeError("The program could not be started: \(executable)")
            }
            pid = child
            input = inputPipe[1]
            output = outputPipe[0]
        }

        /// Asks the program to end, then kills it, then reaps it, so nothing
        /// is left behind whatever it does with SIGTERM.
        private func terminate() {
            if pid > 0 {
                kill(pid, SIGTERM)
                var status: Int32 = 0
                var reaped = false
                for _ in 0 ..< 10 {
                    if waitpid(pid, &status, WNOHANG) == pid {
                        reaped = true
                        break
                    }
                    usleep(20_000)
                }
                if !reaped {
                    kill(pid, SIGKILL)
                    _ = waitpid(pid, &status, 0)
                }
            }
            if input >= 0 { close(input) }
            if output >= 0 { close(output) }
        }

        /// The path to run: the command itself when it names one, otherwise
        /// the first PATH directory that holds it — the same rule
        /// `MCPStdio.swift` uses. A command nothing holds is returned as
        /// given, so `posix_spawn` reports the real failure.
        private static func resolve(_ command: String) -> String {
            if command.contains("/") { return command }
            let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
            for directory in path.split(separator: ":") where !directory.isEmpty {
                let candidate = (String(directory) as NSString).appendingPathComponent(command)
                if access(candidate, X_OK) == 0 { return candidate }
            }
            return command
        }

        private static func quote(_ text: String) -> String {
            "\"" + text
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }

        private func readable(_ error: Error) -> String {
            (error as? LocalizedError)?.errorDescription ?? "\(error)"
        }
    }
}

/// Duplicates `strings` as C strings for `posix_spawn`, freeing them after.
private func withCStrings<T>(_ strings: [String], _ body: (UnsafePointer<UnsafeMutablePointer<CChar>?>) -> T) -> T {
    var pointers = strings.map { strdup($0) }
    pointers.append(nil)
    defer { pointers.forEach { free($0) } }
    return pointers.withUnsafeBufferPointer { body($0.baseAddress!) }
}
