// FORK-PERSONALISATION: máy chủ MCP khai báo trong Cài đặt (owner, 2026-12-10)
import Foundation

/// `Settings/mcp.json`, the MCP servers the reader declared on the app's
/// Settings page (`Apelin/Interface/Settings/MCPServers.swift` writes the
/// same file). It is read as a session opens, so a server added there is
/// offered with the next chat.
///
/// A missing file is no server, and an entry that does not parse or breaks
/// `MCPServerConfiguration`'s own rules is skipped rather than failing the
/// session — the file is the reader's, not something a session may die over.
public enum MCPServerFile {
    /// The declarations file for a data root: the folder `hooks.json` shares.
    public static func url(for dataRoot: ApelinDataRoot) -> URL {
        dataRoot.url
            .appendingPathComponent("Settings", isDirectory: true)
            .appendingPathComponent("mcp.json")
    }

    /// The servers the file declares and that are turned on, ready for
    /// `MCPBridge.connect`. The shape matches what the app writes: one object
    /// with a `servers` list, each entry naming a transport (`http` or
    /// `stdio`) and the fields that transport needs.
    public static func read(at url: URL) -> [MCPServerConfiguration] {
        guard let data = try? Data(contentsOf: url),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entries = root["servers"] as? [Any]
        else { return [] }

        var servers: [MCPServerConfiguration] = []
        for entry in entries {
            guard let entry = entry as? [String: Any],
                  (entry["enabled"] as? Bool) ?? true,
                  let name = (entry["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty
            else { continue }
            let detail = (entry["detail"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let kind = (entry["kind"] as? String) ?? "http"
            let server: MCPServerConfiguration?
            if kind == "stdio" {
                let command = (entry["command"] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let arguments = (entry["arguments"] as? [String]) ?? []
                server = try? MCPServerConfiguration(
                    name: name,
                    command: command,
                    arguments: arguments,
                    description: detail,
                )
            } else {
                let text = (entry["url"] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                server = URL(string: text).flatMap {
                    try? MCPServerConfiguration(name: name, url: $0, description: detail)
                }
            }
            if let server, !servers.contains(server) { servers.append(server) }
        }
        return servers
    }
}
