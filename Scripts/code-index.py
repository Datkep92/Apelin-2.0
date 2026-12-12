#!/usr/bin/env python3
"""Chỉ mục ký hiệu (khai báo) của mã nguồn trong một kho, đọc bằng tree-sitter.

Vì sao có: agent làm việc trên kho lớn thì `grep` mù rất tốn lượt. Chỉ mục này
trả lời nhanh "tệp này có gì", "hàm/kiểu này khai báo ở đâu", "ai gọi nó" —
không cần đọc cả tệp.

Dùng:
    python3 Scripts/code-index.py build            # dựng + ký nhị phân (lần đầu ~35 s)
    python3 Scripts/code-index.py map [--depth 2]  # bản đồ thư mục + số tệp
    python3 Scripts/code-index.py outline <tệp>    # ký hiệu trong một tệp
    python3 Scripts/code-index.py defs <tên>       # khai báo khớp tên
    python3 Scripts/code-index.py refs <tên>       # mọi chỗ xuất hiện (kèm dòng)
    python3 Scripts/code-index.py search <regex>   # tìm chữ trong mã nguồn
    python3 Scripts/code-index.py stats            # số tệp / ký hiệu (tự cập nhật)
    python3 Scripts/code-index.py sync             # cập nhật chỉ mục sau khi sửa tay

Đọc (`defs`, `outline`, `map`) KHÔNG đi cả kho: chúng dùng lại chỉ mục đã có, nên
mỗi lệnh chỉ tốn ~0,5 giây. Mọi đường ghi mã đều đi qua `code-edit.py` và nó tự cập
nhật chỉ mục; nếu tệp bị sửa bằng tay thì chạy `sync` trước khi tin số dòng.

Chỉ mục nằm ngoài kho: ~/Documents/.apelin-tools/idx-<hash>.json, cập nhật
tăng dần theo mtime+size nên lần sau chỉ đọc tệp đã đổi.

Bản dùng chung cho mọi dự án: ~/Documents/.apelin-tools/codemap.py — cùng định
dạng chỉ mục (một tệp cho cả hai trong kho này), tự chọn gốc theo thư mục làm
việc, đọc thêm JavaScript/TypeScript. Sửa một bên thì xem bên kia cho khỏi lệch.
"""

import hashlib
import json
import os
import re
import subprocess
import sys
import time
import unicodedata
from concurrent.futures import ThreadPoolExecutor

# Số tiến trình chạy cùng lúc khi đọc cây cú pháp: máy 6 nhân, để dư 2 nhân cho
# phần còn lại của hệ thống.
PARALLEL_JOBS = 4


def norm(path: str) -> str:
    """Tên tệp trên iOS có thể ở dạng NFD hay NFC tuỳ nguồn; đưa hết về NFC để so
    sánh được (nếu không, cùng một thư mục lại bị coi là hai đường dẫn khác nhau)."""
    return unicodedata.normalize("NFC", path)

SKIP_DIRS = {
    ".git", ".build", "build", "node_modules", "__pycache__",
    "DerivedData", ".swiftpm", "Pods",
}
SOURCE_EXT = {".swift", ".m", ".mm", ".h", ".c", ".py"}
# Mã sinh tự động của thư viện đóng gói sẵn: bốn tệp ngữ pháp tree-sitter mỗi tệp
# vài MB, đọc rất lâu mà không có ký hiệu nào của dự án trong đó.
SKIP_CONTAINS = ("/Runestone/Sources/TreeSitter",)
TOOLS_DIR = os.path.expanduser("~/Documents/.apelin-tools")
BIN_PATH = os.path.join(TOOLS_DIR, "tsidx")
ENT_PATH = os.path.join(TOOLS_DIR, "ent.plist")

ENTITLEMENTS = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>platform-application</key><true/>
<key>com.apple.private.security.no-sandbox</key><true/>
<key>com.apple.private.security.container-required</key><false/>
<key>get-task-allow</key><true/>
<key>dynamic-codesigning</key><true/>
</dict></plist>
"""


def repo_root() -> str:
    here = os.path.dirname(os.path.abspath(__file__))
    return norm(os.path.realpath(os.path.dirname(here)))


def run(argv, **kw):
    return subprocess.run(argv, capture_output=True, text=True, **kw)


def tree_sitter_sources(root: str):
    """Đường dẫn lõi tree-sitter và các bộ ngữ pháp cần dựng."""
    base = os.path.join(root, "Packages", "Runestone", "Sources")
    core = os.path.join(base, "TreeSitter")
    if not os.path.isdir(core):
        sys.exit(f"không thấy lõi tree-sitter ở {core}")
    sources = [os.path.join(core, "src", "lib.c")]
    includes = [os.path.join(core, "include")]
    grammars = {
        "swift": "TreeSitterSwift",
        "objc": "TreeSitterObjC",
        "c": "TreeSitterC",
    }
    for _name, folder in grammars.items():
        gdir = os.path.join(base, folder)
        if not os.path.isdir(gdir):
            continue
        includes.append(os.path.join(gdir, "include"))
        src = os.path.join(gdir, "src")
        for entry in sorted(os.listdir(src)):
            if entry == "parser.c" or entry == "scanner.c":
                sources.append(os.path.join(src, entry))
    return sources, includes


def build(force: bool = False) -> str:
    os.makedirs(TOOLS_DIR, exist_ok=True)
    lock = os.path.join(TOOLS_DIR, "tsidx.lock")
    if os.path.exists(lock):
        for _ in range(120):                     # chờ tối đa 2 phút
            if not os.path.exists(lock):
                break
            time.sleep(1)
        if os.path.exists(lock):
            sys.exit("phiên khác đang dựng bộ đọc cây cú pháp; thử lại sau")
    src = os.path.join(repo_root(), "Scripts", "code-index", "tsidx.c")
    if not force and os.path.exists(BIN_PATH) and os.path.getmtime(BIN_PATH) > os.path.getmtime(src):
        return BIN_PATH
    with open(lock, "w") as handle:
        handle.write(str(os.getpid()))
    root = repo_root()
    sources, includes = tree_sitter_sources(root)
    for grammar in ("TreeSitterObjC", "TreeSitterC", "TreeSitterPython"):
        if not os.path.isdir(os.path.join(root, "Packages", "Runestone", "Sources", grammar)):
            print(f"chú ý: thiếu {grammar}, bỏ ngôn ngữ đó", file=sys.stderr)
    flags = ["clang", "-O2", "-w"]
    for inc in includes:
        flags += ["-I", inc]
    build_dir = os.path.join(TOOLS_DIR, "obj")
    os.makedirs(build_dir, exist_ok=True)
    jobs = []
    for source in sources + [src]:
        # Tên tệp .o phải duy nhất: ba bộ ngữ pháp đều có `parser.c` và `scanner.c`,
        # nên lấy hai thành phần cuối của đường dẫn (thư mục chứa + tên tệp).
        parts = os.path.normpath(source).split(os.sep)
        label = "_".join(parts[-3:]).replace(".", "_")
        obj = os.path.join(build_dir, f"{label}.o")
        jobs.append((source, obj))
    def compile_one(job):
        source, obj = job
        return run(flags + ["-c", source, "-o", obj])
    with ThreadPoolExecutor(max_workers=PARALLEL_JOBS) as pool:
        results = list(pool.map(compile_one, jobs))
    for (source, _obj), result in zip(jobs, results):
        if result.returncode != 0:
            sys.exit(f"dựng thất bại ở {os.path.basename(source)}:\n" + result.stderr[-4000:])
    pending = BIN_PATH + f".{os.getpid()}"
    link = run(["clang", "-O2", "-w"] + [obj for _source, obj in jobs] + ["-o", pending])
    if link.returncode != 0:
        os.path.exists(lock) and os.remove(lock)
        sys.exit("liên kết thất bại:\n" + link.stderr[-4000:])
    with open(ENT_PATH, "w") as handle:
        handle.write(ENTITLEMENTS)
    sign = run(["ldid", "-S" + ENT_PATH, pending])
    if sign.returncode != 0:
        os.path.exists(lock) and os.remove(lock)
        sys.exit("ký thất bại: " + sign.stderr)
    os.replace(pending, BIN_PATH)
    os.path.exists(lock) and os.remove(lock)
    return BIN_PATH


def source_files(root: str):
    """Mọi tệp mã nguồn trong kho. Dùng scandir: nhanh hơn os.walk + stat."""
    stack = [root]
    while stack:
        directory = stack.pop()
        try:
            entries = list(os.scandir(directory))
        except OSError:
            continue
        for entry in entries:
            try:
                if entry.is_dir(follow_symlinks=False):
                    if entry.name not in SKIP_DIRS:
                        stack.append(entry.path)
                elif (os.path.splitext(entry.name)[1] in SOURCE_EXT
                      and not any(part in directory for part in SKIP_CONTAINS)):
                    yield norm(os.path.join(directory, entry.name))
            except OSError:
                continue


def cache_path(root: str) -> str:
    digest = hashlib.sha1(root.encode()).hexdigest()[:12]
    return os.path.join(TOOLS_DIR, f"idx-v3-{digest}.json")


def python_symbols(path: str):
    """Ký hiệu của một tệp Python: mỗi khai báo `def`/`class` kèm khối của nó.

    tsidx chỉ hiểu Swift/ObjC/C, mà phần lớn bộ công cụ ở đây là script Python, nên
    đọc tay. Mức chi tiết vừa đủ để `outline`, `defs`, `replace-body` và
    `insert --after-symbol` dùng được: cấp tệp, phương thức trong lớp, và `def`
    lồng trong `def` (đánh dấu cục bộ như tsidx làm với Swift).
    """
    try:
        with open(path, encoding="utf-8") as handle:
            lines = handle.read().splitlines()
    except (OSError, UnicodeDecodeError):
        return []
    rows = []
    for number, line in enumerate(lines):
        stripped = line.lstrip()
        match = re.match(r"(?:async\s+def|def|class)\s+(\w+)", stripped)
        if not stripped or stripped.startswith("#") or not match:
            continue
        indent = len(line) - len(stripped)
        kind = "class_declaration" if stripped.startswith("class") else "function_declaration"
        container, container_kind = "", ""
        for row in reversed(rows):
            if row[0] <= number + 1 <= row[1]:
                container, container_kind = row[5], row[2]
                break
        rows.append([number + 1, python_block_end(lines, number, indent),
                     kind, container, container_kind, match.group(1)])
    return rows


def python_block_end(lines, start: int, indent: int) -> int:
    """Dòng cuối (1-based) của khối mở ở ``start`` với thụt lề ``indent``."""
    end = start
    for offset in range(start + 1, len(lines)):
        line = lines[offset]
        if not line.strip():
            continue
        if len(line) - len(line.lstrip()) <= indent:
            break
        end = offset
    return end + 1


def parse_output(text: str):
    """Dòng TSV của tsidx → dict tệp -> danh sách ký hiệu."""
    per_file = {}
    for line in text.splitlines():
        parts = line.split("\t")
        if len(parts) != 7:
            continue
        path, start, end, kind, container, container_kind, name = parts
        per_file.setdefault(path, []).append(
            [int(start), int(end), kind, container, container_kind, name]
        )
    return per_file


def load_index(root: str, quiet: bool = True, sync: bool = True):
    """Nạp chỉ mục. `sync=True` (mặc định) đi kho tìm tệp đã đổi trước.

    Lệnh chỉ tra cứu thì truyền `sync=False` để khỏi đi cả kho (nhanh hơn ~0,5 s);
    lúc đó chỉ mục phải đang đúng, và nó đúng vì mọi đường ghi mã đều đi qua
    `code-edit.py`, mà nó cập nhật chỉ mục sau khi ghi.
    """
    cache = cache_path(root)
    if not sync:
        if not os.path.exists(cache):
            binary = build()
        else:
            with open(cache) as handle:
                try:
                    return json.load(handle)
                except (OSError, ValueError):
                    return _rebuild_index(root, quiet)
    binary = build()
    return _rebuild_index(root, quiet, binary=binary)


def _rebuild_index(root: str, quiet: bool = True, binary: str = None):
    if binary is None:
        binary = build()
    cache = cache_path(root)
    index = {}
    if os.path.exists(cache):
        try:
            with open(cache) as handle:
                index = json.load(handle)
        except (OSError, ValueError):
            index = {}
    changed = []
    seen = set()
    for path in source_files(root):
        stat = os.stat(path)
        seen.add(path)
        key = [stat.st_mtime, stat.st_size]
        entry = index.get(path)
        if entry and entry.get("key") == key:
            continue
        changed.append(path)
    removed = [p for p in index if p not in seen]
    for path in removed:
        del index[path]
    py_changed = [path for path in changed if path.endswith(".py")]
    changed = [path for path in changed if not path.endswith(".py")]
    chunk = 40
    batches = [changed[start:start + chunk] for start in range(0, len(changed), chunk)]
    def parse_batch(batch):
        return batch, parse_output(run([binary] + batch).stdout)
    if batches:
        with ThreadPoolExecutor(max_workers=PARALLEL_JOBS) as pool:
            for batch, parsed in pool.map(parse_batch, batches):
                for path in batch:
                    stat = os.stat(path)
                    index[path] = {"key": [stat.st_mtime, stat.st_size],
                                   "symbols": parsed.get(path, [])}
    for path in py_changed:
        stat = os.stat(path)
        index[path] = {"key": [stat.st_mtime, stat.st_size],
                       "symbols": python_symbols(path)}
    if changed or removed or py_changed:
        os.makedirs(TOOLS_DIR, exist_ok=True)
        with open(cache, "w") as handle:
            json.dump(index, handle)
        if not quiet:
            print(f"cập nhật {len(changed)} tệp, bỏ {len(removed)} tệp", file=sys.stderr)
    return index


def rel(root: str, path: str) -> str:
    return os.path.relpath(path, root)


LOCAL_PARENTS = (
    "function_declaration", "init_declaration", "deinit_declaration",
    "subscript_declaration", "protocol_function_declaration",
)


def is_local(symbol) -> bool:
    """Khai báo bên trong thân hàm (let/var/closure) — không phải ký hiệu của tệp."""
    return symbol[4] in LOCAL_PARENTS


def selected(symbols, show_locals: bool):
    for symbol in symbols:
        if show_locals or not is_local(symbol):
            yield symbol


def cmd_map(root, args):
    depth = 2
    if "--depth" in args:
        depth = int(args[args.index("--depth") + 1])
    index = load_index(root, sync=False)
    per_dir = {}
    for path in index:
        directory = os.path.dirname(rel(root, path))
        parts = directory.split(os.sep) if directory != "." else []
        for level in range(0, min(len(parts), depth)):
            per_dir["/".join(parts[:level + 1])] = per_dir.get(
                "/".join(parts[:level + 1]), 0) + 1
    for key in sorted(per_dir):
        label = "  " * key.count("/")
        print(f"{label}{key.split('/')[-1]}/  ({per_dir[key]} tệp)")
    print(f"\n{len(index)} tệp mã nguồn trong chỉ mục")


def cmd_outline(root, args):
    paths = [a for a in args if not a.startswith("--")]
    show_locals = "--locals" in args
    if not paths:
        sys.exit("thiếu đường dẫn tệp")
    target = norm(os.path.realpath(os.path.abspath(paths[0])))
    index = load_index(root, sync=False)
    entry = index.get(target)
    if not entry:
        sys.exit(f"không có trong chỉ mục: {paths[0]}")
    symbols = entry["symbols"]
    if not symbols:
        print("(không có khai báo nào — tệp rỗng hoặc ngữ pháp chưa hiểu)")
        return
    for start, end, kind, container, _container_kind, name in selected(symbols, show_locals):
        where = "" if container in ("-", "") else f"  trong {container}"
        print(f"{start:5d}-{end:<5d} {kind:<28s} {name}{where}")


def cmd_defs(root, args):
    names = [a for a in args if not a.startswith("--")]
    if not names:
        sys.exit("thiếu tên ký hiệu")
    needle = names[0]
    exact = "--exact" in args
    show_locals = "--locals" in args
    index = load_index(root, sync=False)
    rows = []
    for path, entry in index.items():
        for symbol in selected(entry["symbols"], show_locals):
            start, end, kind, container, _container_kind, name = symbol
            hit = name == needle if exact else needle in name
            if hit:
                where = "" if container in ("-", "") else f"  trong {container}"
                rows.append((name, rel(root, path), start, end, kind, where))
    if not rows:
        print(f"không có khai báo nào khớp “{needle}”")
        return
    for name, path, start, end, kind, where in sorted(rows):
        print(f"{path}:{start}-{end}  {kind}  {name}{where}")


def cmd_refs(root, args):
    if not args:
        sys.exit("thiếu tên ký hiệu")
    needle = args[0]
    pattern = re.compile(r"(?<![\w])" + re.escape(needle) + r"(?![\w])")
    index = load_index(root)
    defs = set()
    for path, entry in index.items():
        for start, _e, _k, _c, _ck, name in entry["symbols"]:
            if name == needle:
                defs.add((path, start))
    total = 0
    for path in sorted(source_files(root)):
        try:
            with open(path, errors="replace") as handle:
                lines = handle.readlines()
        except OSError:
            continue
        for number, line in enumerate(lines, 1):
            if needle not in line or not pattern.search(line):
                continue
            total += 1
            mark = " [khai báo]" if (path, number) in defs else ""
            print(f"{rel(root, path)}:{number}{mark}  {line.strip()[:140]}")
    print(f"\n{total} dòng nhắc tới “{needle}”, {len(defs)} khai báo")


def cmd_search(root, args):
    if not args:
        sys.exit("thiếu mẫu tìm")
    pattern = re.compile(args[0])
    index = load_index(root)
    scope = args[1] if len(args) > 1 else root
    scope = norm(os.path.realpath(os.path.abspath(scope)))
    shown = 0
    for path in sorted(source_files(root)):
        if not path.startswith(scope):
            continue
        try:
            with open(path, errors="replace") as handle:
                for number, line in enumerate(handle, 1):
                    if pattern.search(line):
                        shown += 1
                        print(f"{rel(root, path)}:{number}  {line.strip()[:160]}")
        except OSError:
            continue
    print(f"\n{shown} dòng khớp")


def cmd_stats(root, args):
    index = load_index(root, quiet=False, sync=True)
    symbols = sum(len(entry["symbols"]) for entry in index.values())
    kinds = {}
    for entry in index.values():
        for _start, _end, kind, _container, _ck, _name in entry["symbols"]:
            kinds[kind] = kinds.get(kind, 0) + 1
    print(f"{len(index)} tệp, {symbols} ký hiệu")
    for kind, count in sorted(kinds.items(), key=lambda kv: -kv[1])[:12]:
        print(f"  {count:5d}  {kind}")


COMMANDS = {
    "map": cmd_map,
    "outline": cmd_outline,
    "defs": cmd_defs,
    "refs": cmd_refs,
    "search": cmd_search,
    "stats": cmd_stats,
}


def main(argv):
    if len(argv) < 2 or argv[1] in ("-h", "--help"):
        print(__doc__)
        return 0
    command = argv[1]
    if command == "build":
        binary = build(force="--force" in argv)
        print(f"nhị phân: {binary}")
        return 0
    if command == "sync":
        root = repo_root()
        index = load_index(root, quiet=False, sync=True)
        symbols = sum(len(e["symbols"]) for e in index.values())
        print(f"đã cập nhật chỉ mục: {len(index)} tệp, {symbols} ký hiệu")
        return 0
    handler = COMMANDS.get(command)
    if not handler:
        print(__doc__)
        return 2
    handler(repo_root(), argv[2:])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
