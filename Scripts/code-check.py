#!/usr/bin/env python3
"""Kiểm đúng và nhanh cho những tệp vừa sửa — chỉ chạy cổng liên quan tới từng
tệp, thay vì bắt cả kho chạy hết cả bộ cổng (Scripts/quick-check.sh).

Vì sao có: sau khi sửa một hai tệp, chạy cả bộ kiểm toàn kho vừa chậm vừa thừa.
Ở đây mỗi tệp chỉ đi qua những cổng thật sự nói về nó: tệp Swift thì kiểm cú
pháp (và nhãn điều khiển nếu nằm trong giao diện), tệp Python thì dịch thử, tài
liệu hướng dẫn thì so lại đường dẫn, plist của apelind thì kiểm đường dẫn
launchd. Cuối cùng luôn hỏi `git diff --check` cho đúng các tệp ấy.

**Kiểm cú pháp Swift bằng trình biên dịch thật.** Máy có `swiftc` (bản 5.9.2 của
bootstrap), nên các tệp `.swift` đi qua `check-swift-parse.py` — bộ đọc Swift
thật, gom cả lô vào một lần chạy cho khỏi trả giá khởi động nhiều lần. Chỉ khi
máy không có `swiftc`, hoặc khi gọi kèm `--fast`, mới lùi về bộ đọc nhẹ
`check-swift-syntax.py` (tree-sitter / cân dấu ngoặc).

Cổng nào không chạy theo từng tệp được thì ghi rõ là bỏ qua kèm lý do, chứ
không gọi sai tham số rồi báo lỗi oan.

Dùng:
    python3 Scripts/code-check.py <tệp>...
    python3 Scripts/code-check.py --path GỐC_KHO <tệp>...
    python3 Scripts/code-check.py --fast <tệp>...        # bỏ qua trình biên dịch
    python3 Scripts/code-check.py Apelin/Interface/Search/TextSearch.swift

In một dòng cho mỗi cổng: đạt / LỖI / bỏ qua, kèm số giây. Mã thoát 1 khi có
cổng lỗi, 0 khi mọi thứ đạt (hoặc chỉ bỏ qua).
"""

import os
import shutil
import subprocess
import sys
import tempfile
import time
import unicodedata

SCRIPT = os.path.abspath(__file__)
HERE = os.path.dirname(SCRIPT)


def repo_root() -> str:
    # Chuẩn hoá NFC: tên thư mục dự án có tiếng Việt, trên iOS có thể là NFD.
    return norm(os.path.realpath(os.path.dirname(HERE)))


def norm(path: str) -> str:
    """Tên tệp trên iOS có thể ở dạng NFD hay NFC; đưa hết về NFC để so sánh."""
    return unicodedata.normalize("NFC", path)


def run(argv, cwd, env=None):
    started = time.monotonic()
    result = subprocess.run(argv, cwd=cwd, env=env, capture_output=True, text=True)
    return result.returncode, result.stdout + result.stderr, time.monotonic() - started


def script(name: str) -> str:
    """Cổng nằm cạnh script này, gọi bằng đường dẫn tuyệt đối cho chắc."""
    return os.path.join(HERE, name)


def gates_for(root: str, path: str, use_swiftc: bool):
    """Danh sách (tên, argv) chạy cho tệp này, và danh sách bỏ qua (tên, lý do).

    ``use_swiftc``: cú pháp Swift đã được một lô chung lo (bằng trình biên dịch),
    nên cổng theo-tệp không nhắc lại; khi False thì mới kiểm từng tệp.
    """
    rel = norm(os.path.relpath(path, root))
    ext = os.path.splitext(path)[1]
    base = os.path.basename(path)
    gates, skips = [], []

    if ext == ".swift":
        if not use_swiftc:
            gates.append(("cú pháp Swift", [sys.executable, script("check-swift-syntax.py"),
                                            "--path", path]))
        if rel.startswith("Apelin" + os.sep + "Interface" + os.sep):
            gates.append(("nhãn điều khiển", [sys.executable, script("check-accessibility.py"),
                                              path]))
        # Ba cổng dưới đây đọc bảng ngữ cảnh (.xcstrings), không đọc từng tệp
        # Swift, nên không soi được riêng tệp này.
        skips.append(("khoá cũ / định dạng chuỗi / khoá catalog",
                      "chạy trên bảng .xcstrings, không theo tệp .swift"))
    elif ext == ".py" and rel.startswith("Scripts" + os.sep):
        gates.append(("cú pháp Python", [sys.executable, "-m", "py_compile", path]))
    elif ext == ".md" and rel.startswith("Documents" + os.sep + "Guides" + os.sep):
        gates.append(("hướng dẫn còn đúng", [sys.executable, script("check-guides.py"),
                                             "--path", root]))
    elif ext == ".plist":
        if "apelind" in base:
            gates.append(("đường dẫn launchd", [sys.executable,
                                                script("check-launchd-paths.py"), path]))
        else:
            skips.append(("đường dẫn launchd", "không phải plist của apelind"))
    elif ext == ".xcstrings":
        gates.append(("khoá cũ", [sys.executable, script("check-stale-strings.py"), path]))
        gates.append(("định dạng chuỗi", [sys.executable, script("check-format-strings.py"),
                                          os.path.dirname(path)]))
    else:
        skips.append(("cổng riêng", "chưa có cổng chạy theo tệp cho loại này"))

    return gates, skips


def check_swift_batch(swift_targets, root, env, counters):
    """Cú pháp Swift cho cả lô bằng trình biên dịch. Trả về True nếu đã chạy.

    ``counters`` là dict đếm ok / failed / skipped / total_s của main. Ghi một
    dòng kết quả; nếu máy thiếu `swiftc` thì trả về False để main kiểm từng tệp
    bằng bộ đọc nhẹ.
    """
    code, output, seconds = run(
        [sys.executable, script("check-swift-parse.py")] + swift_targets, root, env)
    counters["total_s"] += seconds
    first = output.splitlines()[0].strip() if output.strip() else ""
    if not first.startswith("mode: swiftc"):
        return False
    label = "cú pháp Swift (swiftc) — {} tệp".format(len(swift_targets))
    if code == 0:
        counters["ok"] += 1
        print(f"  {'đạt':<6} {label:<42s} {seconds:5.2f}s")
    else:
        counters["failed"] += 1
        print(f"  {'LỖI':<6} {label:<42s} {seconds:5.2f}s (mã {code})")
        for line in output.strip().splitlines()[-20:]:
            print(f"           {line}")
    return True


def main(argv):
    args = list(argv[1:])
    root = repo_root()
    if "--path" in args:
        at = args.index("--path")
        root = norm(os.path.realpath(args[at + 1]))
        del args[at:at + 2]
    fast = "--fast" in args
    args = [a for a in args if a != "--fast"]
    files = [a for a in args if not a.startswith("--")]
    if not files:
        print(__doc__.strip(), file=sys.stderr)
        return 2

    targets = []
    for entry in files:
        candidate = entry if os.path.isabs(entry) else os.path.join(root, entry)
        full = norm(os.path.realpath(candidate))
        if full != root and not full.startswith(root + os.sep):
            print(f"ngoài kho, từ chối: {entry}", file=sys.stderr)
            return 2
        if not os.path.isfile(full):
            print(f"không có tệp: {entry}", file=sys.stderr)
            return 2
        targets.append(full)

    print(f"Kiểm {len(targets)} tệp (gốc: {root})")

    counters = {"ok": 0, "failed": 0, "skipped": 0, "total_s": 0.0}

    # py_compile ghi ra __pycache__; đẩy hết vào thư mục tạm để kho sạch.
    cache = tempfile.mkdtemp(prefix="code-check-pyc-")
    env = dict(os.environ, PYTHONPYCACHEPREFIX=cache)

    try:
        # Cú pháp Swift: một lô duy nhất qua trình biên dịch thật (trừ --fast).
        use_swiftc = False
        swift_targets = [t for t in targets if t.endswith(".swift")]
        if swift_targets and not fast:
            use_swiftc = check_swift_batch(swift_targets, root, env, counters)

        for full in targets:
            rel = norm(os.path.relpath(full, root))
            print(f"  {rel}")
            gates, skips = gates_for(root, full, use_swiftc)
            for name, gate in gates:
                code, output, seconds = run(gate, root, env)
                counters["total_s"] += seconds
                if code == 0:
                    counters["ok"] += 1
                    print(f"    đạt    {name:<42s} {seconds:5.2f}s")
                else:
                    counters["failed"] += 1
                    print(f"    LỖI    {name:<42s} {seconds:5.2f}s (mã {code})")
                    for line in output.strip().splitlines()[-20:]:
                        print(f"           {line}")
            for name, why in skips:
                counters["skipped"] += 1
                print(f"    bỏ qua {name:<42s} {why}")
    finally:
        shutil.rmtree(cache, ignore_errors=True)

    # Luôn kết thúc bằng git diff --check cho đúng các tệp này.
    rels = [norm(os.path.relpath(f, root)) for f in targets]
    code, output, seconds = run(["git", "diff", "--check", "--"] + rels, root)
    counters["total_s"] += seconds
    if code == 0:
        counters["ok"] += 1
        print(f"  {'đạt':<6} {'diff git':<42s} {seconds:5.2f}s")
    else:
        counters["failed"] += 1
        print(f"  {'LỖI':<6} {'diff git':<42s} {seconds:5.2f}s (mã {code})")
        for line in output.strip().splitlines()[:20]:
            print(f"    {line}")

    print(f"Xong: {counters['ok']} đạt, {counters['failed']} LỖI, "
          f"{counters['skipped']} bỏ qua — {counters['total_s']:.2f}s")
    return 1 if counters["failed"] else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
