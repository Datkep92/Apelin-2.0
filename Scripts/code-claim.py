#!/usr/bin/env python3
"""Sổ giữ tệp dùng chung: phiên nào đang sửa tệp nào, để hai phiên cùng làm trong
một dự án không ghi đè lên nhau.

Vì sao có: khi Sếp mở nhiều phiên cùng lúc (phiên chính + phiên con), các phiên
đều sửa trong CÙNG một thư mục dự án. Hai phiên cùng đọc một tệp rồi cùng ghi thì
bản ghi sau xoá mất việc của bản ghi trước, và không ai báo. Sổ này là chỗ duy
nhất để biết "tệp ấy đang có người làm" — nó nằm ngoài kho, ở
`~/Documents/.apelin-tools/`, nên mọi phiên của dự án đọc chung.

Dùng:
    python3 Scripts/code-claim.py claim <tệp>... --by TÊN [--note "..."] [--ttl PHÚT]
    python3 Scripts/code-claim.py release (<tệp>...|--all) --by TÊN
    python3 Scripts/code-claim.py list [--free]
    python3 Scripts/code-claim.py check <tệp>... --by TÊN
    python3 Scripts/code-claim.py sweep [--older PHÚT]
    python3 Scripts/code-claim.py journal [-n SỐ]

`--by` là nhãn của phiên, tự đặt và dùng lại trong lượt làm việc, ví dụ
`phien-chinh` hay `chat-composer-fix`. Mỗi quyền giữ mang sẵn hạn của nó (mặc định
45 phút, `--ttl` để đổi; `--ttl 0` là không hết hạn) nên phiên chết giữa chừng
không chặn người khác mãi; `sweep --older PHÚT` để dọn tay những quyền cũ hơn.

Bộ sửa mã (`Scripts/code-edit.py`) tự hỏi sổ này trước khi ghi: tệp đang bị phiên
khác giữ, hoặc vừa được phiên khác ghi trong 10 phút, thì nó từ chối — trừ khi
`--force`; sau khi ghi thì tự giữ tệp và ghi một dòng vào sổ nhật ký.
"""

import json
import os
import sys
import time
import unicodedata

TOOLS_DIR = os.path.expanduser("~/Documents/.apelin-tools")
DEFAULT_TTL_MINUTES = 45
VALUE_FLAGS = ("--by", "--note", "--ttl", "--older", "-n")


def norm(path: str) -> str:
    return unicodedata.normalize("NFC", path)


def load_index_module():
    """Nạp Scripts/code-index.py để dùng chung danh sách tệp mã nguồn."""
    import importlib.util
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "code-index.py")
    spec = importlib.util.spec_from_file_location("code_index", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def repo_root() -> str:
    here = os.path.dirname(os.path.abspath(__file__))
    return norm(os.path.realpath(os.path.dirname(here)))


def inside(root: str, path: str) -> str:
    full = norm(os.path.realpath(os.path.abspath(path)))
    if full != root and not full.startswith(root + os.sep):
        sys.exit(f"ngoài kho, từ chối: {path}")
    return full


def positional(args):
    """Đối số không phải cờ (bỏ cả giá trị đi kèm cờ)."""
    out, skip = [], False
    for item in args:
        if skip:
            skip = False
            continue
        if item in VALUE_FLAGS:
            skip = True
            continue
        if item.startswith("--"):
            continue
        out.append(item)
    return out


def _suffix(root: str) -> str:
    import hashlib
    return hashlib.sha1(root.encode()).hexdigest()[:12]


def registry_path(root: str) -> str:
    return os.path.join(TOOLS_DIR, f"claims-{_suffix(root)}.json")


def journal_path(root: str) -> str:
    return os.path.join(TOOLS_DIR, f"journal-{_suffix(root)}.jsonl")


def _load(path: str) -> dict:
    if not os.path.exists(path):
        return {"claims": {}}
    try:
        with open(path) as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return {"claims": {}}
    if not isinstance(data, dict) or "claims" not in data:
        return {"claims": {}}
    return data


def _save(path: str, data: dict) -> None:
    os.makedirs(TOOLS_DIR, exist_ok=True)
    with open(path, "w") as handle:
        json.dump(data, handle)


def is_expired(entry: dict, now: float) -> bool:
    """Quyền giữ mang sẵn hạn của nó (`expires`); không có hạn nghĩa là không hết."""
    expires = entry.get("expires")
    return expires is not None and now > expires


def live_claims(root: str):
    """Các quyền còn hiệu lực: {đường dẫn tuyệt đối: {by, at, expires, note}}."""
    now = time.time()
    data = _load(registry_path(root))
    return {path: entry for path, entry in data["claims"].items()
            if not is_expired(entry, now)}


def holder_other(root: str, path: str, by: str):
    """Người đang giữ tệp, nếu không phải là `by`."""
    entry = live_claims(root).get(norm(path))
    if entry and entry.get("by") != by:
        return entry
    return None


def claim(root: str, paths, by: str, note: str = "", ttl_minutes: float = DEFAULT_TTL_MINUTES,
          force: bool = False):
    """Giữ các tệp. Trả về danh sách chỗ bị người khác giữ (rỗng là giữ được hết)."""
    now = time.time()
    data = _load(registry_path(root))
    blocked = []
    for path in paths:
        entry = data["claims"].get(path)
        if entry and entry.get("by") != by and not is_expired(entry, now) and not force:
            blocked.append((path, entry))
    if blocked:
        return blocked
    expires = None if ttl_minutes <= 0 else now + ttl_minutes * 60
    for path in paths:
        data["claims"][path] = {"by": by, "at": now, "expires": expires, "note": note}
    data["claims"] = {p: e for p, e in data["claims"].items() if not is_expired(e, now)}
    _save(registry_path(root), data)
    return []


def release(root: str, paths, by: str, force: bool = False):
    data = _load(registry_path(root))
    freed, refused = [], []
    for path in paths:
        entry = data["claims"].get(path)
        if not entry:
            continue
        if entry.get("by") != by and not force:
            refused.append((path, entry))
            continue
        del data["claims"][path]
        freed.append(path)
    _save(registry_path(root), data)
    return freed, refused


def record_write(root: str, by: str, paths, summary: str = "") -> None:
    """Ghi một dòng vào sổ nhật ký: ai vừa ghi tệp nào, lúc nào."""
    os.makedirs(TOOLS_DIR, exist_ok=True)
    line = {
        "at": time.time(),
        "by": by,
        "files": [os.path.relpath(p, root) for p in paths],
        "summary": summary,
    }
    with open(journal_path(root), "a") as handle:
        handle.write(json.dumps(line) + "\n")


def read_journal(root: str, count: int = 20):
    path = journal_path(root)
    if not os.path.exists(path):
        return []
    with open(path) as handle:
        lines = handle.readlines()[-count:]
    rows = []
    for line in lines:
        try:
            rows.append(json.loads(line))
        except ValueError:
            continue
    return rows


def recent_other_writer(root: str, path: str, by: str, minutes: float = 10):
    """Dòng nhật ký gần nhất mà một phiên KHÁC vừa ghi vào tệp này, nếu còn mới."""
    rel = os.path.relpath(path, root)
    now = time.time()
    for row in reversed(read_journal(root, 200)):
        if now - row.get("at", 0) > minutes * 60:
            break
        if row.get("by") != by and rel in row.get("files", []):
            return row
    return None


# --- lệnh ---------------------------------------------------------------------

def _option(args, name, default=None):
    if name in args:
        return args[args.index(name) + 1]
    return default


def _paths(root, args):
    return [inside(root, a) for a in positional(args)]


def _age(at: float) -> str:
    minutes = int((time.time() - at) / 60)
    if minutes < 1:
        return "vừa xong"
    if minutes < 60:
        return f"{minutes} phút"
    return f"{minutes // 60} giờ {minutes % 60} phút"


def cmd_claim(root, args):
    by = _option(args, "--by")
    if not by:
        sys.exit("cần --by TÊN (nhãn phiên, ví dụ --by phien-chinh)")
    ttl = float(_option(args, "--ttl", DEFAULT_TTL_MINUTES))
    note = _option(args, "--note", "")
    paths = _paths(root, args)
    if not paths:
        sys.exit("cần ít nhất một tệp")
    blocked = claim(root, paths, by, note, ttl, force="--force" in args)
    if blocked:
        print("có tệp đang bị phiên khác giữ, không giữ được:", file=sys.stderr)
        for path, entry in blocked:
            print(f"  {os.path.relpath(path, root)} — {entry['by']} ({_age(entry['at'])})",
                  file=sys.stderr)
        return 1
    for path in paths:
        print(f"đã giữ {os.path.relpath(path, root)} ({by})")
    return 0


def cmd_release(root, args):
    by = _option(args, "--by")
    if not by:
        sys.exit("cần --by TÊN")
    if "--all" in args:
        paths = list(_load(registry_path(root))["claims"].keys())
    else:
        paths = _paths(root, args)
    freed, refused = release(root, paths, by, force="--force" in args)
    for path in freed:
        print(f"đã nhả {os.path.relpath(path, root)}")
    for path, entry in refused:
        print(f"không nhả được {os.path.relpath(path, root)} — của {entry['by']}",
              file=sys.stderr)
    if not freed and not refused:
        print("không có gì để nhả")
    return 1 if refused else 0


def cmd_list(root, args):
    live = live_claims(root)
    if "--free" in args:
        module = load_index_module()
        for path in sorted(module.source_files(root)):
            if path not in live:
                print(os.path.relpath(path, root))
        return 0
    if not live:
        print("không ai đang giữ tệp nào")
        return 0
    for path, entry in sorted(live.items()):
        note = f" — {entry['note']}" if entry.get("note") else ""
        print(f"{os.path.relpath(path, root)} — {entry['by']} ({_age(entry['at'])}){note}")
    return 0


def cmd_check(root, args):
    by = _option(args, "--by", "?")
    busy = []
    for path in _paths(root, args):
        entry = holder_other(root, path, by)
        if entry:
            busy.append((path, entry))
        else:
            recent = recent_other_writer(root, path, by)
            if recent:
                busy.append((path, recent))
    for path, entry in busy:
        print(f"đang bận: {os.path.relpath(path, root)} — {entry['by']} ({_age(entry['at'])})")
    return 1 if busy else 0


def cmd_sweep(root, args):
    """Bỏ quyền đã hết hạn; `--older PHÚT` bỏ thêm cả quyền cũ hơn số phút đó."""
    older = _option(args, "--older")
    path = registry_path(root)
    data = _load(path)
    now = time.time()
    kept, dropped = {}, []
    for file_path, entry in data["claims"].items():
        too_old = older is not None and now - entry.get("at", 0) > float(older) * 60
        # Tệp đã bị xoá hay đổi tên thì quyền giữ không còn nghĩa gì.
        gone = not os.path.exists(file_path)
        if gone or is_expired(entry, now) or too_old:
            dropped.append((file_path, entry))
        else:
            kept[file_path] = entry
    data["claims"] = kept
    _save(path, data)
    for file_path, entry in dropped:
        print(f"bỏ quyền: {os.path.relpath(file_path, root)} — {entry['by']} ({_age(entry['at'])})")
    if not dropped:
        print("không có quyền nào cần bỏ")
    return 0


def cmd_journal(root, args):
    count = int(_option(args, "-n", "20"))
    rows = read_journal(root, count)
    if not rows:
        print("chưa ghi nhận lần sửa nào")
        return 0
    for row in rows:
        files = ", ".join(row.get("files", []))
        summary = f" — {row['summary']}" if row.get("summary") else ""
        print(f"{_age(row['at'])} trước: {row.get('by', '?')} sửa {files}{summary}")
    return 0


COMMANDS = {
    "claim": cmd_claim,
    "release": cmd_release,
    "list": cmd_list,
    "check": cmd_check,
    "sweep": cmd_sweep,
    "journal": cmd_journal,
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
