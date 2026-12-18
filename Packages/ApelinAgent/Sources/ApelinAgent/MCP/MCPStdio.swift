// FORK-PERSONALISATION: MCP transport stdio — the server as a child process,
// spoken to over stdin/stdout, beside the HTTP transport (owner, 2026-12-10).
import CoreFoundation
import Darwin
import Foundation
import KWWKAgent
import KWWKAI

/// What one stdio MCP server is held to, so a server that hangs, floods or
/// answers rubbish cannot hold a whole turn open.
struct MCPStdioLimits: Sendable {
    /// How long the server has to come up and answer `initialize` and
    /// `tools/list`.
    var startupTimeout: TimeInterval = 20
    /// How long one `tools/call` may take.
    var callTimeout: TimeInterval = 60
    /// The most one JSON-RPC message may carry, in bytes. A longer one is not
    /// read further.
    var maximumBytes = 1024 * 1024
    /// How many answers that are not JSON-RPC are read before the server is
    /// treated as unwell and stopped.
    var maximumNoiseLines = 256
}

/// A stdio MCP server's failure, as the tool result the model reads.
struct MCPStdioError: Error, LocalizedError, Sendable {
    var message: String
    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? {
        message
    }
}

/// A JSON value read from a server's answer, kept as this file's own type so
/// nothing here has to know kwwk's JSONValue and its decoder.
enum MCPValue: Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([MCPValue])
    case object([String: MCPValue])

    /// The value `text` holds, or nil when it is not JSON at all.
    static func parse(_ text: String) -> MCPValue? {
        guard let any = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed]) else {
            return nil
        }
        return MCPValue(any)
    }

    init(_ any: Any) {
        switch any {
        case is NSNull:
            self = .null
        case let text as String:
            self = .string(text)
        case let number as NSNumber:
            // `true` and `1` are both NSNumbers; CoreFoundation is what tells
            // them apart.
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else {
                let value = number.doubleValue
                if value.rounded() == value, abs(value) < 9_007_199_254_740_992, let integer = Int(exactly: value) {
                    self = .int(integer)
                } else {
                    self = .double(value)
                }
            }
        case let items as [Any]:
            self = .array(items.map { MCPValue($0) })
        case let fields as [String: Any]:
            self = .object(fields.mapValues { MCPValue($0) })
        default:
            self = .null
        }
    }

    var stringValue: String? {
        if case let .string(value) = self { return value }
        return nil
    }

    var boolValue: Bool? {
        if case let .bool(value) = self { return value }
        return nil
    }

    var intValue: Int? {
        if case let .int(value) = self { return value }
        return nil
    }

    var objectValue: [String: MCPValue]? {
        if case let .object(value) = self { return value }
        return nil
    }

    /// The value as kwwk's JSON, which a tool's parameter schema travels as.
    var schema: JSONValue {
        switch self {
        case .null: .null
        case let .bool(value): .bool(value)
        case let .int(value): .int(value)
        case let .double(value): .double(value)
        case let .string(value): .string(value)
        case let .array(items): .array(items.map(\.schema))
        case let .object(fields): .object(fields.mapValues(\.schema))
        }
    }

    /// The value as JSON text, for an answer that is not the shape expected.
    var json: String {
        switch self {
        case .null: "null"
        case let .bool(value): value ? "true" : "false"
        case let .int(value): String(value)
        case let .double(value): String(value)
        case let .string(value): MCPStdioServer.quote(value)
        case let .array(items): "[" + items.map(\.json).joined(separator: ",") + "]"
        case let .object(fields):
            "{" + fields.map { "\(MCPStdioServer.quote($0.key)):\($0.value.json)" }.joined(separator: ",") + "}"
        }
    }
}

/// One stdio MCP server, run as a child process this file starts itself and
/// speaks JSON-RPC to over the child's stdin and stdout. `discoverTools` runs
/// the process once and stops it again, so the session keeps only the tool
/// list; the process that answers calls is started on the first call of one
/// of that server's tools and stopped when the session closes.
actor MCPStdioServer {
    /// One tool a server offers, as its own `tools/list` names it.
    struct Tool: Sendable {
        /// The server's own name for it, which `tools/call` sends back.
        var name: String
        var description: String?
        /// The parameter schema the model sees.
        var schema: JSONValue
        /// The name the model calls: `mcp__<server>__<tool>`.
        var callName: String
    }

    /// A running child, with the ends this process keeps.
    private struct Child {
        var pid: pid_t
        /// The write end of the child's stdin.
        var input: Int32
        /// The read end of the child's stdout.
        var output: Int32
    }

    private let name: String
    private let command: String
    private let arguments: [String]
    private let environment: [String: String]
    private let limits: MCPStdioLimits

    private var child: Child?
    /// Bytes read from the child that do not yet make a whole line.
    private var pending: [UInt8] = []
    private var nextID = 1
    private var closed = false

    private static let closing = MCPStdioError("the conversation is closing")
    private static let notRunning = MCPStdioError("the MCP server is not running")

    init(
        name: String,
        command: String,
        arguments: [String],
        environment: [String: String],
        limits: MCPStdioLimits,
    ) {
        self.name = name
        self.command = command
        self.arguments = arguments
        self.environment = environment
        self.limits = limits
    }

    /// The server's tool list, taken through a process that is stopped again:
    /// after this, nothing runs until one of the tools is called.
    func discoverTools() async throws -> [Tool] {
        guard !closed else { throw Self.closing }
        try await start()
        defer { stop() }
        let result = try await request(method: "tools/list", params: "{}", timeout: limits.startupTimeout)
        return Self.tools(in: result, server: name)
    }

    /// One `tools/call`, starting the server on this first need and keeping
    /// it until the session closes.
    func call(_ tool: String, arguments: JSONValue) async throws -> AgentToolResult {
        guard !closed else { throw Self.closing }
        try await start()
        let params = "{\"name\":\(Self.quote(tool)),\"arguments\":\(arguments.canonicalJSON)}"
        let result = try await request(method: "tools/call", params: params, timeout: limits.callTimeout)
        return try Self.result(from: result)
    }

    /// Stops the running process, if any: the child is asked to end, then
    /// killed, and reaped so nothing is left behind. The child is left in
    /// this process's own group, so it goes with the session host if that
    /// goes, rather than becoming an orphan.
    func stop() {
        guard let child else { return }
        self.child = nil
        pending.removeAll()
        Self.terminate(child)
    }

    /// The session is closing: no later call is taken, and the process stops.
    func close() {
        closed = true
        stop()
    }

    /// The tool, as the agent calls it. The server is started on the call,
    /// never before, and the process is shared by every tool of that server.
    nonisolated func agentTool(_ tool: Tool, serverDescription: String?) -> AgentTool {
        let server = self
        var parts: [String] = []
        if let description = tool.description, !description.isEmpty {
            parts.append(description)
        }
        var origin = "From \(name), a local MCP server started on demand as a child process on this device."
        if let serverDescription, !serverDescription.isEmpty {
            origin = "\(serverDescription)\n" + origin
        }
        parts.append(origin)
        return AgentTool(
            name: tool.callName,
            label: tool.callName,
            description: parts.joined(separator: "\n\n"),
            parameters: tool.schema,
        ) { _, arguments, cancellation, _ in
            try await ToolRunner.untilCancelled(cancellation) {
                try await server.call(tool.name, arguments: arguments)
            }
        }
    }

    // MARK: - The process

    /// Starts the child if it is not running, and performs the MCP handshake.
    private func start() async throws {
        guard child == nil else { return }
        let spawned = try spawn()
        child = spawned
        pending.removeAll()
        do {
            let initialization = """
            {"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"Apelin","version":"1"}}
            """
            _ = try await request(method: "initialize", params: initialization, timeout: limits.startupTimeout)
            try write("{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}")
        } catch {
            stop()
            throw error
        }
    }

    /// One request, and the answer of the same id. Anything else the child
    /// sends meanwhile — a notification, an answer to something already
    /// stopped — is read past; a flood of rubbish stops the server.
    private func request(method: String, params: String, timeout: TimeInterval) async throws -> MCPValue {
        let id = nextID
        nextID += 1
        try write("{\"jsonrpc\":\"2.0\",\"id\":\(id),\"method\":\(Self.quote(method)),\"params\":\(params)}")
        let deadline = DispatchTime.now() + .milliseconds(Int((timeout * 1000).rounded()))
        var noise = 0
        while true {
            let line = try readLine(deadline: deadline)
            guard let fields = MCPValue.parse(line)?.objectValue else {
                noise += 1
                if noise > limits.maximumNoiseLines {
                    stop()
                    throw MCPStdioError("\(name)'s MCP server is not answering in JSON-RPC")
                }
                continue
            }
            guard fields["id"]?.intValue == id else { continue }
            if let error = fields["error"]?.objectValue {
                let message = error["message"]?.stringValue ?? "no reason given"
                throw MCPStdioError("\(name)'s MCP server refused the call: \(message)")
            }
            return fields["result"] ?? .null
        }
    }

    /// Writes one JSON-RPC message, newline-terminated as the stdio transport
    /// requires.
    private func write(_ line: String) throws {
        guard let child else { throw Self.notRunning }
        let bytes = Array((line + "\n").utf8)
        var offset = 0
        while offset < bytes.count {
            let written = bytes.withUnsafeBytes { buffer in
                Darwin.write(child.input, buffer.baseAddress!.advanced(by: offset), bytes.count - offset)
            }
            if written < 0 {
                if errno == EINTR { continue }
                stop()
                throw MCPStdioError("\(name)'s MCP server could not be written to")
            }
            offset += written
        }
    }

    /// One newline-terminated line from the child's stdout, or an error: the
    /// wait runs out, the child ends, or the line grows past what one answer
    /// is allowed to be. Every one of those stops the server first.
    private func readLine(deadline: DispatchTime) throws -> String {
        while true {
            if let index = pending.firstIndex(of: 0x0A) {
                let line = String(decoding: pending[0..<index], as: UTF8.self)
                pending.removeSubrange(0...index)
                return line
            }
            guard let child else { throw Self.notRunning }
            let now = DispatchTime.now()
            let remaining = deadline.uptimeNanoseconds > now.uptimeNanoseconds
                ? deadline.uptimeNanoseconds - now.uptimeNanoseconds
                : 0
            if remaining == 0 {
                stop()
                throw MCPStdioError("\(name)'s MCP server did not answer in time")
            }
            var descriptor = pollfd(fd: child.output, events: Int16(POLLIN), revents: 0)
            let milliseconds = Int32(clamping: max(1, min(remaining / 1_000_000, 60_000)))
            let ready = poll(&descriptor, 1, milliseconds)
            if ready == 0 {
                stop()
                throw MCPStdioError("\(name)'s MCP server did not answer in time")
            }
            if ready < 0 {
                if errno == EINTR { continue }
                stop()
                throw MCPStdioError("\(name)'s MCP server could not be read")
            }
            var buffer = [UInt8](repeating: 0, count: 4096)
            let count = read(child.output, &buffer, buffer.count)
            if count == 0 {
                stop()
                throw MCPStdioError("\(name)'s MCP server stopped")
            }
            if count < 0 {
                if errno == EINTR || errno == EAGAIN { continue }
                stop()
                throw MCPStdioError("\(name)'s MCP server could not be read")
            }
            pending.append(contentsOf: buffer[0..<count])
            if pending.firstIndex(of: 0x0A) == nil, pending.count > limits.maximumBytes {
                stop()
                throw MCPStdioError("\(name)'s MCP server sent a message over \(limits.maximumBytes >> 20) MB")
            }
        }
    }

    /// Starts the command with its stdin and stdout wired to pipes and its
    /// stderr on /dev/null, and returns the ends this process keeps. iOS has
    /// no `/bin/sh`, so the command is the executable itself, found on PATH
    /// when it names no path.
    private func spawn() throws -> Child {
        var input: [Int32] = [0, 0]
        var output: [Int32] = [0, 0]
        guard pipe(&input) == 0, pipe(&output) == 0 else {
            throw MCPStdioError("\(name)'s MCP server could not be started")
        }
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attributes)
        }
        posix_spawn_file_actions_adddup2(&actions, input[0], 0)
        posix_spawn_file_actions_adddup2(&actions, output[1], 1)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        var everySignal = sigset_t()
        var noSignal = sigset_t()
        sigfillset(&everySignal)
        sigemptyset(&noSignal)
        posix_spawnattr_setsigdefault(&attributes, &everySignal)
        posix_spawnattr_setsigmask(&attributes, &noSignal)
        let flags = Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK)
        posix_spawnattr_setflags(&attributes, flags)

        let environment = environmentVariables()
        let executable = Self.resolve(command, environment: environment)
        let argv = [executable] + arguments
        var pid: pid_t = 0
        let status = withCStrings(argv) { argv in
            withCStrings(environment) { envp in
                posix_spawn(&pid, executable, &actions, &attributes, argv, envp)
            }
        }
        Darwin.close(input[0])
        Darwin.close(output[1])
        guard status == 0, pid > 0 else {
            Darwin.close(input[1])
            Darwin.close(output[0])
            throw MCPStdioError("\(name)'s MCP server could not be started: \(executable)")
        }
        return Child(pid: pid, input: input[1], output: output[0])
    }

    /// The child's environment: this process's, with the server's own over
    /// it, so a command that needs PATH has one.
    private func environmentVariables() -> [String] {
        var values = ProcessInfo.processInfo.environment
        for (key, value) in environment {
            values[key] = value
        }
        if values["PATH"] == nil {
            values["PATH"] = "/usr/bin:/bin:/usr/local/bin:/usr/sbin:/sbin"
        }
        return values.map { "\($0.key)=\($0.value)" }
    }

    /// Asks the child to end, then kills it, then reaps it: a process that
    /// ignores SIGTERM still goes, and no zombie is left.
    private static func terminate(_ child: Child) {
        kill(child.pid, SIGTERM)
        var status: Int32 = 0
        for _ in 0 ..< 10 {
            if waitpid(child.pid, &status, WNOHANG) == child.pid {
                Darwin.close(child.input)
                Darwin.close(child.output)
                return
            }
            usleep(20_000)
        }
        kill(child.pid, SIGKILL)
        _ = waitpid(child.pid, &status, 0)
        Darwin.close(child.input)
        Darwin.close(child.output)
    }

    /// The path to run: `command` itself when it names one, otherwise the
    /// first PATH directory that holds it. A command nothing holds is
    /// returned as given, so `posix_spawn` reports the real failure.
    private static func resolve(_ command: String, environment: [String]) -> String {
        if command.contains("/") {
            return command
        }
        let path = environment.first { $0.hasPrefix("PATH=") }.map { String($0.dropFirst(5)) }
            ?? "/usr/bin:/bin"
        for directory in path.split(separator: ":") where !directory.isEmpty {
            let candidate = (String(directory) as NSString).appendingPathComponent(command)
            if access(candidate, X_OK) == 0 {
                return candidate
            }
        }
        return command
    }

    // MARK: - Answers

    /// The tool list of a `tools/list` answer.
    private static func tools(in result: MCPValue, server: String) -> [Tool] {
        guard case let .array(items)? = result.objectValue?["tools"] else { return [] }
        var tools: [Tool] = []
        for item in items {
            guard case let .object(fields) = item, let name = fields["name"]?.stringValue else { continue }
            let callName = callName(server: server, tool: name)
            guard !callName.isEmpty else { continue }
            let fallback = MCPValue.object(["type": .string("object"), "properties": .object([:])])
            let schema = (fields["inputSchema"] ?? fallback).schema
            tools.append(Tool(
                name: name,
                description: fields["description"]?.stringValue,
                schema: schema,
                callName: callName,
            ))
        }
        return tools
    }

    /// A `tools/call` answer as the tool result the model reads. A server's
    /// own error is thrown, so the call is marked as failed.
    private static func result(from result: MCPValue) throws -> AgentToolResult {
        guard case let .object(fields) = result else {
            return AgentToolResult(content: [.text(TextContent(text: result.json))])
        }
        var blocks: [ToolResultBlock] = []
        if case let .array(items)? = fields["content"] {
            for item in items {
                guard case let .object(block) = item else { continue }
                switch block["type"]?.stringValue {
                case "text":
                    if let text = block["text"]?.stringValue {
                        blocks.append(.text(TextContent(text: text)))
                    }
                case "image":
                    if let data = block["data"]?.stringValue, let mimeType = block["mimeType"]?.stringValue {
                        blocks.append(.image(ImageContent(data: data, mimeType: mimeType)))
                    }
                default:
                    break
                }
            }
        }
        if fields["isError"]?.boolValue == true {
            let text = blocks.compactMap { block -> String? in
                if case let .text(content) = block { return content.text }
                return nil
            }.joined(separator: "\n")
            throw MCPStdioError(text.isEmpty ? "the MCP tool failed" : text)
        }
        if blocks.isEmpty {
            blocks = [.text(TextContent(text: result.json))]
        }
        return AgentToolResult(content: blocks)
    }

    /// The model-facing name of a tool: `mcp__<server>__<tool>`, as kwwk
    /// spells an MCP tool, both parts made safe for every provider.
    private static func callName(server: String, tool: String) -> String {
        String(("mcp__" + safe(server) + "__" + safe(tool)).prefix(64))
    }

    /// Whether any of `names` is a tool of `server`, however either transport
    /// spelled the server's name.
    static func offersTool(_ names: [String], server: String) -> Bool {
        let prefixes = ["mcp__" + safe(server) + "__", "mcp__" + server.lowercased() + "__"]
        return names.contains { name in prefixes.contains { name.lowercased().hasPrefix($0) } }
    }

    /// A name as a provider takes it: lowercase letters, digits and single
    /// underscores, with no underscore at either end.
    private static func safe(_ name: String) -> String {
        var out = ""
        var lastWasSeparator = false
        for character in name.lowercased() {
            if character.isASCII, character.isLetter || character.isNumber {
                out.append(character)
                lastWasSeparator = false
            } else if !out.isEmpty, !lastWasSeparator {
                out.append("_")
                lastWasSeparator = true
            }
        }
        while out.hasSuffix("_") {
            out.removeLast()
        }
        return out
    }

    /// One string as JSON text.
    static func quote(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }
}

/// The stdio MCP servers of one agent session. Each is reached once as the
/// session opens, to take its tool list, and its process is stopped again;
/// the process that answers calls starts on the first call and all of them
/// are closed when the session closes.
actor MCPStdioCoordinator {
    private var servers: [MCPStdioServer] = []
    private let limits: MCPStdioLimits

    init(limits: MCPStdioLimits) {
        self.limits = limits
    }

    /// Builds the tools of the configured stdio servers, all of them at once.
    /// A server that cannot be reached within `seconds` contributes nothing
    /// and does not stop the session.
    func start(_ configurations: [MCPServerConfiguration], within seconds: TimeInterval) async -> [AgentTool] {
        var started: [(MCPServerConfiguration, MCPStdioServer, Task<[AgentTool]?, Never>)] = []
        for configuration in configurations {
            guard case let .stdio(command, arguments, environment) = configuration.transport else { continue }
            let server = MCPStdioServer(
                name: configuration.name,
                command: command,
                arguments: arguments,
                environment: environment,
                limits: limits,
            )
            servers.append(server)
            let discovery = Task { () -> [AgentTool]? in
                await MCPBridge.bounded(seconds) { () -> [AgentTool] in
                    do {
                        return try await server.discoverTools().map { tool in
                            server.agentTool(tool, serverDescription: configuration.description)
                        }
                    } catch {
                        NSLog("apelin-agent: MCP server %@ could not be reached: %@", configuration.name, String(describing: error))
                        return []
                    }
                }
            }
            started.append((configuration, server, discovery))
        }
        // Read in the declared order: the tool list must not depend on which
        // server answered first.
        var tools: [AgentTool] = []
        for (_, _, discovery) in started {
            tools += await discovery.value ?? []
        }
        return tools
    }

    /// The session is closing: every server's process stops.
    func stopAll() async {
        for server in servers {
            await server.close()
        }
        servers = []
    }
}

/// Duplicates `strings` as C strings for `posix_spawn`, freeing them after.
private func withCStrings<T>(_ strings: [String], _ body: (UnsafePointer<UnsafeMutablePointer<CChar>?>) -> T) -> T {
    var pointers = strings.map { strdup($0) }
    pointers.append(nil)
    defer { pointers.forEach { free($0) } }
    return pointers.withUnsafeBufferPointer { body($0.baseAddress!) }
}
