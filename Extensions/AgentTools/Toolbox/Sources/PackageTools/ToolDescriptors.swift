import Foundation
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

/// The three tools this extension offers, in one place so the executable, the
/// manifest and the tests cannot drift apart: `--describe` prints exactly these
/// descriptors, and `Scripts/package-agent-tool.sh` holds the manifest to them.
public enum PackageInspectorTools {
    public static let id = "wiki.qaq.apelin.agent-tools.package-inspector"
    public static let name = "Package Inspector"
    public static let version = "1.0.0"

    public static let inspect = ToolDescriptor(
        name: "package_inspect",
        description: "Read a .deb as a person would before installing it: its control fields (package, name, version, architecture, depends, section, installed size), which maintainer scripts it carries and what each one starts with, how many files its data archive holds and their total size, and — when `checksums` names a SHA256SUMS file — whether this package's own entry matches. It unpacks only into a temporary directory, removed before it answers.",
        parameters: .object([
            "type": "object",
            "properties": .object([
                "path": .object([
                    "type": "string",
                    "minLength": 1,
                    "description": "Absolute path to the .deb to read."
                ]),
                "checksums": .object([
                    "type": "string",
                    "minLength": 1,
                    "description": "Absolute path to a SHA256SUMS file; when given, the answer says whether this file's own entry matches, mismatches, or is not listed."
                ])
            ]),
            "required": .array(["path"]),
            "additionalProperties": false
        ]),
        risk: .readOnly,
        timeoutSeconds: 60
    )

    public static let contents = ToolDescriptor(
        name: "package_contents",
        description: "List what is inside a .deb: one line per entry with its mode, owner, size and path, symlinks shown with their target, cut to `limit` entries with the number left out named. `only` chooses the data archive's files, the control archive, the maintainer scripts, or all of them; `filter` keeps the entries whose path contains a text.",
        parameters: .object([
            "type": "object",
            "properties": .object([
                "path": .object([
                    "type": "string",
                    "minLength": 1,
                    "description": "Absolute path to the .deb to list."
                ]),
                "only": .object([
                    "type": "string",
                    "enum": .array(["all", "files", "scripts", "control"]),
                    "description": "Which entries: all (default), files (the data archive), scripts (preinst, postinst, prerm, postrm), or control (every file in the control archive)."
                ]),
                "filter": .object([
                    "type": "string",
                    "minLength": 1,
                    "description": "Keep only the entries whose path contains this text, case-insensitively."
                ]),
                "limit": .object([
                    "type": "integer",
                    "minimum": 1,
                    "maximum": 5000,
                    "description": "How many entries to print. Default 200."
                ])
            ]),
            "required": .array(["path"]),
            "additionalProperties": false
        ]),
        risk: .readOnly,
        timeoutSeconds: 60
    )

    public static let signature = ToolDescriptor(
        name: "code_signature",
        description: "Report what a Mach-O binary's code signature says: its slices and architectures, the platform it targets, the signature's identifier, whether it is ad-hoc, and every entitlement one per line, with get-task-allow, task_for_pid-allow and com.apple.private.security.container-required called out as dangerous. A binary with no signature says exactly that.",
        parameters: .object([
            "type": "object",
            "properties": .object([
                "path": .object([
                    "type": "string",
                    "minLength": 1,
                    "description": "Absolute path to a Mach-O file, thin or fat."
                ])
            ]),
            "required": .array(["path"]),
            "additionalProperties": false
        ]),
        risk: .readOnly,
        timeoutSeconds: 30
    )

    public static var all: [ToolDescriptor] { [inspect, contents, signature] }
}
