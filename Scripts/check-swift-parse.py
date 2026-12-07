#!/usr/bin/env python3
"""Kiểm cú pháp Swift bằng chính trình biên dịch `swiftc` có sẵn trên máy.

Vì sao có: `check-swift-syntax.py` chỉ cân dấu ngoặc khi thiếu bộ đọc
tree-sitter (chế độ `token-fallback`), nên nó bỏ qua gần hết lỗi ngữ pháp thật.
Máy này có `swiftc` (bản 5.9.2 của bootstrap Procursus) — một bộ đọc Swift thật,
chạy ngay, không cần cài gì.

Một trở ngại phải xử lý: `swiftc` trên máy là bản 5.9.2, còn mã dự án viết theo
cú pháp mới hơn — dấu phẩy cuối dòng trong danh sách tham số và lời gọi hàm
(SE-0439, có từ Swift 6.1). Với những tệp ấy `swiftc` báo lỗi oan
`unexpected ',' separator`, chiếm phần lớn tệp trong kho. Vì vậy trước khi đọc,
script chép mã sang một tệp tạm và **bỏ dấu phẩy cuối dòng đứng ngay trước dấu
đóng `)` hoặc `]`**; bỏ một dấu phẩy cuối như thế không đổi nghĩa chương trình,
chỉ đưa mã về dạng mà bản 5.9.2 hiểu được. Chỉ đụng dấu phẩy ở vị trí mã, không
đụng chuỗi, chuỗi thô và chú thích.

Trở ngại thứ hai: bản 5.9.2 cũng không nhận tên trong dấu huyền có ký tự ngoài
chữ–số–gạch dưới (`func `một tên dài`()`, `func `==`()`), đúng lối đặt tên của
swift-testing; nó báo oan `expected identifier in function declaration`. Với những
tên ấy script **đổi mọi ký tự không phải chữ, số hay gạch dưới thành `_`** trong
bản tạm. Vì chỉ chạy ở chế độ đọc cú pháp, tên đổi đi không ảnh hưởng việc kiểm;
chỉ đụng dấu huyền ở vị trí mã, không đụng chuỗi, chuỗi thô và chú thích.

Trở ngại thứ ba: `nonisolated(unsafe)` (Swift 5.10, dùng trong mã kiểm của kho) —
bản 5.9.2 không biết tham số `(unsafe)` nên báo oan `expected 'var' keyword`. Bản
tạm bỏ phần `(unsafe)`, chỉ còn `nonisolated`; đây cũng là thao tác ở vị trí mã.
Cùng lối ấy, script bỏ dấu phẩy cuối dòng và chuẩn hoá tên trong dấu huyền.

Vì sao **gộp lô**: `swiftc` mất ~2 giây chỉ để khởi động. Gọi riêng từng tệp thì
N tệp tốn N lần khởi động; gom hết vào **một lần gọi `swiftc -parse`** thì N tệp
chỉ tốn một lần khởi động cộng chút ít cho mỗi tệp. Chế độ `--typecheck` vẫn
từng tệp một (cần SDK, và mỗi tệp là một module riêng).

Trở ngại thứ tư: `swiftc` chỉ cho mã cấp cao nhất nằm trong tệp **đúng tên**
`main.swift`, và chỉ **một** tệp như thế mỗi lần gọi. Kho có 28 tệp `main.swift`;
gộp chúng vào lô thì mọi tệp ngoài cái đầu tiên bị báo oan
`expressions are not allowed at the top level` và lỗi dây chuyền theo sau. Vì vậy
script tách tệp tên `main.swift` ra **kiểm riêng từng tệp**, giữ nguyên tên, còn
phần còn lại mới gộp lô (mỗi lô `CHUNK` tệp).

Dùng:
    python3 Scripts/check-swift-parse.py <tệp>...
    python3 Scripts/check-swift-parse.py --json <tệp>...
    python3 Scripts/check-swift-parse.py --typecheck --sdk <đường-dẫn> <tệp>...

In mỗi lỗi một dòng `error: tệp:dòng:cột thông-điệp`; mã thoát 1 khi có lỗi.
`--json` in `{"mode": …, "errors": [{"path","line","column","message"} …]}` để
máy đọc. Máy không có `swiftc` thì in `mode: none` và thoát 0 — coi như bỏ qua,
không phá cổng gọi nó.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile

DEFAULT_SDK = "/var/mobile/Documents/wiki.qaq.apelin/SDKs/iphoneos16.4-7e4638db"
TARGET = "arm64-apple-ios16.0"
LIMITS = {"max_errors": 100}
# `swiftc` chỉ cho mã cấp cao nhất nằm trong tệp **đúng tên** `main.swift`, và chỉ
# một tệp như thế mỗi lần gọi; tệp ấy phải kiểm riêng, không gộp lô.
MAIN_NAME = "main.swift"
# Số tệp mỗi lần gọi `swiftc -parse`; nhỏ để một tệp lớn không kéo cả lô.
CHUNK = 150
# swiftc khởi động chậm; cho dư thời gian cho một lô lớn.
BATCH_TIMEOUT = 180


def parse_args():
    parser = argparse.ArgumentParser(
        description="Kiểm cú pháp Swift bằng swiftc trên máy.")
    parser.add_argument("files", nargs="+", help="tệp .swift cần kiểm")
    parser.add_argument("--typecheck", action="store_true",
                        help="kiểm cả kiểu, không chỉ cú pháp (chỉ dùng cho mã "
                             "đứng một mình; tệp cần module của kho sẽ báo thiếu)")
    parser.add_argument("--sdk", default=DEFAULT_SDK, help="đường dẫn SDK")
    parser.add_argument("--max-errors", type=int, default=LIMITS["max_errors"],
                        help="số lỗi in tối đa")
    parser.add_argument("--json", action="store_true",
                        help="in kết quả dạng JSON cho máy đọc")
    return parser.parse_args()


def normalize_for_parser(source: str) -> str:
    """Đưa mã về dạng bản swiftc 5.9.2 đọc được, không đổi nghĩa.

    Bỏ dấu phẩy cuối dòng đứng ngay trước `)`/`]`, và đổi mọi ký tự không phải
    chữ, số hay gạch dưới bên trong tên nằm giữa hai dấu huyền thành `_`. Đi qua
    từng ký tự, sao chép nguyên chuỗi, chuỗi thô và chú thích.
    """
    n = len(source)
    out = []
    i = 0
    while i < n:
        ch = source[i]

        if ch == "/" and i + 1 < n and source[i + 1] == "/":
            end = source.find("\n", i)
            end = n if end < 0 else end
            out.append(source[i:end])
            i = end
            continue

        if ch == "/" and i + 1 < n and source[i + 1] == "*":
            end = source.find("*/", i + 2)
            end = n if end < 0 else end + 2
            out.append(source[i:end])
            i = end
            continue

        if ch == "#" or source.startswith('"""', i):
            leading = 0
            while i + leading < n and source[i + leading] == "#":
                leading += 1
            quote_at = i + leading
            if quote_at < n and source[quote_at] == '"':
                multiline = source.startswith('"""', quote_at)
                quote_len = 3 if multiline else 1
                if multiline:
                    trailing = 0
                    while (quote_at + quote_len + trailing < n
                           and source[quote_at + quote_len + trailing] == "#"):
                        trailing += 1
                    closing = "#" * trailing + '"""' + "#" * leading
                else:
                    closing = '"' + "#" * leading
                end = source.find(closing, quote_at + quote_len)
                end = n if end < 0 else end + len(closing)
                out.append(source[i:end])
                i = end
                continue
            out.append(ch)
            i += 1
            continue

        if ch == '"':
            j = i + 1
            while j < n:
                if source[j] == "\\":
                    j += 2
                    continue
                if source[j] == '"':
                    j += 1
                    break
                j += 1
            out.append(source[i:j])
            i = j
            continue

        if ch == "`":
            end = source.find("`", i + 1)
            if end < 0:
                out.append(source[i:])
                break
            name = source[i + 1:end]
            out.append("`" + "".join(
                c if (c.isascii() and (c.isalnum() or c == "_")) else "_"
                for c in name) + "`")
            i = end + 1
            continue

        # `nonisolated(unsafe)` (Swift 5.10) — bản 5.9.2 không biết tham số này
        # nên báo oan `expected 'var' keyword`. Bỏ phần trong ngoặc là đủ.
        if (source.startswith("nonisolated(unsafe)", i)
                and not (i > 0 and (source[i - 1].isalnum()
                                    or source[i - 1] == "_"))):
            out.append("nonisolated")
            i += len("nonisolated(unsafe)")
            continue

        if ch == ",":
            k = i + 1
            while k < n and source[k] in " \t\r\n":
                k += 1
            if k < n and source[k] in ")]":
                i += 1
                continue

        out.append(ch)
        i += 1
    return "".join(out)


def swiftc_path():
    return shutil.which("swiftc")


def real_path_for(line: str, mapping: dict) -> str:
    """swiftc in đường dẫn tệp tạm; đổi về đường dẫn thật của người dùng."""
    for temp_path, real_path in mapping.items():
        if temp_path in line:
            return line.replace(temp_path, real_path, 1)
    return line


def record_from_line(line: str, mapping: dict):
    """Đổi một dòng `tệp:dòng:cột: error: thông-điệp` thành dict, hoặc None.

    Đường dẫn tệp tạm được đổi về đường dẫn thật trước khi tách.
    """
    line = real_path_for(line, mapping)
    marker = ": error: "
    at = line.find(marker)
    if at < 0:
        return None
    head, message = line[:at], line[at + len(marker):]
    parts = head.rsplit(":", 2)
    if len(parts) != 3:
        return {"path": head, "line": 0, "column": 0, "message": message}
    path, line_no, column = parts
    try:
        line_no = int(line_no)
        column = int(column)
    except ValueError:
        line_no = column = 0
    return {"path": path, "line": line_no, "column": column, "message": message}


def write_temp_sources(paths, workdir):
    """Chép bản đã chuẩn hoá của từng tệp vào workdir, trả về (mapping, temp_paths).

    mapping: đường dẫn tệp tạm → đường dẫn thật (để đổi lại khi báo lỗi). Tên
    tệp tạm trùng nhau thì thêm tiền tố số đếm để không đè lên nhau.
    """
    mapping, temp_paths = {}, []
    for path in paths:
        with open(path, "r", encoding="utf-8", errors="replace") as handle:
            source = handle.read()
        base = os.path.basename(path) or "file.swift"
        temp_path = os.path.join(workdir, base)
        bump = 1
        while temp_path in mapping:
            temp_path = os.path.join(workdir, "{}_{}".format(bump, base))
            bump += 1
        with open(temp_path, "w", encoding="utf-8") as handle:
            handle.write(normalize_for_parser(source))
        mapping[temp_path] = path
        temp_paths.append(temp_path)
    return mapping, temp_paths


def parse_batch(swiftc: str, paths) -> list:
    """Chạy `swiftc -parse` một lần cho cả lô, trả về danh sách dict lỗi."""
    workdir = tempfile.mkdtemp(prefix="check-swift-parse-")
    try:
        mapping, temp_paths = write_temp_sources(paths, workdir)
        try:
            done = subprocess.run([swiftc, "-parse"] + temp_paths,
                                  capture_output=True, text=True,
                                  timeout=BATCH_TIMEOUT)
        except subprocess.TimeoutExpired:
            return [{"path": "", "line": 0, "column": 0,
                     "message": "quá hạn chờ swiftc"}]
        text = done.stdout + done.stderr
    finally:
        shutil.rmtree(workdir, ignore_errors=True)
    records = []
    for line in text.splitlines():
        if ": error:" not in line:
            continue
        record = record_from_line(line, mapping)
        if record is not None:
            records.append(record)
    return records


def parse_one(swiftc: str, path, args) -> list:
    """Chế độ --typecheck: từng tệp một, kèm SDK và target."""
    workdir = tempfile.mkdtemp(prefix="check-swift-parse-")
    try:
        mapping, temp_paths = write_temp_sources([path], workdir)
        temp_path = temp_paths[0]
        cmd = [swiftc, "-parse", "-typecheck", "-sdk", args.sdk, "-target", TARGET,
               temp_path]
        try:
            done = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
        except subprocess.TimeoutExpired:
            return [{"path": path, "line": 0, "column": 0,
                     "message": "quá hạn chờ swiftc"}]
        text = done.stdout + done.stderr
    finally:
        shutil.rmtree(workdir, ignore_errors=True)
    records = []
    for line in text.splitlines():
        if ": error:" not in line:
            continue
        record = record_from_line(line, mapping)
        if record is not None:
            records.append(record)
    return records


def emit(records, args, mode) -> None:
    if args.json:
        print(json.dumps({"mode": mode, "errors": records}, ensure_ascii=False))
        return
    print("mode: swiftc" if mode == "swiftc" else "mode: none (không có swiftc)")
    for record in records[:args.max_errors]:
        print("error: {}:{}:{} {}".format(
            record["path"], record["line"], record["column"], record["message"]))
    if len(records) > args.max_errors:
        print("errors truncated at {}".format(args.max_errors))


def main(argv):
    args = parse_args()
    swiftc = swiftc_path()
    if not swiftc:
        emit([], args, "none")
        return 0

    records = []
    for path in args.files:
        if not os.path.isfile(path):
            records.append({"path": path, "line": 0, "column": 0,
                            "message": "không có tệp"})

    # Tệp tên `main.swift` kiểm riêng (xem MAIN_NAME); phần còn lại gộp lô.
    present = [p for p in args.files if os.path.isfile(p)]
    mains = [p for p in present if os.path.basename(p) == MAIN_NAME]
    others = [p for p in present if p not in mains]

    if args.typecheck:
        for path in present:
            records.extend(parse_one(swiftc, path, args))
    else:
        for i in range(0, len(others), CHUNK):
            records.extend(parse_batch(swiftc, others[i:i + CHUNK]))
        for path in mains:
            records.extend(parse_batch(swiftc, [path]))

    emit(records, args, "swiftc")
    return 1 if records else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
