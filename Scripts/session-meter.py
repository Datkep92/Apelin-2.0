#!/usr/bin/env python3
"""Do cong viec cua mot phien Apelin tu nhat ky phien.

Nguon: ~/Documents/wiki.qaq.apelin/sessions/<id>/events.jsonl
       ~/Documents/wiki.qaq.apelin/sessions/<id>/session.json

Vi sao can: chi phi thuc cua mot phien khong nam o so lenh ma o NGU CANH bi doc
lai moi luot. Moi luot model phai doc lai toan bo lich su truoc do, nen cung mot
khoi luong viec, phien nao doc it byte hon thi re hon. Lenh nay do dung cai do.

Dung:
    python3 Scripts/session-meter.py                  # phien moi nhat dang ghi
    python3 Scripts/session-meter.py --session <id>    # mot phien
    python3 Scripts/session-meter.py --all --top 10    # xep hang moi phien (~30 giay)
    python3 Scripts/session-meter.py --json            # de may doc
"""

import argparse
import collections
import datetime
import json
import os
import sys

SESSIONS = os.path.expanduser("~/Documents/wiki.qaq.apelin/sessions")
IDLE_GAP_SECONDS = 600  # nghi qua 10 phut thi khong tinh la dang lam viec


def parse_date(text):
    """'2026-12-07T01:31:26Z' -> datetime; chuoi la thi tra None."""
    if not text:
        return None
    try:
        return datetime.datetime.strptime(text, "%Y-%m-%dT%H:%M:%SZ")
    except ValueError:
        return None


def session_dirs():
    if not os.path.isdir(SESSIONS):
        return []
    out = []
    for name in os.listdir(SESSIONS):
        path = os.path.join(SESSIONS, name)
        events = os.path.join(path, "events.jsonl")
        if os.path.isdir(path) and os.path.exists(events):
            out.append(path)
    return out


def newest_session_dir():
    dirs = session_dirs()
    if not dirs:
        return None
    return max(dirs, key=lambda p: os.path.getmtime(os.path.join(p, "events.jsonl")))


def resolve(name):
    """Nhan id day du, hoac mot doan dau, hoac 'latest'/rong."""
    if not name or name in ("latest", "-"):
        return newest_session_dir()
    for path in session_dirs():
        base = os.path.basename(path)
        if base == name or base.startswith(name):
            return path
    return None


def measure(path):
    """Doc mot thu muc phien, tra ve so do da tinh."""
    events = os.path.join(path, "events.jsonl")
    meta = {}
    meta_path = os.path.join(path, "session.json")
    if os.path.exists(meta_path):
        try:
            with open(meta_path, encoding="utf-8") as fh:
                meta = json.load(fh)
        except (OSError, ValueError):
            meta = {}

    calls = collections.Counter()
    call_bytes = collections.Counter()
    call_errors = collections.Counter()
    arg_bytes = collections.Counter()
    started = {}
    turns = []
    users = []
    usage = []
    errors = []
    seq_last = 0
    first_date = last_date = None

    with open(events, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except ValueError:
                continue
            date = obj.get("date") or ""
            if date:
                first_date = first_date or date
                last_date = date
            seq_last = max(seq_last, obj.get("seq") or 0)
            event = obj.get("event") or {}

            if "userMessage" in event:
                text = event["userMessage"].get("text") or ""
                users.append((date, len(text), text.strip().splitlines()[0] if text.strip() else ""))
            if "messageStarted" in event:
                turns.append(date)
            if "toolCallStarted" in event:
                call = event["toolCallStarted"].get("_0") or {}
                name = call.get("name") or "?"
                started[call.get("id")] = name
                arg_bytes[name] += len(call.get("arguments") or "")
            if "toolCallFinished" in event:
                call = event["toolCallFinished"].get("_0") or {}
                name = call.get("name") or started.get(call.get("id")) or "?"
                calls[name] += 1
                call_bytes[name] += len(call.get("output") or "")
                if call.get("isError"):
                    call_errors[name] += 1
            if "usage" in event:
                usage.append(event["usage"])
            if "error" in event:
                message = (event["error"] or {}).get("message") or ""
                errors.append((date, message[:200]))

    # Ngu canh tung luot: input + cacheRead. Tut khi len qua 50k roi tut xuong
    # duoi 100k la mot lan nen lich su.
    contexts = []
    for u in usage:
        contexts.append((u.get("input") or 0) + (u.get("cacheRead") or 0))
    compactions = []
    for a, b in zip(contexts, contexts[1:]):
        if a > 50000 and b < a * 0.5:
            compactions.append(a)

    dates = [d for d in turns if d]
    work = 0.0
    breaks = 0
    for a, b in zip(dates, dates[1:]):
        da, db = parse_date(a), parse_date(b)
        if not da or not db:
            continue
        gap = (db - da).total_seconds()
        if gap <= IDLE_GAP_SECONDS:
            work += gap
        else:
            breaks += 1

    created = parse_date(meta.get("created"))
    started_at = created or parse_date(first_date)
    ended_at = parse_date(last_date)

    return {
        "id": os.path.basename(path),
        "title": meta.get("title"),
        "model": ((meta.get("provider") or {}).get("openAICompatible") or {}).get("model"),
        "mode": meta.get("mode"),
        "created": first_date,
        "ended": last_date,
        "span_seconds": (ended_at - started_at).total_seconds() if started_at and ended_at else 0,
        "work_seconds": work,
        "breaks": breaks,
        "messages": len(users),
        "turns": len(turns),
        "calls": sum(calls.values()),
        "errors": sum(call_errors.values()),
        "model_errors": len(errors),
        "arg_bytes": sum(arg_bytes.values()),
        "out_bytes": sum(call_bytes.values()),
        "tokens_input": sum((u.get("input") or 0) for u in usage),
        "tokens_cache": sum((u.get("cacheRead") or 0) for u in usage),
        "tokens_output": sum((u.get("output") or 0) for u in usage),
        "context_peak": max(contexts) if contexts else 0,
        "context_now": contexts[-1] if contexts else 0,
        "context_window": usage[-1].get("contextWindow") if usage else None,
        "compactions": len(compactions),
        "seq_last": seq_last,
        "by_tool": [
            {
                "name": name,
                "count": calls[name],
                "out_bytes": call_bytes[name],
                "errors": call_errors[name],
            }
            for name in sorted(calls, key=lambda n: -calls[n])
        ],
        "error_messages": errors,
        "user_messages": [
            {"date": d, "chars": n, "head": head} for d, n, head in users
        ],
        "_path": path,
    }


def human_seconds(sec):
    sec = int(sec)
    h, rem = divmod(sec, 3600)
    m, s = divmod(rem, 60)
    if h:
        return f"{h}g{m:02d}p"
    if m:
        return f"{m}p{s:02d}s"
    return f"{s}s"


def local(date_text):
    stamp = parse_date(date_text)
    if not stamp:
        return "?"
    return (stamp + datetime.timedelta(hours=7)).strftime("%d/%m %H:%M")


def human_bytes(n):
    if n >= 1e6:
        return f"{n/1e6:.1f} MB"
    if n >= 1e3:
        return f"{n/1e3:.1f} kB"
    return f"{n} B"


def show_one(m):
    print(f"Phien {m['id']}  ({m.get('model') or '?'}, che do {m.get('mode') or '?'})")
    print(f"  tu {local(m['created'])} den {local(m['ended'])}  "
          f"= {human_seconds(m['span_seconds'])} treo may, "
          f"trong do lam lien tuc {human_seconds(m['work_seconds'])}"
          + (f" (nghi dai {m['breaks']} lan)" if m["breaks"] else ""))
    print(f"  {m['messages']} tin nhan cua Sep -> {m['turns']} luot model")
    print(f"  {m['calls']} lenh, loi {m['errors']}, loi model {m['model_errors']}")
    print(f"  gui vao {human_bytes(m['arg_bytes'])}, nhan ve {human_bytes(m['out_bytes'])}")
    ctx = m["context_now"]
    peak = m["context_peak"]
    window = m["context_window"] or 0
    print(f"  token: moi {m['tokens_input']/1e6:.2f}M, doc lai ngu canh "
          f"{m['tokens_cache']/1e6:.1f}M, sinh ra {m['tokens_output']/1000:.0f}k")
    line = f"  ngu canh: dinh {peak/1000:.0f}k"
    if window and window >= peak:
        line += f" / cua so {window/1000:.0f}k"
    elif window:
        line += f" / cua so khai bao {window/1000:.0f}k (da vuot - so khai bao khong dung)"
    line += f", hien {ctx/1000:.0f}k"
    if m["compactions"]:
        line += f", tut ngu canh manh {m['compactions']} lan (nen lich su hoac chay lai)"
    print(line)
    print("  lenh dung nhieu:")
    for row in m["by_tool"][:8]:
        flag = f", loi {row['errors']}" if row["errors"] else ""
        print(f"    {row['name']:28s} {row['count']:5d}  {human_bytes(row['out_bytes'])}{flag}")


def show_table(rows, top):
    rows = sorted(rows, key=lambda r: -(r["tokens_input"] + r["tokens_cache"]))
    print(f"{'phien':10s} {'luc':12s} {'luot':>5s} {'lenh':>5s} "
          f"{'ngu canh doc lai':>16s} {'dinh':>7s} {'tut':>4s}")
    for r in rows[:top]:
        print(f"{r['id'][:8]:10s} {local(r['ended']):12s} {r['turns']:5d} {r['calls']:5d} "
              f"{(r['tokens_input']+r['tokens_cache'])/1e6:13.1f}M "
              f"{r['context_peak']/1000:6.0f}k {r['compactions']:4d}")
    total = sum(r["tokens_input"] + r["tokens_cache"] for r in rows)
    print(f"{len(rows)} phien, tong ngu canh doc lai {total/1e6:.0f}M token")


def main(argv=None):
    parser = argparse.ArgumentParser(description="Do cong viec cua mot phien Apelin")
    parser.add_argument("--session", "-s", help="id phien, doan dau cua id, hoac latest")
    parser.add_argument("--all", action="store_true", help="do moi phien roi xep hang")
    parser.add_argument("--top", type=int, default=10, help="so dong khi --all (mac dinh 10)")
    parser.add_argument("--json", action="store_true", help="in ra JSON")
    parser.add_argument("--messages", action="store_true", help="liet ke tin nhan cua Sep")
    args = parser.parse_args(argv)

    if args.all:
        dirs = session_dirs()
        if not dirs:
            print("khong tim thay phien nao trong", SESSIONS, file=sys.stderr)
            return 1
        rows = [measure(p) for p in dirs]
        if args.json:
            print(json.dumps([{k: v for k, v in r.items() if k != "_path"} for r in rows],
                             ensure_ascii=False, indent=2))
        else:
            show_table(rows, args.top)
        return 0

    path = resolve(args.session)
    if not path or not os.path.isfile(os.path.join(path, "events.jsonl")):
        print("khong thay phien:", args.session, file=sys.stderr)
        return 1
    m = measure(path)
    if args.json:
        m.pop("_path", None)
        print(json.dumps(m, ensure_ascii=False, indent=2))
        return 0
    show_one(m)
    if args.messages:
        print("  Sep nhan:")
        for msg in m["user_messages"]:
            print(f"    {local(msg['date'])}  {msg['chars']:5d} ky tu  {msg['head'][:60]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
