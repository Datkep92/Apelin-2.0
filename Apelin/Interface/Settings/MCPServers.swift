import ApelinCore
import Foundation

// FORK-PERSONALISATION: máy chủ MCP khai báo trong Cài đặt (owner, 2026-12-10)
/// One external tool server (MCP) the agent may use, as the Settings page
/// writes it and the agent reads it back. Two transports are offered: an
/// http(s) address, reached over MCP's streamable HTTP (KWWKMCP), or a local
/// program run as a child process with its own arguments, spoken to over
/// stdin/stdout (`MCPStdio.swift`).
///
/// The declarations live in `Settings/mcp.json`, the folder `hooks.json`
/// shares, which the agent's own file tools never write: only the reader
/// changes a server here. A session reads the file as it opens
/// (`MCPBridge.connect` in ApelinAgent), so a change reaches the next chat
/// you open, not one already running.
struct MCPServerRecord: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        /// Streamable HTTP, at an http(s) address.
        case http
        /// A local program, run as a child process on this device.
        case stdio
    }

    /// The identity the app keeps so a row can be edited in place. The agent
    /// ignores it; the file's other keys are the ones it reads.
    var id: String
    var name: String
    var detail: String
    var kind: Kind
    var url: String
    var command: String
    var arguments: [String]
    var enabled: Bool

    init(
        id: String = UUID().uuidString,
        name: String = "",
        detail: String = "",
        kind: Kind = .http,
        url: String = "",
        command: String = "",
        arguments: [String] = [],
        enabled: Bool = true,
    ) {
        self.id = id
        self.name = name
        self.detail = detail
        self.kind = kind
        self.url = url
        self.command = command
        self.arguments = arguments
        self.enabled = enabled
    }

    /// The name rule `MCPServerConfiguration` itself enforces: letters,
    /// digits, `_` and `-`, and never empty. A name that breaks it is one the
    /// agent would skip, so the editor refuses it first.
    static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
    }

    /// The address a `http` server carries, or nil when it is blank or not
    /// http(s).
    var address: URL? {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https"
        else { return nil }
        return url
    }

    /// The program a `stdio` server runs, or nil when it is blank.
    var program: String? {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The one line a row shows under the name: the reader's description when
    /// they gave one, else the address or the program and its arguments.
    var subtitle: String {
        if !detail.isEmpty { return detail }
        switch kind {
        case .http: return url
        case .stdio: return ([command] + arguments).joined(separator: " ")
        }
    }
}

/// The saved MCP servers, read from and written to `Settings/mcp.json`. The
/// file is the one place a server is declared; nothing else in the app keeps
/// a copy, so the page and the agent always agree on what is there.
enum MCPServers {
    static var folder: URL {
        DataFolder.app.root.appendingPathComponent("Settings", isDirectory: true)
    }

    static var file: URL {
        folder.appendingPathComponent("mcp.json")
    }

    /// The file's own shape, so the written JSON is one object with a
    /// `servers` list — the same shape the agent's `MCPServerFile` reads.
    private struct Document: Codable {
        var servers: [MCPServerRecord]
    }

    static var all: [MCPServerRecord] {
        get {
            guard let data = try? Data(contentsOf: file),
                  let document = try? JSONDecoder().decode(Document.self, from: data)
            else { return [] }
            return document.servers
        }
        set {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let data = try? encoder.encode(Document(servers: newValue)) else { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }

    static func server(_ id: String) -> MCPServerRecord? {
        all.first { $0.id == id }
    }

    static func add(_ record: MCPServerRecord) {
        var list = all
        list.append(record)
        all = list
    }

    static func update(_ record: MCPServerRecord) {
        var list = all
        guard let index = list.firstIndex(where: { $0.id == record.id }) else { return }
        list[index] = record
        all = list
    }

    static func remove(id: String) {
        all = all.filter { $0.id != id }
    }

    /// How many servers are declared, and how many of those are on.
    static func summary() -> (enabled: Int, total: Int) {
        let list = all
        return (list.filter(\.enabled).count, list.count)
    }
}
