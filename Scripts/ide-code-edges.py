#!/usr/bin/env python3
"""Quan hệ mã ở mức ngữ nghĩa cho C3 — bằng bộ đọc Swift thật của máy.

Vì sao có: chỉ mục hiện tại chỉ biết `contains` và `refs` (so khớp chữ), nên câu
"đổi hàm này ảnh hưởng chỗ nào" chỉ trả về chỗ **trông giống**, không phải chỗ
**thật sự gọi**. Lộ trình C3 nói chỉ đưa vào loại cạnh đã có parser/resolver kiểm
được; trên máy này có `swiftc -dump-ast`, và nó in ra `declref_expr` với đúng vị
trí khai báo của cái được gọi (`decl=…@<tệp>:<dòng>`). Bộ này đọc đầu ra ấy.

Cách làm: lọc thô bằng so khớp chữ trên từng tệp `.swift` (rẻ), rồi chỉ chạy
`swiftc -dump-ast` trên **những tệp đã khớp** — không quét cả kho bằng bộ đọc.

In một khối JSON:
    {"schema_version", "root", "symbol", "scanned_files", "read_files",
     "edges": [{"path", "line", "kind", "target": {"path", "line"},
                "confidence", "evidence": "ast"}], "seconds", "notes"}

`kind` là `declaration`, `reference` hoặc `call`. Mọi cạnh ở đây là
`confidence: resolved` vì nó đến từ bộ đọc thật, không từ so khớp chữ — chỗ chỉ
trông giống thì **không** vào kết quả.

    python3 Scripts/ide-code-edges.py <tên> [đường-dẫn …]
"""

import json
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SKIP_DIRS = {".git", ".build", "build", "Attachments", "node_modules", "DerivedData"}
DECL_KINDS = (
    "struct_decl", "class_decl", "enum_decl", "protocol_decl",
    "func_decl", "actor_decl", "extension_decl", "typealias_decl",
)
LOCATION = re.compile(r"location=(.+?):(\d+):(\d+)")
RANGE_START = re.compile(r"range=\[(.+?):(\d+):(\d+)")
DECL_REF = re.compile(r"decl=([^ ]+?)@(.+?):(\d+):(\d+)")


def sdk():
    """The SDK the machine has registered, so the reader can find Foundation."""
    root = os.environ.get("SDKROOT")
    if root and os.path.isdir(root):
        return root
    base = os.path.expanduser("~/Documents/wiki.qaq.apelin/SDKs")
    if os.path.isdir(base):
        found = sorted(os.listdir(base))
        if found:
            return os.path.join(base, found[-1])
    return None


def swift_files(paths):
    found = []
    for path in paths:
        full = path if os.path.isabs(path) else os.path.join(ROOT, path)
        if os.path.isfile(full) and full.endswith(".swift"):
            found.append(full)
            continue
        for dirpath, dirnames, names in os.walk(full):
            dirnames[:] = sorted(d for d in dirnames if d not in SKIP_DIRS)
            found.extend(os.path.join(dirpath, n) for n in sorted(names) if n.endswith(".swift"))
    return found


def mentions(path, symbol):
    try:
        with open(path, "r", encoding="utf-8", errors="surrogateescape") as handle:
            text = handle.read()
    except OSError:
        return False
    return re.search(r"\b" + re.escape(symbol) + r"\b", text) is not None


def module_root(path):
    """The folder that holds a whole module, so a caller and its callee are read
    together: `X/Sources/<Module>/…`, or the declaration's own folder when the
    file is not laid out that way."""
    directory = os.path.dirname(os.path.normpath(path))
    probe = directory
    while True:
        parent = os.path.dirname(probe)
        if os.path.basename(parent) == "Sources":
            return probe
        if parent == probe or parent == os.path.dirname(ROOT):
            return directory
        probe = parent


def relative(path):
    try:
        return os.path.relpath(path, ROOT)
    except ValueError:
        return path


def edges_in(symbol, text):
    """The edges the reader printed, each attributed to the file it is in.

    One read may carry several files (a caller beside the file that declares
    the symbol), so the file each node belongs to is followed, not assumed.
    """
    edges = []
    current = None
    current_file = ""
    for line in text.splitlines():
        opened = re.search(r'\(source_file "(.+)"', line)
        if opened:
            current_file = opened.group(1)
        site = LOCATION.search(line) or RANGE_START.search(line)
        found = DECL_REF.search(line)
        if found:
            target_path, target_line, target_column = found.group(2), int(found.group(3)), int(found.group(4))
            # Chỉ nhận cạnh khi cái được gọi **chính là** tên đang hỏi: đầu
            # `decl=` là tên đã mã hoá, và tên thật đứng ngay trước dấu `@`.
            head = found.group(1)
            name = head.rsplit(".", 1)[-1].split("(")[0]
            if name == symbol or head.endswith("." + symbol):
                kind = "call" if current == "call_expr" else "reference"
                edges.append({
                    "path": relative(current_file),
                    "line": int(site.group(2)) if site else 0,
                    "kind": kind,
                    "target": {"path": relative(target_path), "line": target_line, "column": target_column},
                    "confidence": "resolved",
                    "evidence": "ast",
                })
            continue
        stripped = line.strip()
        if stripped.startswith("("):
            current = stripped[1:].split(" ", 1)[0]
            # Khai báo của chính tên đang hỏi.
            if current in DECL_KINDS:
                name = re.search(r'"([^"]+)"', stripped)
                declared = name.group(1).split("(")[0] if name else ""
                if declared == symbol:
                    edges.append({
                        "path": relative(current_file),
                        "line": int(site.group(2)) if site else 0,
                        "kind": "declaration",
                        "target": {"path": relative(current_file), "line": int(site.group(2)) if site else 0},
                        "confidence": "resolved",
                        "evidence": "ast",
                    })
    return edges


def main(argv):
    started = time.time()
    if not argv:
        print("cần một tên ký hiệu", file=sys.stderr)
        return 2
    symbol = argv[0]
    paths = argv[1:] or ["Apelin", "ApelinKit", "Packages", "Shared", "Apelind", "Workers", "Widgets"]
    notes = []
    files = swift_files(paths)
    interesting = [p for p in files if mentions(p, symbol)]
    # The reader costs about three seconds a file on this device, so the read is
    # capped. What was left out is said, never passed off as "no edge".
    cap = 12
    dropped = max(0, len(interesting) - cap)
    interesting = interesting[:cap]
    edges = []
    failures = 0
    flags = ["-sdk", sdk()] if sdk() else []
    # A module imports its dependencies, so reading it needs their built
    # modules too: the caller passes the search paths in this variable
    # (CI has them beside the SwiftPM build). Without them the reader says
    # "no such module", which is said, not hidden.
    extra = os.environ.get("IDE_EDGES_SWIFT_FLAGS", "").split()
    if extra:
        flags = flags + extra
    parsed_only = 0
    for path in interesting:
        run = subprocess.run(
            ["swiftc"] + flags + ["-dump-ast", path], capture_output=True, text=True, timeout=120
        )
        confidence = "resolved"
        if run.returncode != 0 or not run.stdout:
            # A file whose imports cannot be resolved on this machine is still
            # read: parsing needs no module. It gives declarations, and says
            # `parsed` rather than pretending a call was resolved.
            run = subprocess.run(
                ["swiftc"] + flags + ["-dump-parse", path], capture_output=True, text=True, timeout=120
            )
            confidence = "parsed"
            parsed_only += 1
        if run.returncode != 0 or not run.stdout:
            failures += 1
            continue
        for edge in edges_in(symbol, run.stdout):
            edge["confidence"] = confidence
            edges.append(edge)
    declared_in = sorted({os.path.normpath(os.path.join(ROOT, e["path"]))
                          for e in edges if e["kind"] == "declaration"})
    resolved_keys = {(e["path"], e["line"], e["kind"]) for e in edges}
    # Lời gọi chỉ giải được khi bộ đọc có **cả mô-đun**: đọc một tệp gọi cạnh tệp
    # khai báo vẫn thiếu kiểu của các tệp anh em (đo trên Mac: 0 lời gọi đã giải).
    modules = sorted({module_root(path) for path in declared_in})
    dumped = 0
    for module in modules:
        files = sorted(swift_files([module]))
        if not files or len(files) > 300:
            notes.append(f"bỏ qua mô-đun {relative(module)} ({len(files)} tệp, quá nhiều để đọc một lần)")
            continue
        run = subprocess.run(
            ["swiftc"] + flags + ["-module-name", "apelin_edges", "-dump-ast"] + files,
            capture_output=True, text=True, timeout=600,
        )
        # Đọc nhiều tệp một lần thì bộ đọc in ra stderr, không phải stdout.
        dump = run.stdout or run.stderr or ""
        if run.returncode != 0 or "(source_file" not in dump:
            why = [line for line in dump.splitlines() if "error:" in line]
            notes.append(
                "đọc cả mô-đun " + relative(module) + " hỏng: "
                + (why[0].strip() if why else "bộ đọc không trả về gì")
            )
            continue
        dumped += 1
        for edge in edges_in(symbol, dump):
            edge["confidence"] = "resolved"
            key = (edge["path"], edge["line"], edge["kind"])
            if key not in resolved_keys:
                resolved_keys.add(key)
                edges.append(edge)
    if dumped:
        notes.append(f"đọc cả mô-đun cho {dumped} mô-đun: lời gọi giải được trong đó")
    if parsed_only:
        notes.append(f"{parsed_only} tệp chỉ đọc ở mức cú pháp (nhập mô-đun chưa giải được trên máy)")
    if failures:
        notes.append(f"{failures} tệp không đọc được (bộ đọc trả lỗi)")
    if dropped:
        notes.append(f"bỏ qua {dropped} tệp (quá trần {cap} tệp đọc mỗi lượt)")
    if not interesting:
        notes.append("không tệp nào nhắc tên này")
    print(json.dumps({
        "schema_version": 1,
        "root": ".",
        "symbol": symbol,
        "scanned_files": len(files),
        "read_files": len(interesting),
        "edges": edges,
        "seconds": round(time.time() - started, 3),
        "notes": notes,
    }, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
