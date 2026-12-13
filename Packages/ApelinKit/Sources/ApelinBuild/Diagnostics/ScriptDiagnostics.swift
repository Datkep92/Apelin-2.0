import ApelinProject
import ApelinProtocol
import Foundation

/// A workspace's own check script, read as structured diagnostics:
/// `{"errors":[{"path","line","column","message"}…]}` — what
/// `Scripts/check-swift-parse.py --json`, through `Scripts/ide-diagnostics.py`,
/// prints. A path under the project comes back relative to it; each one is
/// hashed so a reader can mark a diagnostic of older content stale, as
/// `ToolDiagnostics` does for a build.
/// FORK-PERSONALISATION: IDE C2b-1b — a workspace's check, structured (owner,
/// 2026-12-14).
public enum ScriptDiagnostics {
    public static func parse(_ output: String, projectRoot: String) -> [ProjectDiagnostic] {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let errors = object["errors"] as? [[String: Any]]
        else { return [] }
        var revisions: [String: String] = [:]
        var out: [ProjectDiagnostic] = []
        for error in errors {
            guard let message = error["message"] as? String else { continue }
            let file = (error["path"] as? String).map { relative($0, to: projectRoot) }
            let line = positive(error["line"])
            let column = positive(error["column"])
            var revision: String?
            if let file, !file.hasPrefix("/") {
                if let cached = revisions[file] {
                    revision = cached
                } else if let bytes = try? Data(contentsOf: URL(fileURLWithPath: projectRoot).appendingPathComponent(file)) {
                    revision = CanonicalJSON.sha256Tag(bytes)
                    revisions[file] = revision
                }
            }
            out.append(ProjectDiagnostic(
                code: "script.error",
                severity: .error,
                message: message,
                file: file,
                line: line,
                column: column,
                revision: revision,
            ))
        }
        return out
    }

    /// A line or column the script does not know is written `0`; it becomes nil
    /// so a reader does not reach for line 0.
    private static func positive(_ value: Any?) -> Int? {
        guard let number = (value as? NSNumber)?.intValue, number > 0 else { return nil }
        return number
    }

    private static func relative(_ path: String, to root: String) -> String {
        let prefix = root.hasSuffix("/") ? root : root + "/"
        if path.hasPrefix(prefix) {
            return String(path.dropFirst(prefix.count))
        }
        if path.hasPrefix("./") {
            return String(path.dropFirst(2))
        }
        return path
    }
}
