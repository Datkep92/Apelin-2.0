#!/usr/bin/env python3
"""Đo bộ công cụ code trên máy so với cách sửa tay — để trả lời có thật hơn không.

Cách đo: lấy N tệp mã thật trong kho có dùng một ký hiệu, sao chép vào một thư mục
tạm, rồi cùng một việc "đổi tên ký hiệu ấy" làm bằng ba đường:

* grep rồi sửa từng tệp (``sed``) — nhanh, không đọc lại, không tự kiểm;
* grep rồi đọc từng tệp và sửa (cách một agent cẩn thận phải làm);
* ``code-edit.py rename`` — một lệnh, tự sao lưu, tự kiểm cú pháp.

Đo hai thứ đổi được hành vi làm việc: **số lượt gọi** (mỗi lượt là một vòng suy
nghĩ của agent) và **số byte phải đọc** để biết chắc mọi chỗ cần sửa. Đồng thời so
kết quả cuối cùng: ba đường phải ra **giống hệt nhau**, nếu không thì con số vô
nghĩa.

Đo thêm một trường hợp khó (một cái tên gần giống và một chuỗi cũng chứa tên) để
thấy đường thay-thế-cả-chuỗi phá mã còn đường của bộ công cụ thì không.

Dùng: python3 Scripts/tool-bench.py [--symbol TÊN]
"""

import difflib
import importlib.util
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def load_code_index():
    spec = importlib.util.spec_from_file_location("code_index",
                                                  os.path.join(HERE, "code-index.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def swift_files(tree):
    out = []
    for dirpath, _dirnames, filenames in os.walk(tree):
        for name in filenames:
            if name.endswith(".swift"):
                out.append(os.path.join(dirpath, name))
    return out


def read(path):
    with open(path, errors="replace") as handle:
        return handle.read()


def snapshot(tree):
    return {os.path.relpath(p, tree): read(p) for p in swift_files(tree)}


def sites(tree, pattern):
    return sum(len(pattern.findall(read(p))) for p in swift_files(tree))


def main(argv):
    symbol = "TextSearch"
    if "--symbol" in argv:
        symbol = argv[argv.index("--symbol") + 1]
    new_name = symbol + "Renamed"
    pattern = re.compile(r"(?<!\w)" + symbol + r"(?!\w)")

    ci = load_code_index()
    root = ci.repo_root()
    index = ci.load_index(root)
    scratch = os.path.join(root, "Documents", ".selftest", "bench")

    files = sorted({path for path, entry in index.items()
                    if ".selftest" not in path and
                    (pattern.search(read(path)) or
                     any(s[5] == symbol and s[2].endswith("declaration")
                         for s in entry["symbols"]))})
    if len(files) < 2:
        sys.exit(f"không đủ tệp để đo với {symbol} ({len(files)} tệp)")

    if os.path.isdir(scratch):
        shutil.rmtree(scratch)
    for path in files:
        rel = os.path.relpath(path, root)
        target = os.path.join(scratch, rel)
        if rel.startswith("..") or not os.path.realpath(target).startswith(
                os.path.realpath(scratch) + os.sep):
            sys.exit(f"từ chối: đường dẫn không nằm trong thư mục tạm: {target}")
        os.makedirs(os.path.dirname(target), exist_ok=True)
        shutil.copy2(path, target)

    targets = [p for p in swift_files(scratch) if symbol in read(p)]
    source_bytes = sum(os.path.getsize(p) for p in targets)
    grep = subprocess.run(["grep", "-rn", symbol, scratch], capture_output=True, text=True)
    print(f"ký hiệu {symbol}: {len(files)} tệp, phải sửa {len(targets)} tệp, "
          f"{sites(scratch, pattern)} chỗ mang tên cũ")

    def fresh(label):
        tree = f"{scratch}-{label}"
        subprocess.run(["cp", "-R", scratch, tree], check=True)
        return tree

    # A1 — grep + sed từng tệp
    tree = fresh("sed")
    for path in swift_files(tree):
        subprocess.run(["sed", "-i", f"s/\\b{symbol}\\b/{new_name}/g", path], check=True)
    a1 = (1 + len(targets), len(grep.stdout.encode()), snapshot(tree))

    # A2 — grep, đọc từng tệp, sửa lại, tự kiểm
    tree = fresh("readwrite")
    for path in targets:
        rel = os.path.relpath(path, scratch)
        with open(os.path.join(tree, rel), "w") as handle:
            handle.write(pattern.sub(new_name, read(path)))
    a2 = (1 + 2 * len(targets), len(grep.stdout.encode()) + source_bytes, snapshot(tree))

    # B — bộ công cụ
    tree = fresh("tool")
    rename = subprocess.run(["python3", os.path.join(HERE, "code-edit.py"), "rename",
                             symbol, new_name, "--path", tree, "--apply", "--by", "do-luong"],
                            capture_output=True, text=True, cwd=root)
    tool = (2, sum(len(x.encode()) for x in (grep.stdout, rename.stdout, rename.stderr)),
            snapshot(tree))

    print()
    print(f"{'cách làm':40s}{'lượt gọi':>9s}{'byte đọc':>11s}{'còn sót':>9s}")
    for label, (calls, read_bytes, snap) in (
            ("grep + sed mỗi tệp (không kiểm lại)", a1),
            ("grep + đọc tệp + sửa (có kiểm)", a2),
            ("bộ công cụ: rename", tool)):
        left = len(pattern.findall("".join(snap.values())))
        print(f"{label:40s}{calls:9d}{read_bytes:11d}{left:9d}")
    print(f"rename mã thoát: {rename.returncode}")
    same = a1[2] == a2[2] == tool[2]
    print("ba kết quả giống hệt nhau:", same)
    if not same:
        diff = difflib.unified_diff(
            [f"{f}: {l}" for f, t in a2[2].items() for l in t.splitlines() if new_name in l],
            [f"{f}: {l}" for f, t in tool[2].items() for l in t.splitlines() if new_name in l],
            "đọc-và-ghi", "bộ công cụ", lineterm="")
        for line in list(diff)[:12]:
            print("   ", line)

    # trường hợp khó
    tricky = f"{scratch}-tricky"
    os.makedirs(tricky, exist_ok=True)
    with open(os.path.join(tricky, "mau.swift"), "w") as handle:
        handle.write(f"struct {symbol} {{\n  let note = \"{symbol} là tên cũ\"\n}}\n\n"
                     f"struct {symbol}Extra {{\n  let same = \"{symbol}\"\n}}\n\n"
                     f"func use(_ a: {symbol}, _ b: {symbol}Extra) {{}}\n")
    naive = f"{scratch}-naive"
    subprocess.run(["cp", "-R", tricky, naive], check=True)
    naive_path = os.path.join(naive, "mau.swift")
    naive_source = read(naive_path)
    with open(naive_path, "w") as handle:
        handle.write(naive_source.replace(symbol, new_name))
    by_tool = f"{scratch}-trickytool"
    subprocess.run(["cp", "-R", tricky, by_tool], check=True)
    subprocess.run(["python3", os.path.join(HERE, "code-edit.py"), "rename", symbol,
                    new_name, "--path", by_tool, "--apply", "--by", "do-luong"],
                   capture_output=True, text=True, cwd=root)
    naive_text, tool_text = read(os.path.join(naive, "mau.swift")), read(os.path.join(by_tool, "mau.swift"))
    old_quote = '"' + new_name + " là tên cũ\""
    naive_extra = new_name + "Extra" in naive_text
    naive_string = old_quote in naive_text
    tool_extra = new_name + "Extra" in tool_text
    tool_string = old_quote in tool_text
    print()
    print("trường hợp khó — tên gần giống bị đụng | chuỗi trong mã bị đổi")
    print(f"  {'thay thế cả chuỗi':32s}{str(naive_extra):>10s}{str(naive_string):>10s}")
    print(f"  {'rename của bộ công cụ':32s}{str(tool_extra):>10s}{str(tool_string):>10s}")

    # câu hỏi tài liệu: đọc gì để biết phải sửa tệp nào
    agents = os.path.join(root, "AGENTS.md")
    guide = os.path.join(root, "Documents", "Guides", "13-where-to-change.md")
    if os.path.exists(agents) and os.path.exists(guide):
        print()
        print(f"câu hỏi «thêm công cụ cho trợ lý thì sửa tệp nào»: đọc AGENTS.md "
              f"{os.path.getsize(agents)} byte, đọc bản đồ {os.path.getsize(guide)} byte")

    for path in (scratch, f"{scratch}-sed", f"{scratch}-readwrite", f"{scratch}-tool",
                 tricky, naive, by_tool):
        if os.path.isdir(path):
            shutil.rmtree(path)
    parent = os.path.dirname(scratch)
    if os.path.isdir(parent) and not os.listdir(parent):
        os.rmdir(parent)
    print()
    print("đã dọn thư mục tạm:", not os.path.isdir(parent))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
