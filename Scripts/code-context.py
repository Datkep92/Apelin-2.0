#!/usr/bin/env python3
"""Gói ngữ cảnh cho một ký hiệu: phần khai báo (nguyên văn) rồi mọi chỗ dùng,
mỗi chỗ vài dòng quanh đó, kèm tệp:dòng — đúng thứ cần có trước khi định sửa nó.

Vì sao có: `grep` một cái tên trả về hàng trăm dòng rời rạc, còn đọc cả tệp thì
tốn. Ở đây một lệnh gom đủ: khai báo ở đâu (nguyên văn), ai nhắc tới nó, mỗi
chỗ nhìn thấy được vài dòng để hiểu ngữ cảnh. Dữ liệu lấy từ chỉ mục ký hiệu
(Scripts/code-index.py) nên chạy nhanh sau lần dựng đầu.

Dùng:
    python3 Scripts/code-context.py <tên-ký-hiệu>
    python3 Scripts/code-context.py TextSearch
    python3 Scripts/code-context.py TextSearch --limit 10     # ít chỗ dùng hơn
    python3 Scripts/code-context.py TextSearch --full         # in cả tệp khai báo
    python3 Scripts/code-context.py TextSearch --context 5    # 5 dòng quanh mỗi chỗ

Mặc định: 3 dòng ngữ cảnh mỗi chỗ, tối đa 30 chỗ dùng. `--full` in trọn tệp
chứa khai báo khi tên ký hiệu ngắn (≤ 24 ký tự). Khi tên có nhiều khai báo, in
rõ từng cái. Mã thoát 0 khi tìm thấy, 1 khi không có khai báo lẫn chỗ dùng.
"""

import importlib.util
import os
import re
import sys
import time

LIMIT = 30
CONTEXT = 3
FULL_NAME_MAX = 24
DECL_CAP = 200


def load_index_module():
    here = os.path.dirname(os.path.abspath(__file__))
    path = os.path.join(here, "code-index.py")
    spec = importlib.util.spec_from_file_location("code_index", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def build_index(module, root, retries=1):
    """Nạp chỉ mục; nếu phiên khác đang sửa code-index.py tới mức nó lỗi tạm thời
    thì chờ 60 giây rồi thử lại một lần, trước khi bỏ cuộc."""
    attempt = 0
    while True:
        try:
            return module.load_index(root)
        except SystemExit as error:
            if attempt >= retries:
                raise
            attempt += 1
            print(f"chỉ mục lỗi tạm ({error}); chờ 60 giây thử lại…", file=sys.stderr)
            time.sleep(60)


def declaration_line_spans(index, module, name):
    """{(tệp, dòng): True} cho mọi dòng nằm trong khai báo đúng tên `name`."""
    spans = []
    for path, entry in index.items():
        for start, end, kind, container, _ck, symbol in entry["symbols"]:
            if symbol == name and not module.is_local(
                    [start, end, kind, container, _ck, symbol]):
                spans.append((path, start, end, kind, container))
    return spans


def print_block(path, root, start, end, mark=None, cap=None):
    """In các dòng start..end (1-based, gồm hai đầu) của tệp, kèm số dòng."""
    with open(path, encoding="utf-8", errors="replace") as handle:
        lines = handle.readlines()
    last = min(end, len(lines))
    shown = last - start + 1
    truncated = False
    if cap is not None and shown > cap:
        last = start + cap - 1
        shown = cap
        truncated = True
    for number in range(start, last + 1):
        text = lines[number - 1].rstrip("\n")
        flag = "▸" if number == mark else " "
        print(f"  {flag}{number:5d} │ {text}")
    if truncated:
        print(f"        … (còn {end - last} dòng nữa)")


def main(argv):
    args = list(argv[1:])
    if not args or args[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0
    name = args[0]
    rest = args[1:]

    def option(flag, default):
        if flag in rest:
            return int(rest[rest.index(flag) + 1])
        return default

    limit = option("--limit", LIMIT)
    context = option("--context", CONTEXT)
    full = "--full" in rest

    module = load_index_module()
    root = module.repo_root()
    index = build_index(module, root)

    # 1) Khai báo
    decls = declaration_line_spans(index, module, name)
    if not decls:
        near = set()
        for entry in index.values():
            for _s, _e, _k, _c, _ck, symbol in entry["symbols"]:
                if name in symbol and symbol != name:
                    near.add(symbol)
        if near:
            print(f"Không có khai báo đúng tên “{name}”. Có tên gần giống:")
            for symbol in sorted(near)[:20]:
                print(f"  {symbol}")
        else:
            print(f"Không có khai báo nào khớp “{name}”.")

    print(f"Ký hiệu “{name}”: {len(decls)} khai báo.")
    for path, start, end, kind, container in sorted(decls):
        where = "" if container in ("-", "") else f"  trong {container}"
        print(f"  {module.rel(root, path)}:{start}-{end}  {kind}{where}")
        print_block(path, root, start, end, cap=DECL_CAP)

    # --full: in trọn tệp chứa khai báo, khi tên ngắn
    if full and decls:
        if len(name) <= FULL_NAME_MAX:
            path, _s, _e, _k, _c = sorted(decls)[0]
            print(f"\nCả tệp khai báo ({module.rel(root, path)}):")
            print_block(path, root, 1, 10 ** 9)
        else:
            print(f"\n--full: tên dài hơn {FULL_NAME_MAX} ký tự nên không in cả tệp "
                  "(chỉ in khai báo ở trên).")

    # 2) Chỗ dùng
    pattern = re.compile(r"(?<![\w])" + re.escape(name) + r"(?![\w])")
    decl_ranges = {}
    for path, start, end, _kind, _container in decls:
        decl_ranges.setdefault(path, []).append((start, end))

    def inside_decl(path, line):
        for start, end in decl_ranges.get(path, []):
            if start <= line <= end:
                return True
        return False

    hits = []
    for path in sorted(index):
        try:
            with open(path, encoding="utf-8", errors="replace") as handle:
                lines = handle.readlines()
        except OSError:
            continue
        for number, line in enumerate(lines, 1):
            if name in line and pattern.search(line) and not inside_decl(path, number):
                hits.append((path, number))

    print(f"\nChỗ dùng: {len(hits)} chỗ (ngoài khai báo), hiện "
          f"{min(len(hits), limit)} (giới hạn {limit}).")
    for path, number in hits[:limit]:
        print(f"  {module.rel(root, path)}:{number}")
        print_block(path, root, max(1, number - context), number + context,
                    mark=number)
    if len(hits) > limit:
        print(f"  … còn {len(hits) - limit} chỗ nữa (dùng --limit để xem thêm).")

    return 0 if (decls or hits) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
