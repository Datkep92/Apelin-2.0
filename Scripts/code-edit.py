#!/usr/bin/env python3
"""Bộ sửa mã của agent: sửa nhiều chỗ trong một lần, chèn/xoá theo khối, đổi
tên ký hiệu trong cả kho, di chuyển / xoá tệp — tất cả trong một lần gọi, có
sao lưu và tự kiểm sau khi sửa.

Vì sao có: sửa từng chỗ một bằng tay thì dễ lệch và dễ phá chỗ khác. Mọi thao
tác ở đây hoặc xong hết, hoặc không đổi gì; tệp cũ được sao lưu trước khi ghi;
và cú pháp được kiểm lại bằng chỉ mục ký hiệu (Scripts/code-index.py).

Dùng:
    python3 Scripts/code-edit.py apply <kế-hoạch.json|->   # nhiều khối cùng lúc
    python3 Scripts/code-edit.py insert --file F --after-symbol TÊN --text "..."
    python3 Scripts/code-edit.py replace-body --symbol TÊN [--file F] --text "..."
    python3 Scripts/code-edit.py remove --symbol TÊN [--file F]
    python3 Scripts/code-edit.py rename CŨ MỚI [--path THƯ_MỤC] [--apply]
    python3 Scripts/code-edit.py move SRC ĐÍCH
    python3 Scripts/code-edit.py delete TỆP
    python3 Scripts/code-edit.py parse TỆP...                 # chỉ kiểm cú pháp

Kế hoạch cho `apply` là JSON:
    {"edits": [{"file": "đường/dẫn", "find": "đoạn cũ", "replace": "đoạn mới",
                "count": 1}, ...]}

Mỗi khối hoặc khớp theo đoạn văn (`find`/`replace`/`count`), hoặc neo theo dòng
(`at_line` 1-based, `expect` là đoạn phải khớp — so khớp bỏ qua thụt lề/khoảng
trắng hai bên, `replace` là đoạn thay vào). Khối neo từ chối khi `expect` không
khớp và nói rõ dòng đang có gì:
    {"file": "đường/dẫn", "at_line": 123, "expect": "đoạn phải khớp",
     "replace": "đoạn mới"}

`replace-body` thay trọn một khai báo (chữ ký + thân) bằng tên ký hiệu, không phải
chép lại đoạn cũ; cần `--file` khi tên có ở nhiều tệp.

Sau khi ghi, mỗi tệp in một diff hợp nhất (tối đa 40 dòng) để đọc lại ngay.
Sao lưu nằm ở ~/Documents/.apelin-tools/backups/<thời-điểm>/.
"""

import difflib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import time
import unicodedata

TOOLS_DIR = os.path.expanduser("~/Documents/.apelin-tools")


def _load_index_module():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "code-index.py")
    spec = importlib.util.spec_from_file_location("code_index", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _load_claim_module():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "code-claim.py")
    spec = importlib.util.spec_from_file_location("code_claim", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def caller_label(args) -> str:
    """Nhãn của phiên đang gọi: --by, hoặc biến môi trường APELIN_CLAIM_BY."""
    if "--by" in args:
        return args[args.index("--by") + 1]
    return os.environ.get("APELIN_CLAIM_BY") or "phien-khong-ten"


def force_requested(args) -> bool:
    return "--force" in args


def positional(args, value_flags=("--by", "--path", "--file", "--text", "--line",
                                  "--after-symbol", "--symbol", "--note")):
    """Các đối số không phải cờ (bỏ cả giá trị đi kèm cờ)."""
    out, skip = [], False
    for item in args:
        if skip:
            skip = False
            continue
        if item in value_flags:
            skip = True
            continue
        if item.startswith("--"):
            continue
        out.append(item)
    return out


def guard_writes(root: str, paths, by: str, force: bool) -> None:
    """Chặn ghi vào tệp mà phiên khác đang giữ, hoặc vừa ghi xong (trong 10 phút).

    Đây là chỗ hai phiên cùng làm một dự án không giẫm chân nhau: quyền giữ nằm
    trong sổ chung (Scripts/code-claim.py), còn "vừa ghi" đọc từ sổ nhật ký nên
    vẫn chặn được cả khi phiên kia chưa kịp giữ tệp.
    """
    claims = _load_claim_module()
    blocked = []
    for path in paths:
        entry = claims.holder_other(root, path, by)
        if entry:
            blocked.append((path, entry, "đang giữ"))
            continue
        recent = claims.recent_other_writer(root, path, by)
        if recent:
            blocked.append((path, recent, "vừa ghi"))
    if blocked and not force:
        print("không ghi: tệp có phiên khác đang đụng tới", file=sys.stderr)
        for path, entry, why in blocked:
            print(f"  {os.path.relpath(path, root)} — {entry.get('by')} {why}", file=sys.stderr)
        print("dùng --by TÊN cho phiên này, hoặc --force nếu chắc chắn", file=sys.stderr)
        raise SystemExit(1)


def remember_write(root: str, paths, by: str, summary: str = "") -> None:
    claims = _load_claim_module()
    claims.claim(root, paths, by, summary)
    claims.record_write(root, by, paths, summary)


def repo_root() -> str:
    here = os.path.dirname(os.path.abspath(__file__))
    return norm(os.path.realpath(os.path.dirname(here)))


def norm(path: str) -> str:
    """Tên tệp trên iOS có thể ở dạng NFD hay NFC tuỳ nguồn; đưa hết về NFC để so
    sánh được (nếu không, cùng một thư mục lại bị coi là hai đường dẫn khác nhau)."""
    return unicodedata.normalize("NFC", path)


def inside(root: str, path: str) -> str:
    """Đường dẫn tuyệt đối đã chuẩn hoá, và phải nằm trong kho — nếu không thì dừng."""
    full = norm(os.path.realpath(os.path.abspath(path)))
    if full != root and not full.startswith(root + os.sep):
        sys.exit(f"ngoài kho, từ chối: {path}")
    return full


def backup_dir() -> str:
    stamp = time.strftime("%Y%m%d-%H%M%S")
    path = os.path.join(TOOLS_DIR, "backups", f"{stamp}-{os.getpid()}")
    os.makedirs(path, exist_ok=True)
    return path


def snapshot(root: str, path: str, where: str) -> str:
    target = os.path.join(where, os.path.relpath(path, root))
    os.makedirs(os.path.dirname(target), exist_ok=True)
    shutil.copy2(path, target)
    return target


def read_text(path: str) -> str:
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def write_text(path: str, text: str) -> None:
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)


def changes_summary(old: str, new: str) -> str:
    added = removed = 0
    for line in difflib.unified_diff(old.splitlines(), new.splitlines(), n=0, lineterm=""):
        if line.startswith("+") and not line.startswith("+++"):
            added += 1
        elif line.startswith("-") and not line.startswith("---"):
            removed += 1
    return f"+{added}/-{removed} dòng"


DIFF_LIMIT = 40


def print_diff(root: str, path: str, old: str, new: str) -> None:
    """In diff hợp nhất của một tệp vừa ghi, để người đọc review ngay (tối đa
    DIFF_LIMIT dòng; phần còn lại chỉ báo số dòng)."""
    rel = os.path.relpath(path, root)
    lines = list(difflib.unified_diff(
        old.splitlines(), new.splitlines(),
        fromfile=f"a/{rel}", tofile=f"b/{rel}", lineterm=""))
    if not lines:
        return
    for line in lines[:DIFF_LIMIT]:
        print("  " + line)
    if len(lines) > DIFF_LIMIT:
        print(f"  … còn {len(lines) - DIFF_LIMIT} dòng nữa (xem bản đầy đủ trong tệp)")


def refresh_index(root: str) -> None:
    """Cập nhật chỉ mục sau khi ghi, để tra cứu sau đó (kể cả chế độ nhanh
    ``sync=False`` của code-index.py) thấy đúng nội dung vừa sửa. Đây là bước
    best-effort: lỗi ở đây không làm hỏng lần sửa đã ghi."""
    try:
        _load_index_module().load_index(root)
    except (Exception, SystemExit) as error:  # chỉ mục lỗi không phải lỗi ghi
        print(f"  (chưa cập nhật được chỉ mục: {error})", file=sys.stderr)


def commit_edits(root: str, edits, by: str = "", force: bool = False) -> None:
    """edits: danh sách (đường dẫn, nội dung mới). Kiểm hết trước, rồi mới ghi.

    Trước khi ghi, hỏi sổ giữ tệp dùng chung: phiên khác đang giữ hoặc vừa ghi tệp
    nào thì từ chối, trừ khi --force. Ghi xong thì giữ tệp lại và ghi vết vào sổ.
    """
    contents = {}
    for path, new in edits:
        old = read_text(path)
        contents[path] = (old, new)
    guard_writes(root, list(contents), by, force)
    before = parse_problems(root, list(contents))
    where = backup_dir()
    for path, (old, new) in contents.items():
        snapshot(root, path, where)
        write_text(path, new)
        print(f"{os.path.relpath(path, root)}: {changes_summary(old, new)}")
        print_diff(root, path, old, new)
    summary = f"{len(contents)} tệp"
    remember_write(root, list(contents), by, summary)
    print(f"đã sửa {len(contents)} tệp; bản cũ ở {where}")
    refresh_index(root)
    after = parse_problems(root, list(contents))
    fresh = after - before
    for path in sorted(after - fresh):
        print(f"  (cú pháp tệp này vốn đã có chỗ ngữ pháp chưa hiểu: "
              f"{os.path.relpath(path, root)} — không phải do lần sửa này)")
    for path in sorted(fresh):
        print(f"  ⚠ cú pháp MỚI có chỗ chưa hiểu sau khi sửa: "
              f"{os.path.relpath(path, root)}", file=sys.stderr)
    return 1 if fresh else 0


# --- apply: nhiều khối trong một lần -----------------------------------------

def plain_ws(text: str) -> str:
    """Chuẩn hoá khoảng trắng để so khớp bỏ qua thụt lề: gộp mọi khoảng trắng về
    một dấu cách, bỏ khoảng trắng hai đầu."""
    return " ".join(text.split())


def apply_anchored(text: str, edit, label: str, problems: list):
    """Một khối neo theo dòng: khớp ``expect`` tại ``at_line`` (bỏ qua thụt lề), rồi
    thay bằng ``replace``. Trả về nội dung mới, hoặc None nếu lỗi (đã ghi vào
    ``problems`` — nói rõ dòng đang có gì)."""
    expect = edit.get("expect")
    replace = edit.get("replace", "")
    if expect is None:
        problems.append(f"{label}: khối neo theo dòng thiếu 'expect'")
        return None
    try:
        at_line = int(edit.get("at_line"))
    except (TypeError, ValueError):
        problems.append(f"{label}: 'at_line' phải là số nguyên (dòng, bắt đầu từ 1)")
        return None
    wanted = expect.splitlines()
    if not wanted:
        problems.append(f"{label}: 'expect' rỗng — không có gì để khớp")
        return None
    lines = text.splitlines(keepends=True)
    if at_line < 1 or at_line - 1 + len(wanted) > len(lines):
        problems.append(
            f"{label}: at_line {at_line} (cần {len(wanted)} dòng) vượt ngoài tệp "
            f"{len(lines)} dòng"
        )
        return None
    for offset, want in enumerate(wanted):
        actual = lines[at_line - 1 + offset]
        if plain_ws(actual) != plain_ws(want):
            problems.append(
                f"{label}: dòng {at_line + offset} không khớp 'expect' — "
                f"đang có: {actual.strip() or '(dòng trống)'}; cần: {want.strip()}"
            )
            return None
    tail = lines[at_line - 1 + len(wanted):]
    block = replace
    if block and not block.endswith("\n") and tail:
        block += "\n"
    return "".join(lines[:at_line - 1]) + block + "".join(tail)


def cmd_apply(root, args):
    if not args:
        sys.exit("thiếu tệp kế hoạch (hoặc '-' để đọc stdin)")
    source = sys.stdin.read() if args[0] == "-" else read_text(args[0])
    try:
        plan = json.loads(source)
    except ValueError as error:
        sys.exit(f"kế hoạch không phải JSON hợp lệ: {error}")
    edits = plan.get("edits")
    if not isinstance(edits, list) or not edits:
        sys.exit("kế hoạch phải có 'edits' là danh sách không rỗng")
    gathered = {}
    problems = []
    for index, edit in enumerate(edits, 1):
        label = f"#{index}"
        if not isinstance(edit, dict) or "file" not in edit:
            problems.append(f"{label}: thiếu 'file'")
            continue
        path = inside(root, edit["file"])
        if not os.path.isfile(path):
            problems.append(f"{label}: không có tệp {edit['file']}")
            continue
        text = gathered.get(path, read_text(path))
        if "at_line" in edit:
            new_text = apply_anchored(text, edit, label, problems)
            if new_text is not None:
                gathered[path] = new_text
        elif "find" in edit:
            find = edit.get("find")
            replace = edit.get("replace", "")
            if not find:
                problems.append(f"{label}: thiếu 'find'")
                continue
            expected = int(edit.get("count", 1))
            found = text.count(find)
            if found != expected:
                problems.append(
                    f"{label}: {edit['file']} — 'find' xuất hiện {found} lần, cần {expected}"
                )
                continue
            gathered[path] = text.replace(find, replace)
        else:
            problems.append(f"{label}: mỗi khối cần 'find' (khối cũ) hoặc 'at_line' (khối neo)")
    if problems:
        print("không sửa gì; các chỗ chưa đúng:", file=sys.stderr)
        for problem in problems:
            print("  " + problem, file=sys.stderr)
        return 1
    return commit_edits(root, list(gathered.items()), caller_label(args),
                        force_requested(args))


# --- replace-body: thay trọn một khai báo theo tên ---------------------------

def cmd_replace_body(root, args):
    def option(name, default=None):
        if name in args:
            return args[args.index(name) + 1]
        return default

    name = option("--symbol")
    text = option("--text")
    if not name:
        sys.exit("cần --symbol TÊN")
    if text is None:
        sys.exit("cần --text")
    index = _load_index_module().load_index(root)
    path_arg = option("--file")
    path = inside(root, path_arg) if path_arg else None
    rows = find_symbol(index, root, name, path)
    if not rows:
        sys.exit(f"không thấy ký hiệu {name}")
    if len(rows) > 1:
        listing = "\n".join(
            f"  {os.path.relpath(p, root)}:{s}-{e}" for p, s, e, _k, _c in rows)
        if path is None:
            sys.exit(f"{name} có ở nhiều tệp, cần --file:\n{listing}")
        sys.exit(f"{name} xuất hiện nhiều lần, chưa rõ chọn chỗ nào:\n{listing}")
    target, start, end, _kind, _container = rows[0]
    lines = read_text(target).splitlines(keepends=True)
    block = text if text.endswith("\n") else text + "\n"
    new = "".join(lines[:start - 1]) + block + "".join(lines[end:])
    return commit_edits(root, [(target, new)], caller_label(args),
                        force_requested(args))


# --- insert / remove theo ký hiệu --------------------------------------------

def symbols_of(index, path):
    entry = index.get(path)
    return entry["symbols"] if entry else []


def find_symbol(index, root, name, path=None):
    rows = []
    for candidate, entry in index.items():
        if path and candidate != path:
            continue
        for start, end, kind, container, _container_kind, symbol in entry["symbols"]:
            if symbol == name:
                rows.append((candidate, start, end, kind, container))
    return rows


def cmd_insert(root, args):
    def option(name, default=None):
        if name in args:
            return args[args.index(name) + 1]
        return default

    path = option("--file")
    text = option("--text")
    if not path or text is None:
        sys.exit("cần --file và --text")
    target = inside(root, path)
    index = _load_index_module().load_index(root)
    after = option("--after-symbol")
    lines = read_text(target).splitlines(keepends=True)
    if after:
        rows = [r for r in find_symbol(index, root, after, target)]
        if len(rows) != 1:
            sys.exit(f"cần đúng một ký hiệu tên {after} trong {path}, thấy {len(rows)}")
        at = rows[0][2]
    else:
        at = int(option("--line", "0"))
        if at <= 0 or at > len(lines):
            sys.exit(f"--line phải trong 1..{len(lines)}")
    block = text if text.endswith("\n") else text + "\n"
    new = "".join(lines[:at]) + block + "".join(lines[at:])
    return commit_edits(root, [(target, new)], caller_label(args),
                        force_requested(args))


def cmd_remove(root, args):
    def option(name, default=None):
        if name in args:
            return args[args.index(name) + 1]
        return default

    name = option("--symbol")
    if not name:
        sys.exit("cần --symbol")
    index = _load_index_module().load_index(root)
    path = inside(root, option("--file")) if option("--file") else None
    rows = find_symbol(index, root, name, path)
    if not rows:
        sys.exit(f"không thấy ký hiệu {name}")
    if len(rows) > 1 and not path:
        listing = "\n".join(f"  {os.path.relpath(p, root)}:{s}" for p, s, _e, _k, _c in rows)
        sys.exit(f"{name} có ở nhiều tệp, cần --file:\n{listing}")
    target, start, end, _kind, _container = rows[0]
    lines = read_text(target).splitlines(keepends=True)
    keep = lines[:start - 1] + lines[end:]
    # bỏ dòng trống thừa để lại quanh chỗ vừa xoá
    while keep and keep[start - 1:start - 1 + 1] and keep[start - 1].strip() == "" \
            and start - 2 >= 0 and keep[start - 2].strip() == "":
        del keep[start - 1]
    return commit_edits(root, [(target, "".join(keep))], caller_label(args),
                        force_requested(args))


# --- rename trong cả kho ------------------------------------------------------

def cmd_rename(root, args):
    names = positional(args)
    if len(names) < 2:
        sys.exit("cần TÊN_CŨ TÊN_MỚI")
    old, new = names[0], names[1]
    apply_now = "--apply" in args
    scope = root
    if "--path" in args:
        scope = inside(root, args[args.index("--path") + 1])
    module = _load_index_module()
    index = module.load_index(root)
    defs = [r for r in find_symbol(index, root, old)
            if os.path.abspath(r[0]).startswith(scope)]
    if not defs:
        sys.exit(f"không thấy khai báo nào tên {old} trong phạm vi đã chọn")
    pattern = re.compile(r"(?<![\w])" + re.escape(old) + r"(?![\w])")
    touched = {}
    for path in sorted(index):
        if not path.startswith(scope):
            continue
        try:
            text = read_text(path)
        except OSError:
            continue
        hits = [line for line in text.splitlines() if old in line and pattern.search(line)]
        if hits:
            touched[path] = (text, len(hits))
    total = sum(count for _text, count in touched.values())
    print(f"đổi tên {old} → {new}")
    for path, start, end, kind, _container in defs:
        print(f"  khai báo: {os.path.relpath(path, root)}:{start}-{end} ({kind})")
    for path, (_text, count) in sorted(touched.items()):
        print(f"  {os.path.relpath(path, root)}: {count} dòng")
    print(f"  tổng {total} dòng trong {len(touched)} tệp")
    if not apply_now:
        print("(chạy lại với --apply để ghi)")
        return 0
    edits = [(path, pattern.sub(new, text)) for path, (text, _c) in touched.items()]
    return commit_edits(root, edits, caller_label(args), force_requested(args))


# --- tệp ---------------------------------------------------------------------

def cmd_move(root, args):
    names = positional(args)
    if len(names) < 2:
        sys.exit("cần SRC ĐÍCH")
    source = inside(root, names[0])
    target = inside(root, names[1])
    if not os.path.isfile(source):
        sys.exit(f"không có tệp {names[0]}")
    if os.path.exists(target):
        sys.exit(f"đích đã tồn tại: {names[1]}")
    by = caller_label(args)
    guard_writes(root, [source, target], by, force_requested(args))
    os.makedirs(os.path.dirname(target), exist_ok=True)
    where = backup_dir()
    snapshot(root, source, where)
    os.rename(source, target)
    claims = _load_claim_module()
    claims.release(root, [source], by)
    remember_write(root, [target], by, "di chuyển tệp")
    print(f"{os.path.relpath(source, root)} → {os.path.relpath(target, root)}")
    print("nhớ sửa mọi chỗ trỏ tới đường dẫn cũ (refs)")
    return 0


def cmd_delete(root, args):
    names = positional(args)
    if not names:
        sys.exit("cần đường dẫn tệp")
    target = inside(root, names[0])
    if os.path.isdir(target):
        sys.exit("chỉ xoá tệp, không xoá thư mục")
    if not os.path.isfile(target):
        sys.exit(f"không có tệp {names[0]}")
    by = caller_label(args)
    guard_writes(root, [target], by, force_requested(args))
    where = backup_dir()
    snapshot(root, target, where)
    os.remove(target)
    _load_claim_module().release(root, [target], by)
    remember_write(root, [target], by, "xoá tệp")
    print(f"đã xoá {os.path.relpath(target, root)} (bản cũ ở {where})")
    return 0


# --- kiểm cú pháp sau khi sửa -------------------------------------------------

def parse_problems(root, paths):
    """Tập tệp mà bộ đọc cú pháp thấy chưa hiểu — dùng để so trước/sau khi sửa."""
    module = _load_index_module()
    binary = module.build()
    bad = set()
    for path in paths:
        result = subprocess.run([binary, path], capture_output=True, text=True)
        if "parse-error" in result.stderr or "grammar-mismatch" in result.stderr:
            bad.add(path)
    return bad


def verify_paths(root, paths):
    module = _load_index_module()
    binary = module.build()
    bad = 0
    for path in paths:
        result = subprocess.run([binary, path], capture_output=True, text=True)
        if "parse-error" in result.stderr or "grammar-mismatch" in result.stderr:
            print(f"  ⚠ cú pháp có chỗ chưa hiểu: {os.path.relpath(path, root)}",
                  file=sys.stderr)
            bad += 1
    if bad:
        print(f"  {bad} tệp cần xem lại", file=sys.stderr)
    return 1 if bad else 0


def cmd_parse(root, args):
    if not args:
        sys.exit("cần đường dẫn tệp")
    return verify_paths(root, [inside(root, a) for a in args])


COMMANDS = {
    "apply": cmd_apply,
    "insert": cmd_insert,
    "replace-body": cmd_replace_body,
    "remove": cmd_remove,
    "rename": cmd_rename,
    "move": cmd_move,
    "delete": cmd_delete,
    "parse": cmd_parse,
}


def main(argv):
    if len(argv) < 2 or argv[1] in ("-h", "--help"):
        print(__doc__)
        return 0
    handler = COMMANDS.get(argv[1])
    if not handler:
        print(__doc__)
        return 2
    return handler(repo_root(), argv[2:]) or 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
