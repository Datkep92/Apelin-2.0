#!/usr/bin/env python3
"""Chẩn đoán cho màn «Chẩn đoán» của Apelin (IDE C2b-1b).

Dự án này là một workspace: apelin-build không có mô tả dựng để kiểm, nên nó
chạy script này — khai trong `apelin-project.json` dưới khoá `check` — và đọc
đầu ra JSON của nó. Mỗi tham số là một tệp `.swift` hoặc một thư mục; thư mục
được mở rộng thành mọi tệp `.swift` bên trong (đệ quy), rồi tất cả đi qua
`Scripts/check-swift-parse.py --json` (bộ đọc Swift thật của máy).

In đúng một dòng JSON: `{"errors": [{"path", "line", "column", "message"} …]}`.
Đường dẫn trong `path` giữ nguyên như đã truyền vào (tương đối gốc dự án), nên
màn Chẩn đoán quy được về tệp trong dự án và mở đúng dòng.

Chỉ kiểm những tệp đã chỉ định: kiểm cả kho bằng `swiftc -parse` rất chậm, nên
khoá `check` liệt kê đúng vùng mã cần. Muốn rộng hơn thì thêm thư mục vào đó.

    python3 Scripts/ide-diagnostics.py <đường dẫn>...
"""

import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PARSER = os.path.join(HERE, "check-swift-parse.py")


def swift_files(paths):
    found = []
    for path in paths:
        if os.path.isdir(path):
            for dirpath, dirnames, names in os.walk(path):
                dirnames[:] = sorted(d for d in dirnames if not d.startswith("."))
                found.extend(os.path.join(dirpath, n) for n in sorted(names) if n.endswith(".swift"))
        elif path.endswith(".swift"):
            found.append(path)
    return found


def read_errors(stdout):
    """The parser prints one JSON line; tolerate anything printed around it."""
    text = stdout.strip()
    for candidate in [text] + list(reversed(text.splitlines())):
        try:
            data = json.loads(candidate)
        except ValueError:
            continue
        if isinstance(data, dict) and isinstance(data.get("errors"), list):
            return data["errors"]
    return None


def main(argv):
    files = swift_files(argv[1:])
    if not files:
        print(json.dumps({"errors": []}))
        return 0
    interpreter = sys.executable or "python3"
    try:
        proc = subprocess.run(
            [interpreter, PARSER, "--json", *files],
            capture_output=True, text=True,
        )
    except OSError as error:
        print(json.dumps({"errors": [{"path": "", "line": 0, "column": 0,
                                      "message": "cannot run the Swift parser: %s" % error}]}))
        return 0
    errors = read_errors(proc.stdout)
    if errors is None:
        detail = (proc.stderr or proc.stdout).strip().splitlines()
        message = detail[0] if detail else "the Swift parser printed nothing this script could read"
        errors = [{"path": "", "line": 0, "column": 0, "message": message}]
    print(json.dumps({"errors": errors}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
