#!/usr/bin/env python3
"""Build/run the real FileBackups with an isolated, signed iPhone oracle.
No Xcode app build; no provider calls; no app data or daemon changes.
FORK-PERSONALISATION: IDE baseline native evidence (owner, 2026-12-13).
"""
import argparse
import hashlib
import importlib.util
import json
import pathlib
import plistlib
import subprocess
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--label", required=True)
    parser.add_argument("--oracle", choices=["baseline", "safety"], default="baseline")
    args = parser.parse_args()
    if not args.label.replace("-", "").isalnum():
        parser.error("label must be alphanumeric with hyphens")
    out = ROOT / "Attachments" / "IDE-B0" / (args.label + "-" + str(time.time_ns()))
    out.mkdir(parents=True, exist_ok=False)
    spec = importlib.util.spec_from_file_location("swift_parse", ROOT / "Scripts/check-swift-parse.py")
    normalizer = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(normalizer)
    source = ROOT / "Packages/ApelinAgent/Sources/ApelinAgent/Tools/FileBackups.swift"
    original = source.read_text()
    (out / "FileBackups.swift").write_text(normalizer.normalize_for_parser(original))
    oracle = ROOT / "Tests/IDEBaseline" / ("BackupOracle.swift" if args.oracle == "baseline" else "SafetyOracle.swift")
    (out / "Oracle.swift").write_text(normalizer.normalize_for_parser(oracle.read_text()))
    entitlements = {
        "platform-application": True,
        "com.apple.private.security.no-sandbox": True,
        "com.apple.private.security.container-required": False,
    }
    with (out / "Tool.entitlements").open("wb") as handle:
        plistlib.dump(entitlements, handle)
    compiler = ["swiftc", "-parse-as-library", "-target", "arm64-apple-ios16.0", "-sdk",
                "/var/mobile/Documents/wiki.qaq.apelin/SDKs/iphoneos16.4-7e4638db",
                str(out / "FileBackups.swift"), str(out / "Oracle.swift"), "-o", str(out / "oracle")]
    record = {"label": args.label, "source_sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
              "oracle_sha256": hashlib.sha256(oracle.read_bytes()).hexdigest(),
              "scope": "native FileBackups only; not AI latency or installed app", "commands": []}
    for command in [compiler, ["ldid", "-S" + str(out / "Tool.entitlements"), str(out / "oracle")],
                    [str(out / "oracle"), str(out / "fixture")]]:
        start = time.monotonic()
        try:
            result = subprocess.run(command, capture_output=True, text=True, timeout=90)
            step = {"argv": command, "exit": result.returncode,
                    "seconds": time.monotonic() - start, "stdout": result.stdout, "stderr": result.stderr}
        except subprocess.TimeoutExpired:
            step = {"argv": command, "exit": None, "seconds": time.monotonic() - start, "blocked": "timeout"}
        record["commands"].append(step)
        if step["exit"] != 0:
            break
    (out / "result.json").write_text(json.dumps(record, indent=2))
    print(json.dumps({"evidence": str((out / "result.json").relative_to(ROOT)), **record}, indent=2))
    return 0 if record["commands"][-1]["exit"] == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
