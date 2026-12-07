#!/usr/bin/env python3
"""Nghiệm thu một lần: KIỂM rồi CHẠY THỬ những tệp vừa sửa, và nói một câu kết.

Vì sao có: sau mỗi lần sửa, việc phải làm luôn giống nhau — chạy đúng cổng kiểm
cho tệp vừa đổi, rồi chạy thử xem nó còn chạy được không, cuối cùng là một kết
luận đọc được ngay. Ba việc đó gói vào một lệnh để không quên bước nào.

Dùng:
    python3 Scripts/verify.py <tệp>...
    python3 Scripts/verify.py --changed              # mọi tệp đã đổi so với HEAD
    python3 Scripts/verify.py --full <tệp>...        # kiểm cả kho (≈20 s)
    python3 Scripts/verify.py --fast <tệp>...        # bỏ trình biên dịch ở bước kiểm
    python3 Scripts/verify.py --run "lệnh" <tệp>...  # chạy thử bằng lệnh này
    python3 Scripts/verify.py --swift-run TỆP.swift  # dịch, ký, chạy một tệp Swift

Bước 1 — KIỂM: gọi `code-check.py` (đúng cổng cho từng loại tệp; tệp `.swift` đi
qua trình biên dịch thật trên máy, gom lô), hoặc cả bộ `quick-check.sh --full`
khi có `--full`.

Bước 2 — CHẠY THỬ, theo loại tệp:
  .py    — nạp mô-đun trong tiến trình con: bắt lỗi thiếu import, tên sai ở mức
           mô-đun, cú pháp. Mọi script trong kho đều có `if __name__`, nên nạp là
           vô hại (không chạy việc thật).
  .sh    — `bash -n` (cú pháp).
  .json  — đọc thử bằng json.
  .plist — đọc thử bằng plistlib.
  .swift — KHÔNG tự chạy: tệp nguồn của app chỉ chạy được khi dựng cả app, mà máy
           này không có `xcodebuild` (CI lo). Muốn chạy thật một tệp Swift độc
           lập (chương trình nhỏ, công cụ dòng lệnh) thì dùng `--swift-run`: máy
           này `swiftc` dịch, `ldid` ký và chương trình chạy được (đã thử).

`--run` thay hẳn bước chạy thử theo loại tệp — dùng khi có bài kiểm riêng.

In một dòng cho mỗi bước, kết thúc bằng một câu kết luận. Mã thoát 0 khi NGHIỆM
THU ĐẠT, 1 khi có bước lỗi, 2 khi gọi sai.
"""

import argparse
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS_DIR = os.path.expanduser("~/Documents/.apelin-tools")
ENTITLEMENTS = os.path.join(TOOLS_DIR, "run-snippet.entitlements")

PROBE_PY = (
    "import importlib.util, sys\n"
    "bad = 0\n"
    "for i, path in enumerate(sys.argv[1:]):\n"
    "    try:\n"
    "        spec = importlib.util.spec_from_file_location('probe_%d' % i, path)\n"
    "        module = importlib.util.module_from_spec(spec)\n"
    "        spec.loader.exec_module(module)\n"
    "    except Exception as error:\n"
    "        print('%s: %s: %s' % (path, type(error).__name__, error))\n"
    "        bad += 1\n"
    "sys.exit(1 if bad else 0)\n"
)

PROBE_DATA = (
    "import json, plistlib, sys\n"
    "bad = 0\n"
    "for path in sys.argv[1:]:\n"
    "    try:\n"
    "        with open(path, 'rb') as handle:\n"
    "            if path.endswith('.json'):\n"
    "                json.load(handle)\n"
    "            else:\n"
    "                plistlib.load(handle)\n"
    "    except Exception as error:\n"
    "        print('%s: %s: %s' % (path, type(error).__name__, error))\n"
    "        bad += 1\n"
    "sys.exit(1 if bad else 0)\n"
)


def norm(path: str) -> str:
    """Tên tệp trên iOS có thể ở dạng NFD hay NFC; đưa hết về NFC để so sánh."""
    return unicodedata.normalize("NFC", path)


def repo_root() -> str:
    return norm(os.path.realpath(os.path.dirname(HERE)))


def script(name: str) -> str:
    return os.path.join(HERE, name)


def run(argv, cwd, timeout=900, env=None):
    started = time.monotonic()
    try:
        done = subprocess.run(argv, cwd=cwd, capture_output=True, text=True,
                              timeout=timeout, env=env)
        code = done.returncode
        output = done.stdout + done.stderr
    except subprocess.TimeoutExpired:
        code = 124
        output = "quá hạn chờ ({} giây)".format(timeout)
    return code, output, time.monotonic() - started


def load_swift_parse():
    path = script("check-swift-parse.py")
    spec = importlib.util.spec_from_file_location("check_swift_parse", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def swift_sdk() -> str:
    try:
        return load_swift_parse().DEFAULT_SDK
    except Exception:
        return "/var/mobile/Documents/wiki.qaq.apelin/SDKs/iphoneos16.4-7e4638db"


def changed_files(root: str):
    """Tệp đã đổi so với HEAD, cộng tệp mới chưa được git theo dõi."""
    names = []
    for argv in (["git", "diff", "--name-only", "HEAD"],
                 ["git", "ls-files", "--others", "--exclude-standard"]):
        code, output, _ = run(argv, root)
        if code == 0:
            names.extend(output.splitlines())
    seen, out = set(), []
    for name in names:
        name = name.strip()
        if not name or name in seen:
            continue
        seen.add(name)
        full = os.path.join(root, name)
        if os.path.isfile(full):
            out.append(full)
    return out


def show(output: str, limit: int = 30):
    lines = [line for line in output.strip().splitlines() if line.strip()]
    if not lines:
        return
    for line in lines[-limit:] if len(lines) > limit else lines:
        print("      " + line)


class Report:
    def __init__(self):
        self.rows = []

    def add(self, label, status, seconds, note=""):
        self.rows.append((label, status, seconds, note))

    def step(self, label, ok, seconds, note=""):
        self.add(label, "đạt" if ok else "LỖI", seconds, note)
        print("  %-6s %-42s %5.2fs %s" % ("đạt" if ok else "LỖI", label, seconds,
                                          note))
        return ok

    def skip(self, label, why):
        self.add(label, "bỏ qua", 0.0, why)
        print("  %-6s %-42s %5.2fs %s" % ("bỏ qua", label, 0.0, why))

    def failures(self):
        return [row for row in self.rows if row[1] == "LỖI"]

    def totals(self):
        counts = {"đạt": 0, "LỖI": 0, "bỏ qua": 0}
        seconds = 0.0
        for _, status, sec, _ in self.rows:
            counts[status] += 1
            seconds += sec
        return counts, seconds


def step_check(report, targets, root, full, fast):
    """Bước 1: cổng kiểm. Trả về True khi đạt."""
    if full:
        label = "kiểm cả kho (quick-check.sh --full)"
        argv = ["bash", script("quick-check.sh"), "--full"]
    else:
        rels = [norm(os.path.relpath(path, root)) for path in targets]
        argv = [sys.executable, script("code-check.py")]
        if fast:
            argv.append("--fast")
        argv.extend(rels)
        label = "kiểm theo tệp (code-check.py)"
    code, output, seconds = run(argv, root)
    ok = report.step(label, code == 0, seconds)
    show(output, limit=40 if not ok else 12)
    return ok


def step_smoke(report, targets, root):
    """Bước 2: chạy thử theo loại tệp. Trả về True khi không bước nào lỗi."""

    def bucket(ext):
        return [path for path in targets if path.endswith(ext)]

    ok_all = True
    cache = tempfile.mkdtemp(prefix="verify-pyc-")
    env = dict(os.environ, PYTHONPYCACHEPREFIX=cache)
    try:
        py = bucket(".py")
        if py:
            code, output, seconds = run(
                [sys.executable, "-c", PROBE_PY] + py, root, env=env)
            ok = report.step("chạy thử {} mô-đun Python".format(len(py)),
                             code == 0, seconds)
            ok_all = ok_all and ok
            show(output)
        data = bucket(".json") + bucket(".plist")
        if data:
            code, output, seconds = run(
                [sys.executable, "-c", PROBE_DATA] + data, root)
            ok = report.step("đọc thử {} tệp json/plist".format(len(data)),
                             code == 0, seconds)
            ok_all = ok_all and ok
            show(output)
        sh = bucket(".sh")
        for path in sh:
            code, output, seconds = run(["bash", "-n", path], root)
            ok = report.step("cú pháp shell {}".format(os.path.basename(path)),
                             code == 0, seconds)
            ok_all = ok_all and ok
            show(output)
        swift = bucket(".swift")
        if swift:
            report.skip("chạy thử {} tệp Swift".format(len(swift)),
                        "nguồn của app: chạy được là phải dựng cả app (CI); "
                        "tệp độc lập thì dùng --swift-run")
        others = [path for path in targets
                  if os.path.splitext(path)[1] not in
                  (".py", ".json", ".plist", ".sh", ".swift")]
        if others:
            kinds = ", ".join(sorted({os.path.splitext(p)[1] or "(không đuôi)"
                                      for p in others}))
            report.skip("chạy thử {} tệp khác".format(len(others)),
                        "chưa có cách chạy thử cho: " + kinds)
    finally:
        shutil.rmtree(cache, ignore_errors=True)
    return ok_all


def swift_run(report, paths, root, extra):
    """Dịch, ký rồi chạy một tệp Swift độc lập — như `run-snippet.py` cho C."""
    swiftc = shutil.which("swiftc")
    if not swiftc:
        report.skip("chạy thử Swift", "máy không có swiftc")
        return False
    sdk = swift_sdk()
    ldid = shutil.which("ldid")
    ok_all = True
    for path in paths:
        if not os.path.isfile(path):
            report.step("chạy thử " + os.path.basename(path), False, 0.0,
                        "không có tệp")
            ok_all = False
            continue
        work = tempfile.mkdtemp(prefix="verify-swift-")
        binary = os.path.join(work, "probe")
        try:
            code, output, seconds = run(
                [swiftc, "-sdk", sdk, "-target", "arm64-apple-ios16.0",
                 "-o", binary, path], root)
            if not report.step("dịch " + os.path.basename(path), code == 0,
                               seconds):
                show(output)
                ok_all = False
                continue
            show(output)
            if ldid:
                code, output, seconds = run([ldid, "-S" + ENTITLEMENTS, binary],
                                            root)
                if not report.step("ký " + os.path.basename(path), code == 0,
                                   seconds):
                    show(output)
                    ok_all = False
                    continue
            code, output, seconds = run([binary] + list(extra), root, timeout=120)
            ok = report.step("chạy " + os.path.basename(path), code == 0, seconds,
                             "(mã thoát {})".format(code))
            show(output)
            ok_all = ok_all and ok
        finally:
            shutil.rmtree(work, ignore_errors=True)
    return ok_all


def step_run_command(report, command, root, timeout):
    """Chạy thử bằng một lệnh do người gọi đưa."""
    code, output, seconds = run(["bash", "-c", command], root, timeout=timeout)
    ok = report.step("chạy thử: " + command[:38], code == 0, seconds,
                     "(mã thoát {})".format(code))
    show(output, limit=40)
    return ok


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Kiểm rồi chạy thử những tệp vừa sửa, kết bằng một câu kết luận.")
    parser.add_argument("files", nargs="*", help="tệp cần nghiệm thu")
    parser.add_argument("--changed", action="store_true",
                        help="lấy mọi tệp đã đổi so với HEAD")
    parser.add_argument("--full", action="store_true",
                        help="bước kiểm chạy cả bộ quick-check.sh --full")
    parser.add_argument("--fast", action="store_true",
                        help="bước kiểm bỏ trình biên dịch")
    parser.add_argument("--no-check", action="store_true", help="chỉ chạy thử")
    parser.add_argument("--run", metavar="LỆNH", help="chạy thử bằng lệnh này")
    parser.add_argument("--swift-run", nargs="+", metavar="TỆP",
                        help="dịch, ký và chạy tệp Swift độc lập")
    parser.add_argument("--timeout", type=int, default=300,
                        help="hạn chờ cho --run (giây)")
    args = parser.parse_args(argv)

    root = repo_root()
    targets = []
    for entry in args.files:
        full = norm(entry if os.path.isabs(entry) else os.path.join(root, entry))
        targets.append(os.path.realpath(full))
    if args.changed:
        targets.extend(changed_files(root))
    seen, uniq = set(), []
    for path in targets:
        if path in seen:
            continue
        seen.add(path)
        uniq.append(path)
    targets = uniq

    swift_targets = []
    for entry in (args.swift_run or []):
        full = norm(entry if os.path.isabs(entry) else os.path.join(root, entry))
        swift_targets.append(os.path.realpath(full))

    if not targets and not swift_targets and not args.run:
        parser.error("cần ít nhất một tệp, hoặc --changed, hoặc --run")

    print("Nghiệm thu {} tệp (gốc: {})".format(len(targets), root))
    report = Report()
    try:
        if targets and not args.no_check:
            print("Bước 1 — kiểm")
            step_check(report, targets, root, args.full, args.fast)
        if targets or swift_targets or args.run:
            print("Bước 2 — chạy thử")
            if args.run:
                step_run_command(report, args.run, root, args.timeout)
            else:
                if targets:
                    step_smoke(report, targets, root)
                if swift_targets:
                    swift_run(report, swift_targets, root, [])
    except KeyboardInterrupt:
        print("\n(người dùng dừng giữa chừng)", file=sys.stderr)
        return 130

    counts, seconds = report.totals()
    fails = report.failures()
    print()
    if fails:
        print("NGHIỆM THU CHƯA ĐẠT — {} bước lỗi:".format(len(fails)))
        for label, _, _, note in fails:
            print("  - {}{}".format(label, (" " + note) if note else ""))
    else:
        print("NGHIỆM THU ĐẠT — {} đạt, {} bỏ qua ({:.2f}s)".format(
            counts["đạt"], counts["bỏ qua"], seconds))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
