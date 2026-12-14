#!/usr/bin/env python3
"""Bộ đo nhỏ của C3 — trích dẫn có dấu nội dung (`code_citations`) và ghi nhớ có nguồn.

Vì sao có: hai chức năng ấy nói được "còn đúng / đã đổi / đã mất / chưa biết"
cho một tệp, và giữ ghi nhớ cùng nguồn trong một kho. Muốn nói chúng đúng thì
phải có một chỗ chạy được **trên mã thật**, đếm được số ca đạt, và **không luôn
báo rỗng** — nên có một ca đối chứng đọc một tệp thật của chính dự án này và đòi
thấy nó còn đúng. Tệp này là chỗ chạy ấy: nó biên dịch oracle cạnh **hai tệp thật**
của `ApelinCore` (không bao giờ là bản chép), ký rồi chạy, và đối chiếu từng dòng
oracle in ra với danh sách ca đã chốt ở đây. Oracle thiếu một ca thì bộ đo báo
`missing-case` và tính đỏ — bỏ một ca không phải là cách lấy xanh.

Dùng:
    python3 Scripts/ide-c3-measure.py --label c3-measure

In ra stdout **một khối JSON** cho máy đọc:
`{"label", "cases": {"total", "passed", "failed", "missing", "unlisted"},
"seconds": {"build", "sign", "run", "total"}, "rows": [...]}`.
Bằng chứng đầy đủ nằm ở `Attachments/IDEC3/<label>-<số>/result.json`.

Mã thoát: 0 mọi ca đạt · 1 có ca đỏ hoặc thiếu ca · 2 gọi sai · 69 thiếu swiftc/ldid.

FORK-PERSONALISATION: IDE C3 — small citation/memory measurement harness
(owner, 2026-12-14).
"""

from __future__ import annotations

import argparse
import datetime
import hashlib
import importlib.util
import json
import pathlib
import plistlib
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
DEFAULT_SDK = "/var/mobile/Documents/wiki.qaq.apelin/SDKs/iphoneos16.4-7e4638db"
TARGET = "arm64-apple-ios16.0"
TOOL_TIMEOUT = 240
EXIT_OK, EXIT_RED, EXIT_USAGE, EXIT_TOOL = 0, 1, 2, 69

# Nguồn thật đem biên dịch cùng oracle. Chúng đứng một mình được: chỉ Foundation,
# Darwin, CryptoKit — không mô-đun nào của kho, nên máy này biên dịch được.
SOURCES = [
    "Packages/ApelinKit/Sources/ApelinCore/MemoryStore.swift",
    "Packages/ApelinKit/Sources/ApelinCore/CanonicalPath.swift",
]
ORACLE = "Tests/IDEC3/CitationMemoryOracle.swift"

# Mỗi ca một dòng: mã ca và chức năng nó thuộc. Oracle phải trả đúng đủ những mã
# này; thiếu một mã là `missing-case`, thừa một mã là `unlisted-case`.
CASES = [
    ("a-source-in-this-project-is-found-and-current", "both"),
    ("a-name-already-in-the-store-is-refused", "memory"),
    ("replacing-a-record-overwrites-the-same-name", "memory"),
    ("a-changed-source-reports-stale", "both"),
    ("a-removed-source-reports-gone", "both"),
    ("a-deleted-record-does-not-come-back", "memory"),
    ("a-record-stays-in-its-own-project", "memory"),
    ("a-source-that-leaves-the-project-is-refused-and-unknown", "both"),
    ("an-unpinned-source-is-not-still-true", "both"),
]


def fail(code, message):
    print(message, file=sys.stderr)
    raise SystemExit(code)


def text_digest(path):
    """SHA-256 trên văn bản đã chuẩn hoá \\r\\n → \\n."""
    raw = pathlib.Path(path).read_bytes().replace(b"\r\n", b"\n")
    return hashlib.sha256(raw).hexdigest()


def normalizer():
    """Chuẩn hoá cú pháp cho bản swiftc 5.9.2 của máy (dấu phẩy cuối dòng…)."""
    spec = importlib.util.spec_from_file_location("swift_parse", ROOT / "Scripts/check-swift-parse.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.normalize_for_parser


def run_step(command, timeout=TOOL_TIMEOUT):
    label = pathlib.Path(str(command[0])).name
    start = time.monotonic()
    try:
        done = subprocess.run([str(part) for part in command], capture_output=True, text=True,
                              timeout=timeout)
        return {"argv": label, "exit": done.returncode,
                "seconds": round(time.monotonic() - start, 3),
                "stdout": done.stdout, "stderr": done.stderr[-4000:]}
    except FileNotFoundError:
        return {"argv": label, "exit": None, "seconds": 0.0, "infra": "not found"}
    except subprocess.TimeoutExpired:
        return {"argv": label, "exit": None, "seconds": round(time.monotonic() - start, 3),
                "infra": "timeout"}


def parse_rows(text):
    """Đọc JSON mà oracle in ra, hoặc None khi nó không in gì đọc được."""
    stripped = text.lstrip()
    if not stripped.startswith("["):
        return None
    try:
        rows = json.loads(stripped)
    except ValueError:
        return None
    if not isinstance(rows, list):
        return None
    return [row for row in rows if isinstance(row, dict)]


def judge(rows):
    """Đối chiếu dòng oracle trả về với danh sách ca đã chốt.

    Một ca qua khi **mọi** dòng cho ca ấy đều `pass`. Ca thiếu là `missing-case`,
    ca lạ là `unlisted-case` — cả hai tính đỏ, không phải một con số nhỏ hơn.
    """
    seen = {}
    for row in rows:
        seen.setdefault(str(row.get("case")), []).append(row.get("pass") is True)
    verdicts = []
    for name, feature in CASES:
        found = seen.pop(name, None)
        if found is None:
            verdicts.append({"case": name, "feature": feature, "outcome": "missing-case",
                             "detail": "oracle không trả dòng nào cho ca này"})
        elif all(found):
            verdicts.append({"case": name, "feature": feature, "outcome": "pass",
                             "detail": f"{len(found)} dòng đều đạt"})
        else:
            verdicts.append({"case": name, "feature": feature, "outcome": "red",
                             "detail": f"{sum(found)}/{len(found)} dòng đạt"})
    for unknown in sorted(seen):
        verdicts.append({"case": unknown, "feature": "unknown", "outcome": "unlisted-case",
                         "detail": "oracle trả về ca không có trong danh sách đã chốt"})
    return verdicts


def parse_args():
    parser = argparse.ArgumentParser(description="Bộ đo C3: trích dẫn có dấu nội dung và ghi nhớ có nguồn.")
    parser.add_argument("--label", required=True, help="tên lượt chạy (chữ, số, gạch nối)")
    parser.add_argument("--sdk", default=DEFAULT_SDK, help="đường dẫn SDK iPhoneOS")
    return parser.parse_args()


def main():
    args = parse_args()
    if not args.label.replace("-", "").isalnum():
        fail(EXIT_USAGE, "nhãn chỉ gồm chữ, số và gạch nối")
    for relative in SOURCES + [ORACLE]:
        if not (ROOT / relative).is_file():
            fail(EXIT_USAGE, "không thấy tệp nguồn: " + relative)

    out = ROOT / "Attachments/IDEC3" / (args.label + "-" + str(time.time_ns()))
    out.mkdir(parents=True, exist_ok=False)
    normalize = normalizer()

    # Chép bản đã chuẩn hoá của nguồn thật và oracle vào thư mục lượt chạy.
    names = []
    for relative in SOURCES + [ORACLE]:
        name = pathlib.Path(relative).name
        source = (ROOT / relative).read_text(encoding="utf-8")
        (out / name).write_text(normalize(source), encoding="utf-8")
        names.append(name)

    entitlements = out / "Oracle.entitlements"
    with entitlements.open("wb") as handle:
        plistlib.dump({
            "platform-application": True,
            "com.apple.private.security.no-sandbox": True,
            "com.apple.private.security.container-required": False,
        }, handle)

    record = {
        "label": args.label,
        "at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "harness_sha256": text_digest(pathlib.Path(__file__).resolve()),
        "oracle_sha256": text_digest(ROOT / ORACLE),
        "sources": {relative: text_digest(ROOT / relative) for relative in SOURCES},
        "sdk": args.sdk,
        "cases": [], "rows": [], "commands": [],
    }

    for tool in ("swiftc", "ldid"):
        found = subprocess.run(["sh", "-c", f"command -v {tool}"], capture_output=True, text=True)
        if found.returncode != 0:
            record["infra"] = f"thiếu {tool}"
            (out / "result.json").write_text(json.dumps(record, indent=2, ensure_ascii=False), encoding="utf-8")
            fail(EXIT_TOOL, f"infra: thiếu {tool} — bộ đo không chạy được ở đây; bằng chứng: {out / 'result.json'}")

    compiler = ["swiftc", "-parse-as-library", "-target", TARGET, "-sdk", args.sdk]
    compiler += [out / name for name in names]
    compiler += ["-o", out / "oracle"]
    build = run_step(compiler)
    record["commands"].append(build)
    if build["exit"] != 0:
        record["infra"] = "oracle không biên dịch được"
        record["cases"] = judge([])
        (out / "result.json").write_text(json.dumps(record, indent=2, ensure_ascii=False), encoding="utf-8")
        fail(EXIT_RED, "oracle không biên dịch được — xem " + str(out / "result.json"))

    sign = run_step(["ldid", "-S" + str(entitlements), out / "oracle"])
    record["commands"].append(sign)
    if sign["exit"] != 0:
        record["infra"] = "ký oracle thất bại"
        record["cases"] = judge([])
        (out / "result.json").write_text(json.dumps(record, indent=2, ensure_ascii=False), encoding="utf-8")
        fail(EXIT_RED, "ký oracle thất bại — xem " + str(out / "result.json"))

    # Thư mục làm việc cho các ca, và chính gốc dự án cho ca đối chứng.
    fixture = out / "fixture"
    run = run_step([out / "oracle", fixture, ROOT])
    record["commands"].append(run)
    rows = parse_rows(run.get("stdout", ""))
    if rows is None:
        record["infra"] = "oracle không in JSON đọc được"
        record["cases"] = judge([])
        (out / "result.json").write_text(json.dumps(record, indent=2, ensure_ascii=False), encoding="utf-8")
        fail(EXIT_RED, "oracle không chạy được ở đây — xem " + str(out / "result.json"))

    record["rows"] = rows
    verdicts = judge(rows)
    record["cases"] = verdicts

    passed = sum(1 for item in verdicts if item["outcome"] == "pass")
    failed = sum(1 for item in verdicts if item["outcome"] == "red")
    missing = sum(1 for item in verdicts if item["outcome"] == "missing-case")
    unlisted = sum(1 for item in verdicts if item["outcome"] == "unlisted-case")

    seconds = {
        "build": build["seconds"], "sign": sign["seconds"], "run": run["seconds"],
        "total": round(build["seconds"] + sign["seconds"] + run["seconds"], 3),
    }
    summary = {
        "label": args.label, "at": record["at"], "sdk": args.sdk,
        "cases": {"total": len(CASES), "passed": passed, "failed": failed,
                  "missing": missing, "unlisted": unlisted},
        "seconds": seconds,
        "verdict": "green" if (passed == len(CASES) and not unlisted) else "red",
        "evidence": str(out / "result.json"),
        "rows": [{"case": row.get("case"), "feature": row.get("feature"),
                  "pass": row.get("pass"), "detail": row.get("detail")} for row in rows],
    }
    (out / "result.json").write_text(json.dumps({**record, "summary": summary}, indent=2, ensure_ascii=False),
                                      encoding="utf-8")
    lines = [f"# Bộ đo C3 — {args.label}", "",
             f"- kết luận: **{summary['verdict']}** · ca {passed}/{len(CASES)} đạt"
             f" ({failed} đỏ, {missing} thiếu, {unlisted} lạ)",
             f"- thời gian: biên dịch {seconds['build']}s · ký {seconds['sign']}s"
             f" · chạy {seconds['run']}s · tổng {seconds['total']}s", "",
             "| ca | chức năng | kết quả | ghi chú |", "|---|---|---|---|"]
    lines += [f"| `{item['case']}` | {item['feature']} | {item['outcome']} | {item['detail']} |"
              for item in verdicts]
    (out / "report.md").write_text("\n".join(lines) + "\n", encoding="utf-8")

    print(json.dumps(summary, indent=2, ensure_ascii=False))
    print(f"kết luận: {summary['verdict']} · ca {passed}/{len(CASES)} đạt"
          f" · {seconds['total']}s · bằng chứng {out / 'result.json'}", file=sys.stderr)
    return EXIT_OK if summary["verdict"] == "green" else EXIT_RED


if __name__ == "__main__":
    raise SystemExit(main())
