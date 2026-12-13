#!/usr/bin/env python3
"""Compile and run the C2b diagnostics model on the device.

`Apelin/Interface/Diagnostics/DiagnosticItem.swift` is the source under test.
It is Foundation only and refers to `ProjectDiagnostic`/`DiagnosticSeverity`
from `ApelinProtocol`, so those two declarations are lifted verbatim out of
`Packages/Apelinkit/.../Operations/Project.swift` into the harness, and the
`import ApelinProtocol` line is dropped from the copy — the same normalisation
`ide-integration.py` uses for `import enum ApelinCore.CanonicalPath`. The real
DiagnosticItem logic is what runs, against a faithful copy of the two types.
Nothing here touches the app, the daemon or installed data: it compiles with
the shipped swiftc, signs with ldid and runs in a directory of its own.
FORK-PERSONALISATION: IDE C2b native evidence (owner, 2026-12-14).
"""
import json
import pathlib
import re
import shutil
import subprocess
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
SDK = "/var/mobile/Documents/wiki.qaq.apelin/SDKs/iphoneos16.4-7e4638db"
ENTITLEMENTS = ROOT / "Attachments/IDE-B0/integration-c1b-after-1797130209498969000/Tool.entitlements"
ITEM = "Apelin/Interface/Diagnostics/DiagnosticItem.swift"
FRAME = "Apelin/Interface/Diagnostics/FrameSource.swift"
PROJECT = "Packages/ApelinKit/Sources/ApelinProtocol/Operations/Project.swift"
START = "public enum DiagnosticSeverity"
END = "/// What a check is for beyond building."

HARNESS = r'''
import Foundation

var results: [[String: Any]] = []
func report(_ name: String, _ ok: Bool, _ detail: String = "") {
    results.append(["case": name, "pass": ok, "detail": detail])
}

func make(_ file: String?, _ line: Int?, _ column: Int?, _ revision: String?) -> DiagnosticItem {
    DiagnosticItem(ProjectDiagnostic(
        code: "clang.error", severity: .error, message: "use of undeclared identifier 'x'",
        file: file, line: line, column: column, revision: revision,
    ))
}

let located = make("Sources/a.swift", 4, 2, "sha256:aa")
report("maps-relative-path", located.projectRelativePath == "Sources/a.swift", "\(located.projectRelativePath ?? "nil")")
report("carries-location", located.line == 4 && located.column == 2)
report("can-open", located.canOpen)
report("carries-code-severity", located.code == "clang.error" && located.severity == .error)

let noLocation = make(nil, nil, nil, nil)
report("no-file-no-open", noLocation.projectRelativePath == nil && !noLocation.canOpen)

let absolute = make("/usr/lib/libSystem.tbd", 1, 1, "sha256:aa")
report("absolute-refused", absolute.projectRelativePath == nil && !absolute.canOpen, "\(absolute.projectRelativePath ?? "nil")")

let climbing = make("../evil.swift", 1, 1, "sha256:aa")
report("climbing-refused", climbing.projectRelativePath == nil, "\(climbing.projectRelativePath ?? "nil")")

report("staleness-fresh", located.staleness(currentRevision: "sha256:aa") == .fresh)
report("staleness-changed-is-stale", located.staleness(currentRevision: "sha256:bb") == .stale)
report("staleness-unreadable-is-stale", located.staleness(currentRevision: nil) == .stale)
report("staleness-no-revision-is-unknown", noLocation.staleness(currentRevision: "sha256:aa") == .unknown)

let many = DiagnosticItem.list([
    ProjectDiagnostic(code: "a", severity: .warning, message: "w", file: "b.swift", line: 2),
    ProjectDiagnostic(code: "c", severity: .note, message: "n"),
])
report("list-keeps-order", many.count == 2 && many[0].code == "a" && many[1].code == "c" && many[0].severity == .warning)
report("list-carries-revision-nil-by-default", many[0].revision == nil)

// FrameSource: a build machine's path matched by its longest existing suffix,
// and only when exactly one suffix is.
func match(_ path: String, _ files: Set<String>) -> String? {
    FrameSource.projectRelativePath(for: path) { files.contains($0) }
}
let project = ["Packages/Apelinkit/Sources/ApelinBuild/ToolDiagnostics.swift"]
report("frame-runner-path-maps", match("/Users/runner/work/Apelin-2.0/Apelin-2.0/Packages/Apelinkit/Sources/ApelinBuild/ToolDiagnostics.swift", Set(project)) == project[0])
report("frame-unknown-path-nil", match("/usr/lib/libSystem.B.dylib", Set(project)) == nil)
report("frame-bare-name-nil", match("ToolDiagnostics.swift", Set(project)) == nil)
report("frame-climbing-nil", match("/a/b/../../etc/passwd", Set(project)) == nil)
report("frame-trailing-slash-nil", match("/x/Packages/Apelinkit/Sources/Apelinkit/ToolDiagnostics.swift/", Set(project)) == nil)
report("frame-ambiguous-nil", match("/x/Apelinkit/Sources/Apelinkit/ToolDiagnostics.swift",
                                   ["Apelinkit/Sources/Apelinkit/ToolDiagnostics.swift",
                                    "Sources/Apelinkit/ToolDiagnostics.swift"]) == nil)
report("inside-project-read-directly", FrameSource.relativePath(insideProject: "/p/Apelin/main.swift", projectRoot: "/p") == "Apelin/main.swift")
report("inside-project-elsewhere-nil", FrameSource.relativePath(insideProject: "/q/Apelin/main.swift", projectRoot: "/p") == nil)

let data = try! JSONSerialization.data(withJSONObject: results, options: [])
print(String(data: data, encoding: .utf8)!)
'''


def drop_trailing_commas(text):
    """Swift 6.1 allows a comma before a call's closing `)`; this device's
    swiftc does not, so the lifted declarations and the harness are trimmed."""
    return re.sub(r",(\s*\))", r"\1", text)


def main():
    out = ROOT / "Attachments" / "IDE-C2b" / ("model-" + str(time.time_ns()))
    out.mkdir(parents=True, exist_ok=False)

    project = (ROOT / PROJECT).read_text()
    model = project[project.index(START):project.index(END)]
    (out / "Model.swift").write_text(drop_trailing_commas(model))

    item = (ROOT / ITEM).read_text()
    assert "import ApelinProtocol\n" in item, "DiagnosticItem no longer imports ApelinProtocol"
    (out / "DiagnosticItem.swift").write_text(item.replace("import ApelinProtocol\n", ""))
    (out / "FrameSource.swift").write_text((ROOT / FRAME).read_text())
    (out / "main.swift").write_text(drop_trailing_commas(HARNESS))

    compiler = [
        "swiftc", "-target", "arm64-apple-ios16.0", "-sdk", SDK,
        str(out / "main.swift"), str(out / "DiagnosticItem.swift"), str(out / "FrameSource.swift"),
        str(out / "Model.swift"),
        "-o", str(out / "model"),
    ]
    record = {"dir": str(out), "commands": []}
    for command in [
        compiler,
        ["ldid", "-S" + str(ENTITLEMENTS), str(out / "model")],
        [str(out / "model")],
    ]:
        start = time.monotonic()
        try:
            result = subprocess.run(command, capture_output=True, text=True, timeout=180)
            step = {"argv": command[0].split("/")[-1], "exit": result.returncode,
                    "seconds": round(time.monotonic() - start, 3),
                    "stdout": result.stdout, "stderr": result.stderr}
        except subprocess.TimeoutExpired:
            step = {"argv": command[0], "exit": None, "blocked": "timeout"}
        record["commands"].append(step)
        if step.get("exit") != 0:
            break

    last = record["commands"][-1]
    if last.get("stdout", "").lstrip().startswith("["):
        rows = json.loads(last["stdout"])
        record["n"] = len(rows)
        record["pass"] = sum(1 for row in rows if row.get("pass") is True)
        record["failing"] = [row for row in rows if row.get("pass") is not True]
    print(json.dumps({k: v for k, v in record.items() if k != "commands"}, indent=2))
    print(json.dumps([{k: s.get(k) for k in ("argv", "exit", "seconds", "blocked")} for s in record["commands"]]))
    return 0 if record.get("n") and not record.get("failing") else 1


if __name__ == "__main__":
    raise SystemExit(main())
