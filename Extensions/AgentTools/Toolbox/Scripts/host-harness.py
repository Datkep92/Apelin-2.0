#!/usr/bin/env python3
"""A stand-in host for an agent-tool extension, so a tool can be checked on
the device without installing it: it says hello, runs calls and compares what
comes back with what the scenario expects.

    Scripts/host-harness.py --binary <path> --scenario Tests/probe.json
    Scripts/host-harness.py --binary <path> --call probe '{}'
    Scripts/host-harness.py --binary <path> --check-manifest Packaging/<tool>/manifest.json

A scenario is JSON:

    {"calls": [{"tool": "probe", "args": {}, "expect": ["uid: 501"], "notExpect": []}]}

A scenario may also prepare the folders its calls write into, since a tool
writes into a folder that is there and never makes one:

    {"setup": {"clean": ["/tmp/x"], "mkdir": ["/tmp/x", "/tmp/x/AppIcon.appiconset"]},
     "calls": [...]}

Every path in "clean" is removed first (a missing one is not an error) and every
path in "mkdir" is made, parents included.

Exit status is 0 only when every call answered what it was expected to answer
(it failed, and an "error" was not expected, otherwise). The text of each
answer is printed, so the run is also the record of what the tool said.
"""

import argparse
import json
import os
import select
import shutil
import subprocess
import sys

PROTOCOL_VERSION = 1
HELLO_TIMEOUT = 15
CALL_TIMEOUT = 120


class Extension:
    def __init__(self, binary):
        self.binary = binary
        self.process = subprocess.Popen(
            [binary],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            bufsize=0,
        )
        self.counter = 0
        self.hello = self._hello()

    def _read_frame(self, timeout):
        deadline = _now() + timeout
        buffer = b""
        while True:
            if b"\n" in buffer:
                line, _, rest = buffer.partition(b"\n")
                buffer = rest
                # A line that does not parse is a broken wire, not a frame.
                try:
                    return json.loads(line.decode("utf-8"))
                except json.JSONDecodeError as error:
                    raise RuntimeError("the extension wrote something that is not a frame: %r (%s)" % (line[:200], error))
            remaining = deadline - _now()
            if remaining <= 0:
                raise RuntimeError("the extension did not answer within %ss" % timeout)
            ready, _, _ = select.select([self.process.stdout], [], [], remaining)
            if not ready:
                continue
            chunk = os.read(self.process.stdout.fileno(), 65536)
            if not chunk:
                raise RuntimeError("the extension exited while a call was in flight")
            buffer += chunk

    def _send(self, frame):
        self.process.stdin.write((json.dumps(frame, separators=(",", ":")) + "\n").encode("utf-8"))
        self.process.stdin.flush()

    def _hello(self):
        self._send({
            "protocolVersion": PROTOCOL_VERSION,
            "type": "hello",
            "requestID": "h1",
            "supportedVersions": [PROTOCOL_VERSION],
            "peer": {"name": "host-harness", "version": "1"},
            "maxFrameBytes": 1 << 20,
            "maxConcurrentCalls": 4,
        })
        frame = self._read_frame(HELLO_TIMEOUT)
        if frame.get("type") == "error":
            raise RuntimeError("the extension refused the handshake: %s" % json.dumps(frame.get("error"), ensure_ascii=False))
        if frame.get("type") != "hello":
            raise RuntimeError("expected hello, got %r" % frame.get("type"))
        return frame

    def call(self, tool, arguments, timeout=CALL_TIMEOUT):
        self.counter += 1
        request_id = "c%d" % self.counter
        self._send({
            "protocolVersion": PROTOCOL_VERSION,
            "type": "call",
            "requestID": request_id,
            "tool": tool,
            "args": arguments,
        })
        deadline = _now() + timeout
        while True:
            frame = self._read_frame(max(1, deadline - _now()))
            if frame.get("requestID") != request_id:
                continue
            kind = frame.get("type")
            if kind == "result":
                text = "".join(part.get("text", "") for part in frame.get("content", []) if part.get("type") == "text")
                files = [part for part in frame.get("content", []) if part.get("type") == "attachment"]
                return "result", text, files
            if kind == "error":
                error = frame.get("error") or {}
                return "error", "%s: %s" % (error.get("code"), error.get("message")), []
            raise RuntimeError("unexpected frame type %r" % kind)

    def close(self):
        try:
            self.process.stdin.close()
        except Exception:
            pass
        try:
            self.process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            self.process.kill()
        log = self.process.stderr.read().decode("utf-8", "replace")
        return log


def _now():
    import time
    return time.monotonic()


def run_calls(extension, calls):
    failures = 0
    for call in calls:
        tool = call["tool"]
        arguments = call.get("args") or {}
        expected = call.get("expect") or []
        forbidden = call.get("notExpect") or []
        expected_kind = call.get("kind", "result")
        print("── %s %s" % (tool, json.dumps(arguments, ensure_ascii=False)))
        try:
            kind, text, files = extension.call(tool, arguments, call.get("timeout", CALL_TIMEOUT))
        except RuntimeError as error:
            print("   ERROR %s" % error)
            failures += 1
            continue
        for line in text.splitlines():
            print("   %s" % line)
        for file in files:
            print("   [attachment %s %s]" % (file.get("name"), file.get("byteCount")))
        problems = []
        if kind != expected_kind:
            problems.append("expected a %s, got a %s" % (expected_kind, kind))
        for needle in expected:
            if needle not in text:
                problems.append("missing %r" % needle)
        for needle in forbidden:
            if needle in text:
                problems.append("should not contain %r" % needle)
        if problems:
            failures += 1
            print("   FAIL " + "; ".join(problems))
        else:
            print("   pass")
    return failures


def describe(binary):
    result = subprocess.run([binary, "--describe"], capture_output=True, timeout=60)
    if result.returncode != 0:
        raise RuntimeError("--describe exited with %d: %s" % (result.returncode, result.stderr.decode("utf-8", "replace")[:400]))
    return json.loads(result.stdout.decode("utf-8"))


def check_manifest(binary, manifest_path):
    with open(manifest_path, encoding="utf-8") as handle:
        manifest = json.load(handle)
    described = describe(binary)
    problems = []
    if described.get("id") != manifest.get("id"):
        problems.append("id: the manifest says %r, the executable %r" % (manifest.get("id"), described.get("id")))
    if described.get("version") != manifest.get("version"):
        problems.append("version: the manifest says %r, the executable %r" % (manifest.get("version"), described.get("version")))
    in_code = {tool["name"]: tool for tool in described.get("tools", [])}
    in_manifest = {tool["name"]: tool for tool in manifest.get("tools", [])}
    for name in sorted(set(in_manifest) - set(in_code)):
        problems.append("tool %s is declared in the manifest but the executable does not offer it" % name)
    for name in sorted(set(in_code) - set(in_manifest)):
        problems.append("tool %s is offered by the executable but not declared" % name)
    for name in sorted(set(in_code) & set(in_manifest)):
        code_tool, manifest_tool = in_code[name], in_manifest[name]
        for key in ("description", "risk", "timeoutSeconds"):
            if code_tool.get(key) != manifest_tool.get(key):
                problems.append("tool %s: %s differs (executable %r, manifest %r)" % (name, key, code_tool.get(key), manifest_tool.get(key)))
        if code_tool.get("parameters") != manifest_tool.get("parameters"):
            problems.append("tool %s: the argument schema differs from the manifest" % name)
    if problems:
        print("MANIFEST DOES NOT MATCH THE EXECUTABLE:")
        for problem in problems:
            print("  - %s" % problem)
        return 1
    print("manifest matches the executable: %d tool(s)" % len(in_manifest))
    return 0


def prepare(setup):
    """Make the folders a scenario's calls write into, as it asks."""
    if not setup:
        return
    for path in setup.get("clean", []):
        shutil.rmtree(path, ignore_errors=True)
    for path in setup.get("mkdir", []):
        os.makedirs(path, exist_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--binary", required=True, help="the extension executable to drive")
    parser.add_argument("--scenario", help="a scenario file of calls and expectations")
    parser.add_argument("--call", nargs=2, metavar=("TOOL", "ARGS_JSON"), help="one call, arguments as JSON")
    parser.add_argument("--check-manifest", metavar="MANIFEST", help="hold the manifest to what the executable describes")
    parser.add_argument("--describe", action="store_true", help="print what the executable says about its tools")
    parser.add_argument("--quiet-log", action="store_true", help="do not print the extension's own stderr")
    arguments = parser.parse_args()

    if not os.path.isfile(arguments.binary):
        print("error: %s is not a file" % arguments.binary, file=sys.stderr)
        return 2

    if arguments.describe:
        print(json.dumps(describe(arguments.binary), indent=2, ensure_ascii=False))
        return 0
    if arguments.check_manifest:
        return check_manifest(arguments.binary, arguments.check_manifest)

    calls = []
    if arguments.scenario:
        with open(arguments.scenario, encoding="utf-8") as handle:
            scenario = json.load(handle)
        calls.extend(scenario.get("calls", []))
        prepare(scenario.get("setup"))
    if arguments.call:
        tool, raw = arguments.call
        calls.append({"tool": tool, "args": json.loads(raw)})
    if not calls:
        print("error: give --scenario, --call, --describe or --check-manifest", file=sys.stderr)
        return 2

    extension = Extension(arguments.binary)
    try:
        failures = run_calls(extension, calls)
    finally:
        log = extension.close()
        if log.strip() and not arguments.quiet_log:
            print("── the extension's own log")
            for line in log.strip().splitlines()[-20:]:
                print("   %s" % line)
    total = len(calls)
    print("%d call(s), %d failure(s)" % (total, failures))
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())