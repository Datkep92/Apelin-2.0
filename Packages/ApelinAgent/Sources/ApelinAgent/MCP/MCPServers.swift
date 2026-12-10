import Foundation
import KWWKAgent
import KWWKMCP

/// An MCP server the session may use, over one of two transports: HTTP
/// (streamable HTTP, through KWWKMCP) or stdio (a child process this project
/// runs itself, `MCPStdio.swift`).
///
/// Header values may hold a token, so this value is never written into the
/// session directory.
public struct MCPServerConfiguration: Sendable, Hashable {
    /// How the session talks to the server.
    public enum Transport: Sendable, Hashable {
        /// Streamable HTTP, through KWWKMCP.
        case http(url: URL, headers: [String: String])
        /// A command run as a child process, spoken to over stdin/stdout.
        /// iOS has no `/bin/sh`, so `command` is the executable itself and
        /// `arguments` are its own.
        case stdio(command: String, arguments: [String], environment: [String: String])
    }

    public var name: String
    public var transport: Transport
    public var description: String?

    /// The HTTP address, when this is an HTTP server.
    public var url: URL? {
        if case let .http(url, _) = transport { return url }
        return nil
    }

    /// The HTTP headers, when this is an HTTP server.
    public var headers: [String: String] {
        if case let .http(_, headers) = transport { return headers }
        return [:]
    }

    /// The command, when this is a stdio server.
    public var command: String? {
        if case let .stdio(command, _, _) = transport { return command }
        return nil
    }

    public init(name: String, url: URL, headers: [String: String] = [:], description: String? = nil) throws {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            throw ToolArgumentError("MCP server \(name) must use http or https")
        }
        try Self.validate(name)
        self.name = name
        self.transport = .http(url: url, headers: headers)
        self.description = description
    }

    /// A stdio server: `command` is the executable to run, `arguments` are
    /// its own, and `environment` is added to this process's before it runs.
    public init(
        name: String,
        command: String,
        arguments: [String] = [],
        environment: [String: String] = [:],
        description: String? = nil,
    ) throws {
        try Self.validate(name)
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ToolArgumentError("MCP server \(name) needs a command to run")
        }
        self.name = name
        self.transport = .stdio(command: trimmed, arguments: arguments, environment: environment)
        self.description = description
    }

    private static func validate(_ name: String) throws {
        guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) else {
            throw ToolArgumentError("MCP server name may use letters, digits, _ and -")
        }
    }

    /// The KWWKMCP configuration, for an HTTP server.
    var kwwkConfig: MCPServerConfig? {
        guard case let .http(url, headers) = transport else { return nil }
        return MCPServerConfig(name: name, transport: .http(url: url, headers: headers), description: description)
    }
}

/// Everything a session holds for its MCP servers: the HTTP manager KWWKMCP
/// runs, the stdio servers this project runs itself, and the tools of both.
/// `shutdown` stops the two, and the session calls it as it closes.
struct MCPConnection {
    var manager: MCPManager?
    var stdio: MCPStdioCoordinator?
    var tools: [AgentTool] = []

    func shutdown() async {
        await manager?.shutdown()
        await stdio?.stopAll()
    }
}

/// Connects the configured servers and hands back their tools. Every MCP
/// tool is a system tool to the approval gate: a server's own description of
/// a tool is never a reason to let it through.
enum MCPBridge {
    static func connect(
        _ servers: [MCPServerConfiguration],
        dataRoot: ApelinDataRoot? = nil,
        timeout: TimeInterval = 15,
    ) async -> MCPConnection {
        // FORK-PERSONALISATION: máy chủ MCP khai báo trong Cài đặt (owner, 2026-12-10)
        // The servers the reader declared on the Settings page, read as the
        // session opens, beside any the caller passes.
        var configured = servers
        if let dataRoot {
            configured += MCPServerFile.read(at: MCPServerFile.url(for: dataRoot))
        }
        guard !configured.isEmpty else { return MCPConnection() }
        var connection = MCPConnection()
        let http = configured.compactMap(\.kwwkConfig)
        if !http.isEmpty {
            let manager = MCPManager(
                configs: http,
                clientName: "Apelin",
                clientVersion: "1",
            )
            await manager.start()
            _ = await manager.waitForStartup(timeout: timeout)
            connection.manager = manager
            connection.tools = await manager.tools().map(\.tool)
        }
        let stdio = configured.filter { $0.command != nil }
        if !stdio.isEmpty {
            let coordinator = MCPStdioCoordinator(limits: MCPStdioLimits(startupTimeout: timeout))
            connection.stdio = coordinator
            connection.tools += await coordinator.start(stdio)
        }
        return connection
    }
}
