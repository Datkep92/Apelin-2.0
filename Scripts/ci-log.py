#!/usr/bin/env python3
"""Lọc log GitHub Actions của một lần chạy lỗi thành vài chục dòng đáng đọc.

Vì sao có: log CI của dự án này dài hàng nghìn dòng (build Swift, chạy cổng kiểm,
đóng gói), mà chỗ hỏng thật chỉ là mấy dòng `error:`/`✗`. Đọc cả log tốn lượt và
dễ trôi mất dòng quan trọng. Công cụ này tải log qua `gh`, cắt dấu thời gian, giữ
lại các dòng lỗi kèm vài dòng quanh nó, và ghi rõ đã bỏ qua bao nhiêu dòng.

Dùng:
    python3 Scripts/ci-log.py                     # lần chạy gần nhất của nhánh hiện tại
    python3 Scripts/ci-log.py --list              # mấy lần chạy gần đây (kết quả, số job)
    python3 Scripts/ci-log.py --run 1234567890    # một lần chạy cụ thể
    python3 Scripts/ci-log.py --job 987654321     # một job cụ thể
    python3 Scripts/ci-log.py --from-file log.txt # lọc log đã lưu, không gọi mạng
    cat log.txt | python3 Scripts/ci-log.py --stdin

Cờ phụ:
    --context N     số dòng giữ quanh mỗi dòng lỗi (mặc định 3)
    --max-lines N   nhiều nhất bao nhiêu dòng in ra (mặc định 200)
    --warnings      giữ cả dòng cảnh báo
    --raw           in cả log, chỉ bỏ dấu thời gian (không lọc)
    --branch TÊN    nhánh cho `--latest` (mặc định: nhánh đang đứng)

Nếu `gh` chưa có hoặc chưa đăng nhập, công cụ nói rõ cần làm gì (Sign In with
GitHub trong Settings ▸ Git) thay vì lỗi khó hiểu.
"""

import argparse
import json
import os
import re
import subprocess
import sys

TS_RE = re.compile(r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d+Z ")
GROUP_RE = re.compile(r"^##\[group\](.*)$")
ENDGROUP_RE = re.compile(r"^##\[endgroup\]\s*$")
COMMAND_RE = re.compile(r"^##\[command\]")

# Dòng được coi là "lỗi" khi chứa một trong các mảnh này (so trên chữ thường).
ERROR_MARKS = (
    "error:", "##[error]", "✗", "failed", "failure", "fatal", "traceback",
    "assertion", "cannot find", "cannot open", "command not found",
    "no such file", "undefined symbol", "undefined reference", "not found:",
    "exit status", "exit code", "lỗi", "không khớp", "không thấy",
    "swift_", ": error", "ld: ", "clang: error",
)
WARNING_MARKS = ("warning:", "##[warning]", "cảnh báo")


def repo_slug():
    """owner/tên kho, lấy từ `git remote get-url origin` để gh không phải đoán."""
    try:
        url = subprocess.run(["git", "remote", "get-url", "origin"],
                             capture_output=True, text=True).stdout.strip()
    except OSError:
        url = ""
    if not url:
        return None
    slug = url
    if slug.startswith("git@") and ":" in slug:
        slug = slug.split(":", 1)[1]
    elif "://" in slug:
        slug = slug.split("://", 1)[1]
        slug = slug.split("/", 1)[1] if "/" in slug else slug
    slug = slug.strip("/")
    if slug.endswith(".git"):
        slug = slug[:-4]
    return slug if slug.count("/") == 1 else None


def gh(path, want_json=True):
    """Gọi `gh api <path>`; trả JSON đã đọc (hoặc văn bản thô nếu want_json=False)."""
    try:
        done = subprocess.run(["gh", "api", path], capture_output=True, text=True)
    except FileNotFoundError:
        sys.exit("không có `gh` trên máy — cần cài gh rồi đăng nhập GitHub.")
    if done.returncode != 0:
        message = (done.stderr or done.stdout).strip().splitlines()
        hint = message[0] if message else "gh api thất bại"
        if "authentication" in hint.lower() or "401" in hint:
            hint += " (chưa đăng nhập gh — dùng Sign In with GitHub trong Settings ▸ Git)"
        sys.exit(f"gh api {path}: {hint}")
    if not want_json:
        return done.stdout
    try:
        return json.loads(done.stdout)
    except ValueError:
        sys.exit(f"gh api {path}: trả về không phải JSON")


def latest_run(slug, branch):
    query = f"?per_page=1"
    if branch:
        query += f"&branch={branch}"
    data = gh(f"repos/{slug}/actions/runs{query}")
    runs = data.get("workflow_runs") or []
    if not runs:
        sys.exit(f"kho {slug} chưa có lần chạy nào"
                 + (f" trên nhánh {branch}" if branch else "") + ".")
    return runs[0]


def list_runs(slug, branch, count):
    query = f"?per_page={count}"
    if branch:
        query += f"&branch={branch}"
    runs = gh(f"repos/{slug}/actions/runs{query}").get("workflow_runs") or []
    for run in runs:
        print(f"#{run.get('run_number')}  {run.get('head_branch')}  "
              f"{run.get('conclusion') or run.get('status')}  "
              f"{run.get('id')}  {run.get('head_sha', '')[:8]}  {run.get('name')}")


def run_jobs(slug, run_id):
    return gh(f"repos/{slug}/actions/runs/{run_id}/jobs?per_page=100").get("jobs") or []


def clean_lines(text):
    """(tên nhóm, dòng) — bỏ dấu thời gian và các dấu nhóm của GitHub."""
    rows = []
    group = ""
    for raw in text.splitlines():
        line = raw.rstrip("\r\n")
        match = TS_RE.match(line)
        if match:
            line = line[match.end():]
        match = GROUP_RE.match(line)
        if match:
            group = match.group(1).strip()
            continue
        if ENDGROUP_RE.match(line):
            group = ""
            continue
        line = COMMAND_RE.sub("", line)
        rows.append((group, line))
    return rows


def classify(line, warnings):
    """'error', 'warning' hoặc None.

    Dòng `##[warning]` và `note:` của GitHub/trình dịch luôn là cảnh báo, kể cả khi
    chúng chứa mảnh chữ nằm trong ERROR_MARKS (ví dụ "...pcm: No such file or
    directory" — cảnh báo vô hại của Xcode, nếu tính là lỗi thì log ngập nhiễu).
    """
    low = line.lower()
    if line.startswith("##[warning]") or low.startswith("note:"):
        return "warning" if warnings else None
    if line.startswith("##[error]") or any(mark in low for mark in ERROR_MARKS):
        return "error"
    if warnings and any(mark in low for mark in WARNING_MARKS):
        return "warning"
    return None


def compact(rows, context, max_lines, warnings, raw):
    if raw:
        for _group, line in rows:
            print(line)
        return
    hits = [i for i, (_g, line) in enumerate(rows) if classify(line, warnings)]
    if not hits:
        print("không thấy dòng lỗi nào trong log (thử --raw để xem cả log).")
        return
    keep = set()
    for index in hits:
        keep.update(range(max(0, index - context), min(len(rows), index + context + 1)))
    ordered = sorted(keep)
    out = 0
    previous = None
    last_group = None
    for index in ordered:
        if out >= max_lines:
            print(f"… (còn {len(ordered) - out} dòng nữa; tăng --max-lines để xem)")
            break
        if previous is not None and index > previous + 1:
            print(f"… (bỏ qua {index - previous - 1} dòng) …")
        group, line = rows[index]
        if group != last_group:
            print(f"── {group or '(không tên)'}")
            last_group = group
        print(line)
        out += 1
        previous = index


def main(argv):
    parser = argparse.ArgumentParser(description="Lọc log GitHub Actions thành phần đáng đọc.")
    parser.add_argument("--latest", action="store_true", help="lần chạy gần nhất (mặc định)")
    parser.add_argument("--list", action="store_true", help="liệt kê mấy lần chạy gần đây")
    parser.add_argument("--run", help="id lần chạy")
    parser.add_argument("--job", help="id job")
    parser.add_argument("--branch", help="nhánh cho --latest")
    parser.add_argument("--from-file", help="lọc log đã lưu, không gọi mạng")
    parser.add_argument("--stdin", action="store_true", help="đọc log từ stdin")
    parser.add_argument("--context", type=int, default=3)
    parser.add_argument("--max-lines", type=int, default=200)
    parser.add_argument("--warnings", action="store_true")
    parser.add_argument("--raw", action="store_true")
    parser.add_argument("--count", type=int, default=10, help="số lần chạy cho --list")
    args = parser.parse_args(argv)

    if args.from_file or args.stdin:
        text = sys.stdin.read() if args.stdin else open(args.from_file, encoding="utf-8").read()
        compact(clean_lines(text), args.context, args.max_lines, args.warnings, args.raw)
        return 0

    slug = repo_slug()
    if not slug:
        sys.exit("không đọc được kho từ `git remote get-url origin`.")

    if args.list:
        list_runs(slug, args.branch, args.count)
        return 0

    if args.job:
        text = gh(f"repos/{slug}/actions/jobs/{args.job}/logs", want_json=False)
        print(f"job {args.job}")
        compact(clean_lines(text), args.context, args.max_lines, args.warnings, args.raw)
        return 0

    run = gh(f"repos/{slug}/actions/runs/{args.run}") if args.run else latest_run(slug, args.branch)
    run_id = run.get("id")
    print(f"#{run.get('run_number')} · {run.get('head_branch')} · "
          f"{run.get('conclusion') or run.get('status')} · {run.get('head_sha', '')[:8]} · "
          f"{run.get('html_url', '')}")

    jobs = run_jobs(slug, run_id)
    bad = [job for job in jobs if job.get("conclusion") not in ("success", "skipped", None)]
    if not bad:
        print("không có job nào lỗi.")
        return 0
    for job in bad:
        failed_steps = [step.get("name") for step in job.get("steps") or []
                        if step.get("conclusion") == "failure"]
        print(f"\n=== job {job.get('name')} ({job.get('conclusion')}) · id {job.get('id')}"
              + (f" · bước lỗi: {', '.join(failed_steps)}" if failed_steps else ""))
        text = gh(f"repos/{slug}/actions/jobs/{job.get('id')}/logs", want_json=False)
        compact(clean_lines(text), args.context, args.max_lines, args.warnings, args.raw)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
