import ApelinCore
import ApelinProject
import ApelinProtocol
import Darwin
import Foundation

/// A workspace's check: the script its `apelin-project.json` declares under
/// `check`, run as the build worker runs a build script — the bootstrap's
/// interpreter, the project as the working folder, the bootstrap's own PATH so
/// the tools the script calls (python3, swiftc) resolve — and its stdout read
/// as structured diagnostics (`ScriptDiagnostics`).
///
/// A script that reports errors exits non-zero, which is the point and not a
/// failure here: only a script that cannot be started, or runs past the
/// timeout, is a diagnostic of its own. Nothing is written to the project.
/// FORK-PERSONALISATION: IDE C2b-1b — a workspace runs its check (owner, 2026-12-14).
public enum WorkspaceCheck {
    public static let member = "check"
    /// A check is a read of the sources, not a build; a long one is a mistake.
    public static let defaultTimeout: TimeInterval = 300

    /// The declaration in a workspace's manifest, or nil when it declares none.
    public static func declaration(_ manifest: JSONDocument, root: URL) throws -> ExternalBuildDeclaration? {
        try ExternalBuildDeclaration.read(manifest, root: root, member: member)
    }

    public static func diagnostics(
        declaration: ExternalBuildDeclaration,
        projectRoot: String,
        installRoot: String,
        home: String,
        timeout: TimeInterval = WorkspaceCheck.defaultTimeout,
    ) -> [ProjectDiagnostic] {
        let base = installRoot == "/" ? "" : installRoot
        let interpreter = declaration.interpreter.rawValue
        let candidates = ["\(base)/usr/bin/\(interpreter)", "\(base)/bin/\(interpreter)"]
        guard let executable = candidates.first(where: { access($0, X_OK) == 0 }) else {
            return [ProjectDiagnostic(
                code: "check.interpreter",
                severity: .warning,
                message: "there is no \(interpreter) in the bootstrap to run \(declaration.script)",
                file: declaration.script,
            )]
        }
        let root = CanonicalPath.resolve(projectRoot) ?? projectRoot
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("apelin-check-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }

        var environment: [String: String] = [:]
        environment["HOME"] = home
        environment["PATH"] = [base + "/usr/bin", base + "/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
            .joined(separator: ":")
        environment["TMPDIR"] = temporary.path + "/"
        environment["LANG"] = "en_US.UTF-8"
        environment["TERM"] = "dumb"
        environment["APELIN_PROJECT_ROOT"] = root

        let invocation = ToolInvocation(
            executable: executable,
            arguments: [declaration.script] + declaration.arguments,
            workingDirectory: root,
            environment: environment,
        )
        do {
            let result = try ToolRunner.run(invocation, cancellation: BuildCancellation(), timeout: timeout)
            return ScriptDiagnostics.parse(result.output, projectRoot: root)
        } catch {
            return [ProjectDiagnostic(
                code: "check.failed",
                severity: .warning,
                message: "\(declaration.script) could not run: \(error)",
                file: declaration.script,
            )]
        }
    }
}
