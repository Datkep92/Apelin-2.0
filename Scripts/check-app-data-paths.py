#!/usr/bin/env python3
"""Giữ cho dữ liệu của app luôn đọc/ghi ở thư mục dùng chung.

Vì sao có: app có thể được hệ thống cấp một *data container*, nên
`NSHomeDirectory()` trả về một đường dẫn nằm trong
`Containers/Data/Application/<uuid>` — khác hẳn thư mục dùng chung
`~/Documents/wiki.qaq.apelin` mà postinst của gói tạo ra và mà apelind, host
phiên và các worker cùng đọc. Trên roothide thì `NSHomeDirectory()` lại trả
`/var/mobile` của hệ thống, không phải của bootstrap. Dựng đường dẫn dữ liệu từ
đó thì tệp ghi ra không bao giờ là tệp bên kia đọc — đúng lỗi đã sửa một lần ở
`applyBackup` (0.4.184) và hai lần nữa ở trình soạn HTML và thư mục lệnh chéo.
Mọi đường dẫn dữ liệu của app phải dựng từ `DataFolder.app`.

Cổng này báo hai loại:

1. Vi phạm: một tệp mã của app (ngoài danh sách miễn trừ có lý do) có dùng
   `NSHomeDirectory()`, `homeDirectoryForCurrentUser`, `.documentDirectory` hay
   `urls(for: .documentDirectory…)` để dựng đường dẫn.
2. Chỗ bắt buộc: hai tệp đã sửa phải dựng đường dẫn dữ liệu từ `DataFolder.app`
   và không còn dùng cách lấy đường dẫn nhà.

Dòng chỉ có trong chú thích (`//`, `///`, `*`, `/*`) được bỏ qua: chúng giải
thích chính cái bẫy này.

Dùng:
    python3 Scripts/check-app-data-paths.py <thư mục Apelin>

Mã thoát 0 khi sạch; 1 khi có vi phạm hoặc chỗ bắt buộc chưa đúng; 2 khi thiếu
tham số / thư mục.
"""

from __future__ import annotations

import os
import re
import sys

# Những chỗ cố ý đọc đường dẫn nhà để *nhận ra* container hoặc roothide — đó là
# cách lấy đường dẫn dùng chung đúng, không phải lỗi. Đường dẫn tính từ gốc kho.
ALLOWLIST = {
    "Apelin/Service/ApelinService.swift",       # mobileHome: nhận container/roothide rồi bỏ qua
    "Apelin/Application/LegacyHome.swift",      # legacyFolder: đọc container cũ để mang dữ liệu sang
}

# Hai chỗ từng dựng đường dẫn từ NSHomeDirectory(): nay phải dùng DataFolder.app.
REQUIRED = {
    "Apelin/Interface/Chats/HTMLPlaygroundController.swift",
    "Apelin/Interface/Chats/Commands/ChatCommandStore.swift",
}

HOME_APIS = re.compile(
    r"NSHomeDirectory\s*\(|homeDirectoryForCurrentUser|\.documentDirectory\b|"
    r"urls\s*\(\s*for\s*:\s*\.documentDirectory"
)

COMMENT_PREFIXES = ("//", "/*", "*")


def is_comment(line: str) -> bool:
    return line.lstrip().startswith(COMMENT_PREFIXES)


def scan(app_dir: str, root: str):
    """Trả về (vi phạm, thiếu DataFolder.app, còn dùng đường dẫn nhà).

    Mỗi phần tử là một chuỗi 'tệp:dòng: nội dung'.
    """
    violations = []
    missing_datafolder = []
    still_home = []
    for current, _dirs, files in os.walk(app_dir):
        for name in files:
            if not name.endswith(".swift"):
                continue
            path = os.path.join(current, name)
            rel = os.path.relpath(path, root)
            try:
                with open(path, encoding="utf-8") as handle:
                    lines = handle.readlines()
            except OSError as error:
                violations.append(f"{rel}: không đọc được: {error}")
                continue
            uses_datafolder = False
            home_hits = []
            for number, raw in enumerate(lines, 1):
                if "DataFolder.app" in raw:
                    uses_datafolder = True
                if is_comment(raw):
                    continue
                if HOME_APIS.search(raw):
                    home_hits.append(f"{rel}:{number}: {raw.strip()}")
            if rel in REQUIRED:
                if not uses_datafolder:
                    missing_datafolder.append(rel)
                still_home.extend(home_hits)
            elif rel in ALLOWLIST:
                continue
            else:
                violations.extend(home_hits)
    return violations, missing_datafolder, still_home


def main(argv) -> int:
    if len(argv) != 2:
        print("usage: check-app-data-paths.py <thư mục Apelin>", file=sys.stderr)
        return 2
    app_dir = os.path.abspath(argv[1])
    if not os.path.isdir(app_dir):
        print(f"error: không có thư mục {app_dir}", file=sys.stderr)
        return 2
    root = os.path.dirname(app_dir)

    violations, missing_datafolder, still_home = scan(app_dir, root)

    failed = False
    if violations:
        failed = True
        print("error: dựng đường dẫn dữ liệu từ đường dẫn nhà thay vì "
              "DataFolder.app — nó trả về trong container/roothide, không phải "
              "thư mục dùng chung:", file=sys.stderr)
        for hit in violations:
            print(f"  {hit}", file=sys.stderr)
    if missing_datafolder:
        failed = True
        print("error: chỗ này phải dựng đường dẫn dữ liệu từ DataFolder.app:",
              file=sys.stderr)
        for rel in missing_datafolder:
            print(f"  {rel}", file=sys.stderr)
    if still_home:
        failed = True
        print("error: chỗ này vẫn còn dùng đường dẫn nhà:", file=sys.stderr)
        for hit in still_home:
            print(f"  {hit}", file=sys.stderr)

    if failed:
        return 1
    print("ok: đường dẫn dữ liệu của app dựng từ DataFolder.app")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))