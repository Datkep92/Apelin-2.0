#!/usr/bin/env python3
"""Cổng kiểm C3: bộ trích quan hệ mã phải trả lời được, ở nơi có bộ dựng thật.

Vì sao có: trên máy, bộ đọc Swift là 5.9.2 nên không đọc được mã viết kiểu mới và
không giải được lời gọi (xem `Documents/Measurements/C3-edges-2026-12-16.md`). Trên
máy dựng (Mac/CI) thì bộ đọc là bản mới và có cả mô-đun, nên **đó** là nơi phép đo
này có nghĩa. Cổng này không đòi một con số đẹp: nó đòi bộ trích **trả lời được** —
đọc ít nhất một tệp và tìm ra khai báo của ký hiệu — vì "không tìm thấy gì" là câu
trả lời không dùng được cho câu hỏi "đổi hàm này ảnh hưởng chỗ nào".

    python3 Scripts/check-code-edges.py [--require-calls] [tên-ký-hiệu] [đường-dẫn …]

`--require-calls` siết cổng lại: ở nơi đọc được cả mô-đun (máy dựng) thì bộ trích
phải giải được **ít nhất một lời gọi**; "khai báo có, lời gọi 0" là đỏ, không
phải một số 0 lặng lẽ. Đặt cờ này ở bước CI có mô-đun đã dựng; trên máy thì
không, vì bộ đọc Swift ở đây không đọc nổi mô-đun này.
"""

import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
# A symbol and a folder both readers can read: the device's Swift is older than
# much of this repository, so the gate would otherwise fail for a reason that
# is about the machine, not about the code.
DEFAULT_SYMBOL = "RepairPolicy"
DEFAULT_PATHS = ["Packages/ApelinAgent/Sources/ApelinAgent/IDE"]


def main(argv):
    require_calls = "--require-calls" in argv
    rest = [arg for arg in argv if arg != "--require-calls"]
    symbol = rest[0] if rest else DEFAULT_SYMBOL
    paths = rest[1:] or DEFAULT_PATHS
    run = subprocess.run(
        [sys.executable, os.path.join(HERE, "ide-code-edges.py"), symbol] + paths,
        capture_output=True, text=True, cwd=ROOT, timeout=900,
    )
    if run.returncode != 0:
        print("bộ trích quan hệ thoát lỗi:", run.returncode, file=sys.stderr)
        print((run.stderr or "").strip()[-500:], file=sys.stderr)
        return 1
    try:
        answer = json.loads(run.stdout)
    except ValueError:
        print("bộ trích không in ra JSON đọc được", file=sys.stderr)
        print((run.stdout or "")[:300], file=sys.stderr)
        return 1
    edges = answer.get("edges", [])
    declarations = [edge for edge in edges if edge.get("kind") == "declaration"]
    resolved = [edge for edge in edges if edge.get("confidence") == "resolved"]
    calls = [edge for edge in edges if edge.get("kind") == "call"]
    # Cạnh khai báo cũng mang `resolved` khi bộ đọc chạy được, nên “có cạnh đã
    # giải” chưa nói gì về lời gọi: cổng phải đếm riêng lời gọi đã giải.
    resolved_calls = [edge for edge in resolved if edge.get("kind") == "call"]
    print(
        f"ký hiệu: {answer.get('symbol')} · tệp quét: {answer.get('scanned_files')} · "
        f"tệp đọc: {answer.get('read_files')} · cạnh: {len(edges)} "
        f"(khai báo {len(declarations)}, lời gọi {len(calls)}, đã giải {len(resolved)}, "
        f"lời gọi đã giải {len(resolved_calls)}) · giây: {answer.get('seconds')}"
    )
    for note in answer.get("notes", []):
        print("  · " + note)
    if not declarations:
        print(
            "không tìm ra khai báo nào của ký hiệu này: câu trả lời không dùng được",
            file=sys.stderr,
        )
        return 1
    if require_calls and not resolved_calls:
        print(
            "đọc được mô-đun mà không giải được lời gọi nào: cổng đòi ít nhất một "
            "lời gọi đã giải, không nhận số 0 lặng lẽ",
            file=sys.stderr,
        )
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
