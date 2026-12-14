#!/usr/bin/env python3
"""Bộ đo của C4 — ba vai, ngân sách vòng lặp, chỉ mục ca kiểm, báo cáo.

Vì sao có: lộ trình "Apelin IDE AI" §9 chốt rằng một model đọc bản vá của chính
nó **không** phải kiểm độc lập, và "một model khác đồng ý" cũng không phải test
qua. Muốn nói một bản vá đúng thì phải có một **oracle** quyết định được, đỏ
trước / xanh sau, chạy trên nguồn thật, trong một ngân sách đã chốt. Tệp này là
bộ đo ấy; nó không phán đoán bằng lời, chỉ đọc kết quả oracle và đối chiếu luật.

Ba vai, ghi trong mã chứ không chỉ trong lời dặn:

- **người viết** (`--writer`) sửa mã trong `writer_scope` của chỉ mục;
- **người kiểm** (`--verifier`) chạy bộ đo; phải **khác** người viết, nếu không
  bộ đo từ chối chạy (`self-verification`);
- **bộ đo** (tệp này) biên dịch, chạy, đối chiếu dấu vân tay oracle, kiểm vùng
  giao của bản vá, đếm ngân sách, phân loại đỏ và ghi báo cáo.

Luật nó cưỡng chế được bằng mã:

- mã ca có trong chỉ mục mà oracle không trả dòng nào ⇒ `missing-case`, tính đỏ;
- oracle đổi ngoài `--freeze` ⇒ từ chối chạy (`oracle-changed`);
- bản vá chạm tệp ngoài `writer_scope`, hoặc chạm `never_writable` ⇒ từ chối;
- mỗi ca phải **đỏ được**: bộ đo chạy lại từng ca ở chế độ `mutate:<ca>` và đòi
  đúng ca ấy đỏ (`vacuous-case` nếu không);
- `--round` vượt `rounds` trong ngân sách ⇒ từ chối (`budget-exhausted`);
- ca holdout bị niêm phong ở `--mode dev`, chỉ hiện con số; lượt `final` không có
  ca holdout, hoặc còn ca màn hình chưa kiểm, thì **không** phải bằng chứng;
- `tokens`/`cost` còn `null` ⇒ `--with-model` bị từ chối (unknown, không phải 0);
- thiếu `swiftc`/`ldid`/SDK ⇒ loại `infra`, không tính là lỗi sản phẩm.

Mã thoát: 0 xanh đủ bằng chứng · 1 đỏ sản phẩm · 2 gọi sai · 3 bị từ chối theo
luật · 69 thiếu công cụ.

Dùng:
    python3 Scripts/ide-c4-harness.py --label c4-plan --mode plan --writer w --verifier v
    python3 Scripts/ide-c4-harness.py --label c4-dev-1 --mode dev --round 1 --writer w --verifier v
    python3 Scripts/ide-c4-harness.py --label c4-final --mode final --round 2 --writer w --verifier v
    python3 Scripts/ide-c4-harness.py --label c4-freeze --mode plan --freeze --writer w --verifier v

FORK-PERSONALISATION: IDE C4 — independent verification harness (owner, 2026-12-14).
"""

from __future__ import annotations

import argparse
import datetime
import fnmatch
import hashlib
import importlib.util
import json
import pathlib
import plistlib
import re
import shutil
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
SELF = ROOT / "Scripts/ide-c4-harness.py"
INDEX_PATH = ROOT / "Tests/IDEC4/cases.json"
DEFAULT_SDK = "/var/mobile/Documents/wiki.qaq.apelin/SDKs/iphoneos16.4-7e4638db"
TARGET = "arm64-apple-ios16.0"
TOOL_TIMEOUT = 240
EXIT_OK, EXIT_RED, EXIT_USAGE, EXIT_REFUSED, EXIT_TOOL = 0, 1, 2, 3, 69
# Vì sao từ chối, tách khỏi "đỏ sản phẩm": một lượt không chạy được hoặc không có
# bằng chứng thì không được đọc thành "bản vá sai".
REFUSING = ("infra", "vacuous-case", "mutation-spill", "unlisted-case", "missing-case",
            "holdout-missing", "runtime-pending", "retired-holdout", "blocked-deadline")
REDDENING = ("product", "flaky")


def fail(code, message):
    print(message, file=sys.stderr)
    raise SystemExit(code)


# ---------------------------------------------------------------- chỉ mục

def read_index():
    if not INDEX_PATH.is_file():
        fail(EXIT_USAGE, "không thấy chỉ mục: " + str(INDEX_PATH))
    index = json.loads(INDEX_PATH.read_text(encoding="utf-8"))
    for key in ("groups", "writer_scope", "never_writable", "budget"):
        if key not in index:
            fail(EXIT_USAGE, "chỉ mục thiếu khoá: " + key)
    if index["budget"].get("rounds", 0) < 1:
        fail(EXIT_USAGE, "ngân sách phải cho ít nhất một vòng")
    return index


def text_digest(path):
    """Băm trên văn bản đã chuẩn hoá \\r\\n → \\n, nên Windows và máy cho cùng số."""
    raw = pathlib.Path(path).read_bytes().replace(b"\r\n", b"\n")
    return hashlib.sha256(raw).hexdigest()


def check_oracles(index):
    """Dấu vân tay oracle: lệch nghĩa là thứ không được chạm đã bị chạm."""
    stale = []
    for group in index["groups"]:
        path = ROOT / group["oracle"]
        if not path.is_file():
            stale.append({"oracle": group["oracle"], "problem": "missing"})
            continue
        found = text_digest(path)
        if found != group["oracle_sha256"]:
            stale.append({"oracle": group["oracle"], "problem": "changed",
                          "recorded": group["oracle_sha256"], "found": found})
    return stale


def freeze(index):
    """Niêm yết lại dấu vân tay oracle — việc của người kiểm, và được ghi lại."""
    digests = {group["oracle"]: text_digest(ROOT / group["oracle"]) for group in index["groups"]}
    text = INDEX_PATH.read_text(encoding="utf-8")
    pattern = re.compile(r'("oracle":\s*"([^"]+)",\s*\n\s*"oracle_sha256":\s*")[^"]*(")')

    def replace(match):
        path = match.group(2)
        return match.group(1) + digests[path] + match.group(3) if path in digests else match.group(0)

    INDEX_PATH.write_text(pattern.sub(replace, text), encoding="utf-8")
    return digests


# ------------------------------------------------------------- vùng giao

def git_lines(*argv):
    try:
        done = subprocess.run(["git", *argv], cwd=ROOT, capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if done.returncode != 0:
        return None
    return [line for line in done.stdout.splitlines() if line.strip()]


def changed_files(base):
    """Tệp bản vá chạm: so với `base`, cộng tệp chưa được theo dõi."""
    diff = git_lines("diff", "--name-only", base)
    untracked = git_lines("ls-files", "--others", "--exclude-standard")
    if diff is None or untracked is None:
        return None
    return sorted(set(diff) | set(untracked))


def matches_any(path, patterns):
    return any(fnmatch.fnmatchcase(path, pattern) for pattern in patterns)


def check_scope(index, base):
    files = changed_files(base)
    if files is None:
        return {"checked": False, "reason": "git không trả lời", "changed": [],
                "out_of_scope": [], "never_writable": []}
    ignored = index.get("ignored_in_scope_check", [])
    considered = [path for path in files if not matches_any(path, ignored)]
    return {
        "checked": True, "base": base,
        "changed": considered[:12], "changed_total": len(considered),
        "out_of_scope": [path for path in considered if not matches_any(path, index["writer_scope"])],
        "never_writable": [path for path in considered if matches_any(path, index["never_writable"])],
    }


# ---------------------------------------------------------------- biên dịch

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
        # `stdout` giữ nguyên: nó là JSON của oracle, và cắt bớt sẽ làm bộ đo
        # không đọc được kết quả rồi xếp oan thành `infra`.
        return {"argv": label, "exit": done.returncode,
                "seconds": round(time.monotonic() - start, 3),
                "stdout": done.stdout, "stderr": done.stderr[-4000:]}
    except FileNotFoundError:
        return {"argv": label, "exit": None, "seconds": 0.0, "infra": "not found"}
    except subprocess.TimeoutExpired:
        return {"argv": label, "exit": None, "seconds": round(time.monotonic() - start, 3),
                "infra": "timeout"}


def prepare_sources(group, out, normalize):
    """Chép nguồn thật của kho vào thư mục lượt chạy, đã chuẩn hoá, và ghép oracle."""
    step = group["compile"]
    names = []
    for relative in step["sources"]:
        source = (ROOT / relative).read_text(encoding="utf-8")
        for line in step.get("strip_lines", {}).get(relative, []):
            if line not in source:
                fail(EXIT_USAGE, "không thấy dòng cần bỏ trong " + relative)
            source = source.replace(line, "")
        name = pathlib.Path(relative).name
        (out / name).write_text(normalize(source), encoding="utf-8")
        names.append(name)
    slice_spec = step.get("model_slice")
    if slice_spec:
        source = (ROOT / slice_spec["file"]).read_text(encoding="utf-8")
        start, end = source.index(slice_spec["from"]), source.index(slice_spec["to"])
        (out / "Model.swift").write_text(normalize(source[start:end]), encoding="utf-8")
        names.append("Model.swift")
    (out / "Oracle.swift").write_text(normalize((ROOT / group["oracle"]).read_text(encoding="utf-8")),
                                      encoding="utf-8")
    names.append("Oracle.swift")
    return names


def build(group, out, names, sdk):
    entitlements = out / "Tool.entitlements"
    with entitlements.open("wb") as handle:
        plistlib.dump({
            "platform-application": True,
            "com.apple.private.security.no-sandbox": True,
            "com.apple.private.security.container-required": False,
        }, handle)
    command = ["swiftc"]
    if group["compile"]["kind"] == "parse-as-library":
        command.append("-parse-as-library")
    command += ["-target", group["compile"].get("target", TARGET), "-sdk", sdk]
    command += [out / name for name in names]
    command += ["-o", out / "oracle"]
    record = {"build": run_step(command)}
    if record["build"]["exit"] == 0:
        record["sign"] = run_step(["ldid", "-S" + str(entitlements), out / "oracle"])
    return record


def parse_rows(text):
    """Đọc JSON mà oracle in ra, hoặc None khi nó không in gì đọc được."""
    stripped = text.lstrip()
    if not stripped.startswith("["):
        return None
    try:
        rows = json.loads(stripped)
    except ValueError:
        return None
    return rows if isinstance(rows, list) else None


def run_oracle(out, fixture, mutate=None, deadline=None):
    if deadline is not None and time.monotonic() > deadline:
        return {"argv": "oracle", "exit": None, "seconds": 0.0, "blocked": "deadline", "rows": None}
    command = [out / "oracle", fixture]
    if mutate:
        command.append("mutate:" + mutate)
    step = run_step(command)
    step["rows"] = parse_rows(step.get("stdout", ""))
    return step


# ------------------------------------------------------------- phán kết quả

def row(case_id, kind, outcome, detail=""):
    return {"id": case_id, "kind": kind, "outcome": outcome, "detail": detail}


def bulk_rows(group, outcome, detail):
    return [row(case["id"], case["kind"], outcome, detail) for case in group["cases"]]


def judge(group, rows):
    """Một ca qua khi mọi lần chạy đều nói pass; lệch nhau là flaky, không phải qua."""
    per_case = {}
    for item in rows:
        per_case.setdefault(str(item.get("case")), []).append(item.get("pass") is True)
    outcomes = []
    for case in group["cases"]:
        verdicts = per_case.pop(case["id"], None)
        if verdicts is None:
            outcomes.append(row(case["id"], case["kind"], "missing-case",
                                "oracle không trả dòng nào cho ca này"))
        elif all(verdicts):
            outcomes.append(row(case["id"], case["kind"], "pass", f"{len(verdicts)} lần xanh"))
        elif not any(verdicts):
            outcomes.append(row(case["id"], case["kind"], "product", f"{len(verdicts)} lần đều đỏ"))
        else:
            outcomes.append(row(case["id"], case["kind"], "flaky",
                                f"{sum(verdicts)}/{len(verdicts)} lần xanh"))
    for unknown in sorted(per_case):
        outcomes.append(row(str(unknown), "unknown", "unlisted-case",
                            "oracle trả về ca không có trong chỉ mục"))
    return outcomes


def mutation_check(group, out, fixture, outcomes, deadline=None):
    """Mỗi ca phải đỏ được: chạy lại đúng ca ấy ở chế độ mutation.

    Chỉ ca đang xanh mới đáng đảo: một ca đã đỏ vì lỗi thật thì lượt đảo chỉ làm
    nó xanh trở lại, và đọc điều đó thành "ca rỗng" sẽ đổi một lỗi sản phẩm thành
    một lần từ chối — đúng thứ không được phép xảy ra.
    """
    passing = {item["id"] for item in outcomes if item["outcome"] == "pass"}
    results = []
    seconds = 0.0
    for case in group["cases"]:
        if case["id"] not in passing:
            results.append(row(case["id"], case["kind"], "skipped-because-red",
                               "ca đã đỏ ở lượt thường; lượt đảo không nói thêm gì"))
            continue
        step = run_oracle(out, fixture, mutate=case["id"], deadline=deadline)
        seconds += step.get("seconds", 0.0)
        if step.get("blocked") == "deadline":
            results.append(row(case["id"], case["kind"], "blocked-deadline",
                               "hết hạn thời gian của lượt trước lượt đảo"))
            continue
        if step.get("rows") is None:
            results.append(row(case["id"], case["kind"], "infra", "lượt mutation không chạy được"))
            continue
        flipped = {str(item.get("case")): item.get("pass") is True for item in step["rows"]}
        if flipped.get(case["id"]) is not False:
            results.append(row(case["id"], case["kind"], "vacuous-case",
                               "đảo kết luận mà ca vẫn xanh: ca này không quyết định gì"))
            continue
        spilled = sorted(name for name, ok in flipped.items() if name != case["id"] and not ok)
        if spilled:
            results.append(row(case["id"], case["kind"], "mutation-spill",
                               "đảo một ca làm đỏ thêm: " + ", ".join(spilled)))
        else:
            results.append(row(case["id"], case["kind"], "red-as-required"))
    return results, round(seconds, 3)


def run_group(group, out, args, normalize, notes, deadline=None):
    work = out / group["id"]
    work.mkdir(exist_ok=True)
    report = {"id": group["id"], "invariant": group["invariant"], "oracle": group["oracle"],
              "cases": [], "mutation": [], "sealed": 0, "seconds": 0.0, "mutation_seconds": 0.0}
    selected = group
    if args.mode == "dev":
        report["sealed"] = sum(1 for case in group["cases"] if case["kind"] == "holdout")
        selected = dict(group, cases=[case for case in group["cases"] if case["kind"] != "holdout"])

    names = prepare_sources(group, work, normalize)
    report.update(build(group, work, names, args.sdk))
    if report["build"]["exit"] != 0:
        report["cases"] = bulk_rows(selected, "infra", "oracle không biên dịch được")
        notes.append(f"infra: nhóm {group['id']} không biên dịch được — xem result.json;"
                     " đây không phải lỗi sản phẩm")
        return report
    if report["sign"]["exit"] != 0:
        report["cases"] = bulk_rows(selected, "infra", "ký oracle thất bại")
        notes.append(f"infra: ký oracle nhóm {group['id']} thất bại")
        return report

    fixture = work / "fixture"
    fixture.mkdir(exist_ok=True)
    rows = []
    seconds = 0.0
    for _ in range(max(1, int(group["compile"].get("trials", 1)))):
        step = run_oracle(work, str(fixture), deadline=deadline)
        seconds += step.get("seconds", 0.0)
        if step.get("blocked") == "deadline":
            report["cases"] = bulk_rows(selected, "blocked-deadline", "hết hạn thời gian của lượt")
            notes.append("blocked-deadline: hết hạn thời gian — phần đã chạy được giữ nguyên,"
                         " phần còn lại không chạy")
            report["seconds"] = round(seconds, 3)
            return report
        if step.get("rows") is None:
            report["cases"] = bulk_rows(selected, "infra", "oracle không in JSON đọc được")
            notes.append(f"infra: oracle nhóm {group['id']} không chạy được ở đây")
            return report
        rows.extend(step["rows"])
    report["seconds"] = round(seconds, 3)

    outcomes = judge(selected, rows)
    if args.mode == "final":
        outcomes = retire_exposed(group, outcomes)
    report["cases"] = outcomes
    report["mutation"], report["mutation_seconds"] = mutation_check(
        selected, work, str(fixture), outcomes, deadline=deadline)
    return report


def retire_exposed(group, outcomes):
    """Ca holdout đã lộ qua phản hồi thì nghỉ hưu, không được tính là bằng chứng.

    Một ca đã dùng để sửa mã thì lần chạy lại trên chính nó không chứng minh gì;
    muốn tính nó thì phải chuyển sang `regression` và đưa vào một ca chưa dùng.
    """
    exposed = {case["id"] for case in group["cases"]
               if case["kind"] == "holdout" and case.get("exposed")}
    if not exposed:
        return outcomes
    return [dict(item, outcome="retired-holdout",
                 detail="ca holdout đã lộ: chuyển sang regression và thay bằng ca chưa dùng")
            if item["id"] in exposed else item for item in outcomes]


# ------------------------------------------------------------------ báo cáo

def summarise(group_reports, scope, budget, verdict):
    counts = {}
    for report in group_reports:
        for outcome in report["cases"]:
            counts[outcome["outcome"]] = counts.get(outcome["outcome"], 0) + 1
        for outcome in report["mutation"]:
            counts["mutation:" + outcome["outcome"]] = counts.get("mutation:" + outcome["outcome"], 0) + 1
    return {"verdict": verdict, "cases": counts,
            "seconds": {report["id"]: {"build": report.get("build", {}).get("seconds", 0),
                                       "cases": report.get("seconds", 0),
                                       "mutation": report.get("mutation_seconds", 0)}
                        for report in group_reports},
            "cost": {"tokens": "unknown", "money": "unknown"},
            "out_of_scope": scope.get("out_of_scope", []),
            "never_writable": scope.get("never_writable", []),
            "budget": budget}


def write_report(out, record):
    (out / "result.json").write_text(json.dumps(record, indent=2, ensure_ascii=False), encoding="utf-8")
    lines = [f"# Bộ đo C4 — {record['label']}", "",
             f"- lượt: `{record['mode']}` vòng `{record['round']}` · người viết `{record['writer']}`"
             f" · người kiểm `{record['verifier']}`",
             f"- kết luận: **{record['summary']['verdict']}**",
             f"- ngân sách: `{json.dumps(record['budget'], ensure_ascii=False)}`",
             f"- vùng giao: đã xét {record['scope'].get('changed_total', 0)} tệp,"
             f" ngoài vùng {len(record['scope'].get('out_of_scope', []))},"
             f" tệp cấm {len(record['scope'].get('never_writable', []))}",
             f"- đỏ-trước/xanh-sau: {len(record.get('carried', []))} ca"
             f" · số lần niêm yết lại oracle: {record.get('oracle_changes', 0)}",
             f"- thời gian đã dùng: {record.get('seconds_used', 0)}s"]
    for item in record.get("carried", []):
        lines.append(f"  - `{item['group']}/{item['case']}`: {item['was']} → {item['now']}")
    for report in record["groups"]:
        lines += ["", f"## Nhóm `{report['id']}` — {report['invariant']}", "",
                  f"biên dịch {report.get('build', {}).get('seconds', 0)}s · "
                  f"chạy ca {report.get('seconds', 0)}s · lượt mutation "
                  f"{report.get('mutation_seconds', 0)}s", "",
                  "| ca | loại | kết quả | ghi chú |", "|---|---|---|---|"]
        lines += [f"| `{item['id']}` | {item['kind']} | {item['outcome']} | {item['detail']} |"
                  for item in report["cases"]]
        if report["mutation"]:
            lines += ["", "Kiểm bằng mutation (mỗi ca phải đỏ được): "
                      + ", ".join(f"`{item['id']}` {item['outcome']}" for item in report["mutation"])]
        if report["sealed"]:
            lines += ["", f"Ca holdout còn niêm phong: {report['sealed']} — chỉ hiện con số."]
    if record["runtime"]:
        lines += ["", "## Ca phải kiểm trên màn hình (không quyết được bằng oracle)", ""]
        lines += [f"- `{item['id']}` ({item['outcome']}): {item['invariant']} — {item['how']}"
                  for item in record["runtime"]]
    if record["notes"]:
        lines += ["", "## Ghi chú", ""] + ["- " + note for note in record["notes"]]
    (out / "report.md").write_text("\n".join(lines) + "\n", encoding="utf-8")


# ------------------------------------------------------------------ trạng thái

def state_path(label):
    return ROOT / "Attachments/IDE-C4" / label / "state.json"


def load_state(label):
    path = state_path(label)
    if not path.is_file():
        return {"label": label, "rounds": [], "freezes": []}
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except ValueError:
        return {"label": label, "rounds": [], "freezes": []}


def save_state(label, state):
    path = state_path(label)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(state, indent=2, ensure_ascii=False), encoding="utf-8")


def case_map(groups):
    return {group["id"]: {item["id"]: item["outcome"] for item in group["cases"]} for group in groups}


def carried(state, groups, round_number):
    """Ca đỏ ở lượt trước mà lượt này xanh — B08 đỏ-trước/xanh-sau, đo được.

    Không có số này thì "đã sửa xong" chỉ là lời nói: cùng một ca phải đỏ thật ở
    lượt trước và xanh ở lượt này, trên cùng chỉ mục và cùng ngân sách.
    """
    now = case_map(groups)
    previous = {}
    for entry in state.get("rounds", []):
        if entry.get("round", 0) < round_number:
            for group_id, cases in entry.get("cases", {}).items():
                previous[group_id] = cases
    result = []
    for group_id, cases in now.items():
        for case_id, outcome in cases.items():
            was = previous.get(group_id, {}).get(case_id)
            if was in REDDENING and outcome == "pass":
                result.append({"group": group_id, "case": case_id, "was": was, "now": outcome})
    return result


def holdout_ids(index):
    return [case["id"] for group in index["groups"] for case in group["cases"]
            if case["kind"] == "holdout"]


# --------------------------------------------------------------------- chạy

def parse_args():
    parser = argparse.ArgumentParser(description="Bộ đo C4: ba vai, ngân sách, chỉ mục ca kiểm.")
    parser.add_argument("--label", required=True, help="tên lượt chạy (chữ, số, gạch nối)")
    parser.add_argument("--mode", choices=["plan", "dev", "final"], default="plan")
    parser.add_argument("--writer", required=True, help="nhãn người viết bản vá")
    parser.add_argument("--verifier", required=True, help="nhãn người kiểm; phải khác người viết")
    parser.add_argument("--round", type=int, default=1, help="vòng sửa thứ mấy")
    parser.add_argument("--group", default="all", help="recovery | diagnostics | all")
    parser.add_argument("--budget", help="tệp JSON ghi đè ngân sách của chỉ mục")
    parser.add_argument("--patch-base", default="HEAD", help="mốc so bản vá của người viết")
    parser.add_argument("--sdk", default=DEFAULT_SDK)
    parser.add_argument("--freeze", action="store_true", help="niêm yết lại dấu vân tay oracle")
    parser.add_argument("--with-model", action="store_true", help="lượt có model thật (cần trần token/tiền)")
    parser.add_argument("--human", choices=["reject"], help="người dùng từ chối ⇒ dừng ngay")
    return parser.parse_args()


def selected_groups(index, wanted):
    if wanted == "all":
        return index["groups"]
    groups = [group for group in index["groups"] if group["id"] == wanted]
    if not groups:
        fail(EXIT_USAGE, "không có nhóm nào tên " + wanted)
    return groups


def main():
    args = parse_args()
    if not args.label.replace("-", "").isalnum():
        fail(EXIT_USAGE, "nhãn chỉ gồm chữ, số và gạch nối")
    index = read_index()
    if args.budget:
        index["budget"] = json.loads(pathlib.Path(args.budget).read_text(encoding="utf-8"))
    notes = []

    # Ba vai: người kiểm không được là người viết. Đây là cảnh "model tự đọc bản
    # vá của chính nó", đúng thứ lộ trình cấm gọi là kiểm độc lập.
    if args.writer == args.verifier:
        fail(EXIT_REFUSED, "từ chối: người kiểm trùng người viết — một model tự đọc bản vá "
                           "của mình không phải kiểm độc lập")
    if args.human == "reject":
        fail(EXIT_REFUSED, "từ chối: người dùng đã từ chối — dừng, giữ nguyên bản vá và bằng chứng")
    if args.freeze:
        digests = freeze(index)
        state = load_state(args.label)
        state.setdefault("freezes", []).append({
            "at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
            "by": args.verifier, "style": "oracle_sha256", "digests": digests})
        state["label"] = args.label
        save_state(args.label, state)
        print(json.dumps({"frozen": digests, "by": args.verifier,
                          "recorded": str(state_path(args.label))}, indent=2, ensure_ascii=False))
        return EXIT_OK

    stale = check_oracles(index)
    if stale:
        fail(EXIT_REFUSED, "từ chối: oracle đã đổi ngoài --freeze — "
                           + json.dumps(stale, ensure_ascii=False))

    budget = index["budget"]
    if args.round > budget["rounds"]:
        fail(EXIT_REFUSED, f"từ chối: budget-exhausted — vòng {args.round} vượt trần "
                           f"{budget['rounds']} — dừng 100%")
    if args.with_model and (budget.get("tokens") is None or budget.get("cost") is None):
        fail(EXIT_REFUSED, "từ chối: chưa chốt trần token/tiền (đang là unknown, không phải 0) — "
                           "không mở vòng có model thật")

    scope = check_scope(index, args.patch_base)
    groups = selected_groups(index, args.group)

    if args.mode == "plan":
        print(json.dumps({
            "label": args.label, "mode": "plan", "writer": args.writer, "verifier": args.verifier,
            "budget": budget, "scope": scope,
            "groups": [{"id": group["id"], "oracle": group["oracle"],
                        "oracle_sha256": group["oracle_sha256"],
                        "cases": [case["id"] for case in group["cases"]]} for group in groups],
            "runtime": [case["id"] for case in index.get("runtime", [])],
            "holdout": holdout_ids(index),
        }, indent=2, ensure_ascii=False))
        print("kế hoạch hợp lệ: chỉ mục đọc được, dấu vân tay oracle khớp, ngân sách trong trần")
        return EXIT_OK

    # Một lượt thật thì bản vá phải nằm trong vùng giao; ở chế độ plan chỉ báo.
    if scope["never_writable"]:
        fail(EXIT_REFUSED, "từ chối: bản vá chạm tệp không được chạm — "
                           + ", ".join(scope["never_writable"]))
    if scope["out_of_scope"]:
        fail(EXIT_REFUSED, "từ chối: bản vá ra ngoài vùng giao — " + ", ".join(scope["out_of_scope"]))

    out_root = ROOT / "Attachments/IDE-C4"
    out = out_root / (args.label + "-" + str(time.time_ns()))
    out.mkdir(parents=True, exist_ok=False)
    record = {
        "label": args.label, "mode": args.mode, "round": args.round,
        "writer": args.writer, "verifier": args.verifier,
        "at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "harness_sha256": text_digest(SELF), "index_sha256": text_digest(INDEX_PATH),
        "sdk": args.sdk, "budget": budget, "scope": scope,
        "groups": [], "runtime": [], "notes": [], "summary": {},
    }

    if not shutil.which("swiftc") or not shutil.which("ldid"):
        notes.append("infra: thiếu swiftc hoặc ldid — bộ đo không chạy được ở đây, "
                     "và không có ca nào được coi là qua")
        record["notes"] = notes
        record["summary"] = summarise([], scope, budget, "infra")
        write_report(out, record)
        print("infra: thiếu swiftc/ldid; đã ghi " + str(out / "result.json"), file=sys.stderr)
        return EXIT_TOOL

    normalize = normalizer()
    state = load_state(args.label)
    seconds = budget.get("deadline_seconds")
    deadline = time.monotonic() + seconds if seconds else None
    started = time.monotonic()
    verdicts = []
    for group in groups:
        report = run_group(group, out, args, normalize, notes, deadline=deadline)
        record["groups"].append(report)
        verdicts += [item["outcome"] for item in report["cases"]]
        verdicts += [item["outcome"] for item in report["mutation"]]
        # Nhóm an toàn đỏ thì không chạy tiếp: mất dữ liệu là điểm dừng bắt buộc
        # của lộ trình, không phải một dòng trong báo cáo rồi đi tiếp.
        if group["id"] == "recovery" and any(item["outcome"] in REDDENING for item in report["cases"]):
            record["stopped"] = group["id"]
            notes.append("dừng theo nhóm an toàn: nhóm recovery có ca đỏ — các nhóm sau không chạy")
            break

    runtime = index.get("runtime", [])
    for case in runtime:
        record["runtime"].append({"id": case["id"], "kind": case["kind"],
                                  "outcome": "runtime-pending", "invariant": case["invariant"],
                                  "how": case["how"]})
    if args.mode == "final":
        if not holdout_ids(index):
            notes.append("holdout-missing: chưa có ca holdout, nên lượt này KHÔNG phải "
                         "bằng chứng kiểm độc lập cuối")
            verdicts.append("holdout-missing")
        if runtime:
            notes.append("runtime-pending: còn hành vi trên màn hình chưa kiểm — "
                         "chưa thấy giao diện thì chưa nghiệm thu")
            verdicts.append("runtime-pending")

    if any(name in REFUSING for name in verdicts):
        verdict = "infra" if "infra" in verdicts else "refused"
    elif any(name in REDDENING for name in verdicts):
        verdict = "red"
    else:
        verdict = "green"
    record["notes"] = notes
    record["carried"] = carried(state, record["groups"], args.round)
    record["oracle_changes"] = len(state.get("freezes", []))
    record["seconds_used"] = round(time.monotonic() - started, 3)
    record["summary"] = summarise(record["groups"], scope, budget, verdict)
    write_report(out, record)

    state.setdefault("rounds", []).append({
        "round": args.round, "at": record["at"], "verdict": verdict,
        "writer": args.writer, "verifier": args.verifier, "evidence": str(out),
        "cases": case_map(record["groups"])})
    state["label"] = args.label
    save_state(args.label, state)

    print(f"kết luận: {verdict} · ca: {json.dumps(record['summary']['cases'], ensure_ascii=False)}")
    print(f"đỏ-trước/xanh-sau: {len(record['carried'])} ca · trạng thái: {state_path(args.label)}")
    print("bằng chứng: " + str(out / "result.json"))
    return {"green": EXIT_OK, "red": EXIT_RED, "refused": EXIT_REFUSED, "infra": EXIT_TOOL}[verdict]


if __name__ == "__main__":
    raise SystemExit(main())
