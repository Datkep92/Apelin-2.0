#!/usr/bin/env python3
"""Kiểm tài liệu trong Documents/Guides còn trỏ đúng tệp thật.

Vì sao có: bản đồ dự án chỉ đáng tin khi nó không lặng lẽ sai. Tài liệu hay nhắc
đường dẫn tệp; tệp bị đổi tên hay xoá thì câu văn vẫn nằm đó và phiên sau đi tìm
một chỗ không còn. Cổng này đọc mọi đường dẫn được viết trong dấu `…` ở các tài
liệu hướng dẫn, thử xem tệp ấy có thật không (đối chiếu với gốc kho, và với cả
thư mục của chính tài liệu cho lối viết `../../TÊN.md`), rồi báo những chỗ đã mất.

Dùng:
    python3 Scripts/check-guides.py [--path GỐC_KHO] [-v]

Mã thoát 0 khi mọi đường dẫn còn đúng; 1 khi có đường dẫn mất.
"""

import os
import re
import sys

SKIP_FILES = {"DECISIONS.md"}
SUFFIXES = (
    ".swift", ".md", ".py", ".sh", ".c", ".h", ".m", ".json", ".jsonl", ".yml",
    ".yaml", ".plist", ".xcconfig", ".pbxproj", ".xcstrings", ".entitlements",
    ".ps1", ".txt", ".html", ".fig", ".tmpl", ".template",
)
PLACEHOLDER_CHARS = ("<", ">", "*", "…", "{", "}", "$", "§")

BACKTICK = re.compile(r"`([^`\n]+)`")
INDEX_LINK = re.compile(r"\]\(([0-9]{2}-[^)\s]+\.md)\)")


def looks_like_path(span: str) -> bool:
    if any(char in span for char in PLACEHOLDER_CHARS):
        return False
    if "/" not in span or span.startswith(("/", "~", "http")):
        return False
    if any(char.isspace() for char in span):
        return False
    if span.split("/")[-1].startswith("."):
        return False
    return span.endswith(SUFFIXES)


def classify(root: str, doc_dir: str, span: str) -> str:
    """'ok' (có thật) | 'missing' (đường dẫn trong kho mà tệp đã mất) | 'foreign'.

    'foreign' là những đường dẫn không thuộc kho — ví dụ đường dẫn trên máy
    (`Library/MobileSubstrate/…`) hay lối viết tương đối trong tài liệu khác; cổng
    này không có ý kiến về chúng.
    """
    first = span.split("/")[0]
    if first not in (".", "..") and os.path.exists(os.path.join(root, first)):
        return "ok" if os.path.exists(os.path.join(root, span)) else "missing"
    if os.path.exists(os.path.join(doc_dir, span)):
        return "ok"
    return "foreign"


def check_file(root: str, path: str):
    """Trả về (số đường dẫn trong kho đã xét, danh sách (dòng, đường dẫn) đã mất)."""
    doc_dir = os.path.dirname(path)
    checked, missing = 0, []
    with open(path, errors="replace") as handle:
        for number, line in enumerate(handle, 1):
            for span in BACKTICK.findall(line):
                if not looks_like_path(span):
                    continue
                verdict = classify(root, doc_dir, span)
                if verdict == "foreign":
                    continue
                checked += 1
                if verdict == "missing":
                    missing.append((number, span))
    return checked, missing


def check_index(root: str, readme: str):
    """Danh sách trong README.md phải trỏ tới tài liệu có thật."""
    missing = []
    with open(readme, errors="replace") as handle:
        for number, line in enumerate(handle, 1):
            for target in INDEX_LINK.findall(line):
                if not os.path.exists(os.path.join(os.path.dirname(readme), target)):
                    missing.append((number, target))
    return missing


def main(argv):
    root = None
    verbose = False
    for index, arg in enumerate(argv):
        if arg == "--path" and index + 1 < len(argv):
            root = argv[index + 1]
        if arg in ("-v", "--verbose"):
            verbose = True
    if root is None:
        root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    root = os.path.realpath(root)
    guides = os.path.join(root, "Documents", "Guides")
    if not os.path.isdir(guides):
        print(f"không thấy thư mục hướng dẫn: {guides}", file=sys.stderr)
        return 2

    total, problems = 0, 0
    for name in sorted(os.listdir(guides)):
        if not name.endswith(".md") or name in SKIP_FILES:
            continue
        path = os.path.join(guides, name)
        checked, missing = check_file(root, path)
        total += checked
        if missing:
            problems += len(missing)
            print(f"{name}: {len(missing)} đường dẫn không còn")
            for number, span in missing:
                print(f"  dòng {number}: {span}")

    readme = os.path.join(guides, "README.md")
    if os.path.exists(readme):
        missing = check_index(root, readme)
        problems += len(missing)
        for number, target in missing:
            print(f"README.md: dòng {number} trỏ tới {target} — không có")

    if verbose:
        print(f"đã xét {total} đường dẫn trong Documents/Guides")
    if problems:
        print(f"{problems} chỗ cần sửa lại tài liệu")
        return 1
    print(f"hướng dẫn còn đúng ({total} đường dẫn đã xét)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
