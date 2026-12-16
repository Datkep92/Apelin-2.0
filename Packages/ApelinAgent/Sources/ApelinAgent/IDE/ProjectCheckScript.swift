// FORK-PERSONALISATION: IDE C4h — chạy lệnh kiểm dự án bằng đường chạy mã sẵn có (owner, 2026-12-16)
import Foundation

/// The `check` a project's own description declares, and what running it said.
///
/// The worker has no project-check operation of its own, so it runs the
/// declaration through the code runner it already has and reads the one JSON
/// line the check prints. Nothing here decides anything: `ScopeCheck` decides,
/// from the counts this returns.
enum ProjectCheckScript {
    /// What the declaration names: an interpreter, a script and its arguments.
    struct Declaration: Equatable, Sendable {
        var interpreter: String
        var script: String
        var arguments: [String]

        /// The declaration a project description (`apelin-project.json`) holds,
        /// or nil when it declares no check. A project that checks nothing has
        /// nothing to run, which is not an error.
        static func read(fromProjectDescription data: Data) -> Declaration? {
            guard
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let check = object["check"] as? [String: Any],
                let script = check["script"] as? String,
                !script.isEmpty
            else { return nil }
            let interpreter = (check["interpreter"] as? String) ?? "sh"
            let arguments = (check["arguments"] as? [Any])?.compactMap { $0 as? String } ?? []
            return Declaration(interpreter: interpreter, script: script, arguments: arguments)
        }

        /// The command to run, as the runner takes it.
        var argv: [String] {
            [interpreter, script] + arguments
        }
    }

    /// What the check printed, as per-file error counts.
    ///
    /// Nil when the output is not the JSON a check prints: this refuses to read
    /// a broken answer as "no error in any file".
    static func errorCounts(fromOutput text: String) -> [String: Int]? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let errors = object["errors"] as? [[String: Any]]
        else { return nil }
        var counts: [String: Int] = [:]
        for error in errors {
            guard let path = error["path"] as? String, !path.isEmpty else { continue }
            counts[path, default: 0] += 1
        }
        return counts
    }

    /// Runs the declaration and answers what the check reported.
    ///
    /// - Parameters:
    ///   - declaration: what to run.
    ///   - root: the project folder the command runs in.
    ///   - execute: the runner, handed the command and the folder; answers the
    ///     exit status and what the command printed.
    /// - Returns: the counts, and the reason when there are none. A run that
    ///   ended badly is never reported as a clean project.
    static func run(
        _ declaration: Declaration,
        root: String,
        execute: ([String], String) -> (status: Int32, output: String),
    ) -> (counts: [String: Int]?, failure: String?) {
        let answer = execute(declaration.argv, root)
        guard answer.status == 0 else {
            return (nil, "the check exited with status \(answer.status)")
        }
        guard let counts = errorCounts(fromOutput: answer.output) else {
            return (nil, "the check printed no readable diagnostics")
        }
        return (counts, nil)
    }
}
