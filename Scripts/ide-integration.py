#!/usr/bin/env python3
"""Build/run the ProjectFileTools + ScopedRoot integration oracle on the device.

The fixture is the hand-trimmed copy of the production tools kept in
`Attachments/IDE-B0/integration-c1b-after-*`, with the real ScopedRoot
regenerated from a production revision, the real FileBackups taken from
production (so a fix to it is what the oracle compiles, not the revision the
fixture was recorded from) and the three C1c call sites applied from `C1C`
below. Nothing here touches the app, the daemon or installed data: it compiles
with the shipped swiftc, signs with ldid and runs the oracle in a directory of
its own.
FORK-PERSONALISATION: IDE baseline native evidence (owner, 2026-12-13).
"""
import argparse
import hashlib
import importlib.util
import json
import pathlib
import shutil
import subprocess
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = ROOT / "Attachments/IDE-B0/integration-c1b-after-1797130209498969000"
SHARED = ["Arguments.swift", "CanonicalPath.swift",
          "GitDirectoryGuard.swift", "Tool.entitlements"]
# Regenerated from production rather than copied from the fixture, so the
# oracle compiles the source under test.
FILEBACKUPS = "Packages/ApelinAgent/Sources/ApelinAgent/Tools/FileBackups.swift"
ORACLE = "Tests/IDEBaseline/IntegrationOracle.swift"
BARRIER = "        try FixtureBarrier.beforePublish(target)\n"
STAGE_END = "        return Staged(target: target, temporary: temporary)"
SOURCES = ["Arguments.swift", "CanonicalPath.swift", "FileBackups.swift",
           "GitDirectoryGuard.swift", "Oracle.swift", "ProjectFileTools.swift", "ScopedRoot.swift"]

# The C1c hunks, spelled as production spells them (trailing commas normalized).
C1C = [
    ("""        var before: Data? = Data()
        if target.exists {
            before = try? readData(target.finalPath, limit: FileBackups.maxBytes)
        }
        try requireUnchanged(arguments, path: relative, current: before)
        let backup = target.exists ? try keepBackup(before, path: relative) : ""
        try target.commit(Data(content.utf8), exclusive: false)""",
     """        let existing = target.exists
        var before: Data? = Data()
        if existing {
            before = try? readData(target.finalPath, limit: FileBackups.maxBytes)
        }
        try requireUnchanged(arguments, path: relative, current: before)
        let backup = existing ? try keepBackup(before, path: relative) : ""
        try target.commit(Data(content.utf8), replacing: existing ? before : nil)"""),
    ("        try target.commit(Data(updated.utf8), exclusive: false)",
     "        try target.commit(Data(updated.utf8), replacing: originalBytes)"),
    ("        try target.commit(data, exclusive: false)",
     "        try target.commit(data, replacing: current)"),
]


def sha256(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def normalizer():
    spec = importlib.util.spec_from_file_location("swift_parse", ROOT / "Scripts/check-swift-parse.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.normalize_for_parser


def fixture_scopedroot(source, normalize):
    """The production ScopedRoot as the oracle compiles it: nothing else changed
    but the module-local import, the trailing commas and the injected writer."""
    text = normalize(source.read_text())
    text = text.replace("import enum ApelinCore.CanonicalPath\n", "")
    assert text.count(STAGE_END) == 1, "stage's return moved"
    return text.replace(STAGE_END, BARRIER + STAGE_END)


def recorded_body(text, normalize):
    """A ScopedRoot with the injected writer taken out, as the fixture records
    a revision: the check that regenerating a revision gives it back."""
    return normalize(text).replace("import enum ApelinCore.CanonicalPath\n", "")


def check_revision_matches_fixture(path, normalize):
    expected = recorded_body(path.read_text(), normalize)
    recorded = (BASE / "ScopedRoot.swift").read_text().replace(BARRIER, "")
    assert expected == recorded, "regenerating this revision does not match the recorded fixture"


def fixture_tools(base, hunks):
    text = (base / "ProjectFileTools.swift").read_text()
    for old, new in hunks:
        assert text.count(old) == 1, "hunk is not unique: " + old.splitlines()[0]
        text = text.replace(old, new)
    return text


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--label", required=True)
    parser.add_argument("--scopedroot", default="Packages/ApelinAgent/Sources/ApelinAgent/Paths/ScopedRoot.swift",
                        help="production path, or 'c1b' to reuse the recorded fixture unchanged")
    parser.add_argument("--reference",
                        help="a revision whose ScopedRoot must regenerate the recorded fixture")
    parser.add_argument("--c1c", action="store_true", help="apply the C1c hunks to the tools fixture")
    args = parser.parse_args()
    if not args.label.replace("-", "").isalnum():
        parser.error("label must be alphanumeric with hyphens")
    normalize = normalizer()
    out = ROOT / "Attachments" / "IDE-B0" / (args.label + "-" + str(time.time_ns()))
    out.mkdir(parents=True, exist_ok=False)
    for name in SHARED:
        shutil.copyfile(BASE / name, out / name)
    # The copy-store source is the one under test, so it comes from production;
    # the normalization must be the identity on the recorded revision, or the
    # two are not comparable.
    fixture_filebackups = (BASE / "FileBackups.swift").read_text()
    assert normalize(fixture_filebackups) == fixture_filebackups, \
        "the recorded FileBackups is already normalized"
    (out / "FileBackups.swift").write_text(normalize((ROOT / FILEBACKUPS).read_text()))
    # The oracle is the repository's own, so a case added here is reviewable in
    # git; the recorded fixture's copy is only its earlier revision.
    recorded = (BASE / "Oracle.swift").read_text()
    assert normalize(recorded) == recorded, "the recorded oracle is already normalized"
    (out / "Oracle.swift").write_text(normalize((ROOT / ORACLE).read_text()))

    tools = fixture_tools(BASE, C1C if args.c1c else [])
    (out / "ProjectFileTools.swift").write_text(tools)
    if args.scopedroot == "c1b":
        shutil.copyfile(BASE / "ScopedRoot.swift", out / "ScopedRoot.swift")
    else:
        source = ROOT / args.scopedroot
        (out / "ScopedRoot.swift").write_text(fixture_scopedroot(source, normalize))
        # The same transformation run over the revision the fixture was recorded
        # from must give it back, or the two runs are not comparable.
        if args.reference:
            shown = subprocess.run(["git", "show", args.reference + ":" + args.scopedroot],
                                   cwd=ROOT, capture_output=True, text=False)
            if shown.returncode != 0:
                raise SystemExit("no such revision: " + args.reference)
            reference = out / "ScopedRoot.at-reference.swift"
            reference.write_bytes(shown.stdout)
            check_revision_matches_fixture(reference, normalize)
            reference.unlink()

    compiler = ["swiftc", "-parse-as-library", "-target", "arm64-apple-ios16.0",
                "-sdk", "/var/mobile/Documents/wiki.qaq.apelin/SDKs/iphoneos16.4-7e4638db",
                *[str(out / name) for name in SOURCES], "-o", str(out / "oracle")]
    record = {
        "label": args.label,
        "fixture_ProjectFileTools_sha256": sha256(out / "ProjectFileTools.swift"),
        "fixture_ScopedRoot_sha256": sha256(out / "ScopedRoot.swift"),
        "fixture_FileBackups_sha256": sha256(out / "FileBackups.swift"),
        "oracle_sha256": sha256(ROOT / ORACLE),
        "oracle_fixture_sha256": sha256(out / "Oracle.swift"),
        "scope": "isolated native integration probe; not installed app, not live model",
        "commands": [],
    }
    for command in [compiler, ["ldid", "-S" + str(out / "Tool.entitlements"), str(out / "oracle")],
                    [str(out / "oracle"), str(out / "fixture")]]:
        start = time.monotonic()
        try:
            result = subprocess.run(command, capture_output=True, text=True, timeout=120)
            step = {"argv": command, "exit": result.returncode,
                    "seconds": round(time.monotonic() - start, 3),
                    "stdout": result.stdout, "stderr": result.stderr}
        except subprocess.TimeoutExpired:
            step = {"argv": command, "exit": None, "seconds": round(time.monotonic() - start, 3),
                    "blocked": "timeout"}
        record["commands"].append(step)
        if step["exit"] != 0:
            break
    last = record["commands"][-1]
    if last.get("stdout", "").lstrip().startswith("["):
        rows = json.loads(last["stdout"])
        record["n"] = len(rows)
        record["pass"] = sum(1 for row in rows if row.get("pass") is True)
        record["failing_cases"] = sorted({row["case"] for row in rows if row.get("pass") is not True})
    (out / "result.json").write_text(json.dumps(record, indent=2))
    print(json.dumps({key: value for key, value in record.items() if key != "commands"}, indent=2))
    print(json.dumps([{k: step.get(k) for k in ("exit", "seconds", "blocked")} for step in record["commands"]]))
    return 0 if record.get("n") and not record.get("failing_cases") else 1


if __name__ == "__main__":
    raise SystemExit(main())
