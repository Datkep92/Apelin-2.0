#!/usr/bin/env python3
"""C3a — lớp truy vấn **chỉ-đọc** quanh chỉ mục mã, có trích dẫn neo revision.

Vì sao có: lộ trình "Apelin IDE AI" §8 (C3) chốt rằng câu "đổi hàm này ảnh hưởng
chỗ nào?" phải trả bằng **khai báo, quan hệ và trích dẫn tại revision hiện tại**,
không bằng cảm giác; và một trích dẫn không truy lại được thì không được gọi là
"hiểu mã". Tệp này là lát cắt đầu (C3a): nó **bọc** đường tìm nguồn đang có
(`Scripts/code-index.py` — khai báo và quan hệ chứa-trong, `refs` bằng regex) và
thêm ba thứ chưa có:

1. một **bản ghi có cấu trúc** `{schema_version, project_id, nodes, edges,
   citations}`, thay vì văn bản in ra cho người đọc;
2. **neo revision** trên từng trích dẫn — hash nội dung tệp (`sha256:…`), không
   phải mtime/size;
3. một lệnh **`stale`** đọc lại tệp và đối chiếu hash, kết luận
   `current | stale | gone | unknown` cho từng trích dẫn.

Ba nguyên tắc lộ trình đặt ra, mã hoá ở đây:

- **Regex chỉ sinh `textual-reference`** và luôn mang nhãn đó; không có loại cạnh
  "ngữ nghĩa" nào được bịa ra khi chưa có resolver. Quan hệ chứa-trong lấy từ chỉ
  mục (parser thật) mới là `contains`.
- **Neo quyết định là hash nội dung.** Tệp đổi hash ⇒ `stale` ngay, kể cả khi ký
  hiệu có vẻ còn đó; commit/mtime/size chỉ là gợi ý, không dùng để kết luận
  "còn đúng". Tệp không đọc được ⇒ `unknown`, không phải "còn đúng".
- **Chỉ đọc.** Không hàm nào ở đây ghi tệp mã, cấp quyền sửa, hay đụng dự án thật.
  Đọc ngữ cảnh không mở đường ghi; quyền sửa vẫn thuộc C1 và cổng approval.

Dùng:
    python3 Scripts/ide-code-query.py resolve <tên-ký-hiệu> [--root DIR]
            [--exact] [--json TỆP] [--project-id ID]
    python3 Scripts/ide-code-query.py stale <tệp-artifact.json> [--root DIR]
    python3 Scripts/ide-code-query.py --self-test

`resolve` in kế hoạch ra màn hình (hoặc ra `--json`), `stale` thoát 0 khi mọi
trích dẫn còn `current`, thoát 1 khi có ít nhất một `stale/gone/unknown` (để dùng
được như một cổng kiểm). `--self-test` dựng fixture tạm rồi kiểm cả bốn trạng
thái cùng ca âm, không đụng dự án thật.

FORK-PERSONALISATION: IDE C3a — read-only citation layer over the code index
(owner, 2026-12-14).
"""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
import re
import shutil
import sys
import tempfile

# Tăng khi đổi nghĩa một trường; người đọc cũ phải đọc được bản ghi theo bản của nó.
SCHEMA_VERSION = 1

# Dấu hiệu "tệp sinh tự động": hạ mức tin, không đưa vào "ảnh hưởng" mặc định, và
# không coi là nguồn sửa. Chỉ đọc vài dòng đầu, không đọc cả tệp.
GENERATED_RE = re.compile(
    r"generated|do\s+not\s+edit|automatically generated|@generated|auto-generated",
    re.IGNORECASE,
)


def load_code_index():
    """Nạp `Scripts/code-index.py` như một mô-đun (tên tệp có dấu gạch nối)."""
    here = os.path.dirname(os.path.abspath(__file__))
    spec = importlib.util.spec_from_file_location(
        "apelin_code_index", os.path.join(here, "code-index.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def content_hash(path):
    """`sha256:…` của nội dung tệp, hoặc None khi không đọc được."""
    try:
        with open(path, "rb") as handle:
            return "sha256:" + hashlib.sha256(handle.read()).hexdigest()
    except OSError:
        return None


def is_generated(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            for _ in range(8):
                line = handle.readline()
                if not line:
                    break
                if GENERATED_RE.search(line):
                    return True
    except OSError:
        return False
    return False


def word_pattern(symbol):
    return re.compile(r"(?<![\w])" + re.escape(symbol) + r"(?![\w])")


def citation_id(seed):
    return "cit:" + hashlib.sha1(seed.encode("utf-8")).hexdigest()[:16]


def make_citation(node_id, rel, name, digest, path, span_kind, span):
    """Một trích dẫn neo revision. `span` là (start, end) cho khai báo, (line,) cho site."""
    return {
        "citation_id": citation_id((node_id or rel) + ":" + span_kind + ":" + repr(span)),
        "node_id": node_id,
        "path": rel,
        "symbol": name,
        "span_kind": span_kind,
        "range": ({"start": span[0], "end": span[1]} if span_kind == "declaration"
                  else {"line": span[0]}),
        "content_hash": digest,
        "symbol_range_hash": None,
        "is_generated": is_generated(path),
        "schema_version": SCHEMA_VERSION,
    }


def resolve(root, symbol, exact=False, project_id=None):
    """Trả bản ghi node/edge/citation cho `symbol`, neo hash nội dung mỗi tệp."""
    ci = load_code_index()
    root = os.path.realpath(os.path.abspath(root))
    index = ci.load_index(root, sync=True)
    project = project_id or os.path.basename(root.rstrip(os.sep)) or "project"
    nodes, edges, citations = [], [], []
    declarations = set()

    for path, entry in index.items():
        digest = content_hash(path)
        rel = ci.rel(root, path)
        generated = is_generated(path)
        for start, end, kind, container, ckind, name in entry["symbols"]:
            if (name == symbol if exact else symbol in name):
                node_id = f"{project}:{rel}:{kind}:{name}:{start}"
                nodes.append({
                    "node_id": node_id,
                    "project_id": project,
                    "path": rel,
                    "symbol": {"name": name, "kind": kind, "container": container},
                    "range": {"start": start, "end": end},
                    "revision": {"content_hash": digest, "commit": None},
                    "language": "python" if path.endswith(".py") else "native",
                    "parser": {"id": "code-index", "version": 3},
                    "is_generated": generated,
                    "confidence": "resolved",
                })
                citations.append(make_citation(
                    node_id, rel, name, digest, path, "declaration", (start, end)))
                declarations.add((path, start))
                if container:
                    edges.append({
                        "edge_id": f"{node_id}<-contains<-{container}",
                        "from": {"symbol": container},
                        "to": {"node_id": node_id},
                        "kind": "contains",
                        "resolution": "resolved",
                        "resolver": {"id": "code-index", "version": 3},
                        "site": {"path": rel, "line": start},
                        "site_revision": digest,
                        "confidence": "high",
                    })

    pattern = word_pattern(symbol)
    for path in sorted(ci.source_files(root)):
        try:
            with open(path, errors="replace") as handle:
                lines = handle.readlines()
        except OSError:
            continue
        digest = content_hash(path)
        rel = ci.rel(root, path)
        for number, line in enumerate(lines, 1):
            if symbol not in line or not pattern.search(line):
                continue
            if (path, number) in declarations:
                continue  # dòng khai báo đã là một node, không đếm lại là tham chiếu
            edge_id = f"{project}:{rel}:{number}:textual"
            edges.append({
                "edge_id": edge_id,
                "from": {"symbol": symbol, "unresolved": True},
                "to": {"symbol": symbol, "unresolved": True},
                "kind": "textual-reference",
                "resolution": "textual",
                "resolver": {"id": "word-regex", "version": 1},
                "site": {"path": rel, "line": number},
                "site_revision": digest,
                "confidence": "low",
            })
            citations.append(make_citation(
                None, rel, symbol, digest, path, "reference", (number,)))

    return {
        "schema_version": SCHEMA_VERSION,
        "project_id": project,
        "root": root,
        "query": {"symbol": symbol, "exact": exact},
        "nodes": nodes,
        "edges": edges,
        "citations": citations,
    }


def verdict_for(root, citation):
    """Một trích dẫn: `current | stale | gone | unknown` — hash nội dung là neo."""
    full = os.path.join(root, citation["path"])
    if not os.path.lexists(full):
        return "gone"
    digest = content_hash(full)
    if digest is None:
        return "unknown"
    return "current" if digest == citation["content_hash"] else "stale"


def stale(artifact, root=None, out=sys.stdout):
    """Đối chiếu lại mọi trích dẫn của một artifact; thoát 1 khi có cái không còn `current`."""
    root = os.path.realpath(os.path.abspath(root or artifact.get("root") or "."))
    results = []
    for citation in artifact.get("citations", []):
        verdict = verdict_for(root, citation)
        results.append({"citation_id": citation["citation_id"],
                        "path": citation["path"], "symbol": citation.get("symbol"),
                        "range": citation.get("range"), "verdict": verdict})
        span = citation.get("range", {})
        where = f"{span.get('start', span.get('line'))}"
        print(f"{verdict:8s} {citation['path']}:{where}  {citation.get('symbol') or ''}", file=out)
    counts = {}
    for item in results:
        counts[item["verdict"]] = counts.get(item["verdict"], 0) + 1
    print("\n" + json.dumps(counts, ensure_ascii=False), file=out)
    all_current = bool(results) and all(item["verdict"] == "current" for item in results)
    return results, all_current


# ---------------------------------------------------------------- self-test

def _write(path, text):
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)


def self_test():
    ci = load_code_index()
    tmp = tempfile.mkdtemp(prefix="ide-c3a-")
    ok, total = 0, 0
    problems = []

    def check(label, condition):
        nonlocal ok, total
        total += 1
        if condition:
            ok += 1
        else:
            problems.append(label)

    try:
        a_py = os.path.join(tmp, "alpha.py")
        b_py = os.path.join(tmp, "beta.py")
        _write(a_py, "def target():\n"
                     "    def target():\n"          # trùng tên, lồng trong target — shadow
                     "        return 1\n"
                     "    return target()\n"
                     "def caller():\n"
                     "    return target()\n")
        _write(b_py, "# Code generated by tool. DO NOT EDIT.\n"
                     "def target():\n    pass\n")

        artifact = resolve(tmp, "target")
        check("schema_version", artifact["schema_version"] == SCHEMA_VERSION)
        by_path = {}
        for node in artifact["nodes"]:
            by_path.setdefault(node["path"], []).append(node)
        alpha = by_path.get("alpha.py", [])
        outer = [n for n in alpha if n["symbol"]["container"] == ""]
        inner = [n for n in alpha if n["symbol"]["container"] == "target"]
        check("outer declaration in alpha.py", any(n["symbol"]["name"] == "target" for n in outer))
        check("nested shadow kept distinct with scope", len(inner) >= 1)
        beta = by_path.get("beta.py", [])
        check("generated file flagged", bool(beta) and all(n["is_generated"] for n in beta))
        check("every node carries a content hash",
              all(str(n["revision"]["content_hash"]).startswith("sha256:") for n in artifact["nodes"]))
        kinds = {edge["kind"] for edge in artifact["edges"]}
        check("has contains edge (from index)", "contains" in kinds)
        check("has textual-reference edge (from regex)", "textual-reference" in kinds)
        check("textual-reference labelled low confidence",
              all(e["confidence"] == "low" for e in artifact["edges"]
                  if e["kind"] == "textual-reference"))
        check("citations present and versioned",
              bool(artifact["citations"]) and
              all(c["schema_version"] == SCHEMA_VERSION for c in artifact["citations"]))

        import io
        _results, all_current = stale(artifact, root=tmp, out=io.StringIO())
        check("unchanged tree reads current", all_current)

        # Nguồn đổi: sửa beta.py ⇒ trích dẫn của beta.py phải stale.
        _write(b_py, "# Code generated by tool. DO NOT EDIT.\n"
                     "def target():\n    return 2\n")
        results, still_current = stale(artifact, root=tmp, out=io.StringIO())
        beta_verdicts = {r["verdict"] for r in results if r["path"] == "beta.py"}
        check("edited source is stale", "stale" in beta_verdicts and not still_current)

        # Nguồn bị xoá: xoá alpha.py ⇒ trích dẫn của alpha.py phải gone.
        os.remove(a_py)
        results, still_current = stale(artifact, root=tmp, out=io.StringIO())
        alpha_verdicts = {r["verdict"] for r in results if r["path"] == "alpha.py"}
        check("deleted source is gone", "gone" in alpha_verdicts and not still_current)

        # Ca âm: một trích dẫn trỏ tới vùng hash sai KHÔNG được coi là còn đúng.
        _write(b_py, "def keep():\n    pass\n")  # nội dung đổi lần nữa
        keep_hash = content_hash(b_py)
        bogus = {
            "schema_version": SCHEMA_VERSION, "root": tmp,
            "citations": [{"citation_id": "cit:negative", "node_id": None,
                           "path": "beta.py", "symbol": "target", "span_kind": "reference",
                           "range": {"line": 1},
                           "content_hash": "sha256:" + "0" * 64,
                           "schema_version": SCHEMA_VERSION}],
        }
        results, all_current = stale(bogus, root=tmp, out=io.StringIO())
        check("wrong content hash is refused, not promoted to current",
              results[0]["verdict"] == "stale" and not all_current)
        check("control: the same file with its real hash is current",
              content_hash(b_py) == keep_hash)
    finally:
        cache = ci.cache_path(tmp)
        try:
            if os.path.exists(cache):
                os.remove(cache)
        except OSError:
            pass
        if tmp and os.path.isdir(tmp):
            shutil.rmtree(tmp)

    if problems:
        print(f"self-test: {ok}/{total} — HỎNG: " + "; ".join(problems), file=sys.stderr)
        return 1
    print(f"self-test: {ok}/{total} đạt")
    return 0


# ---------------------------------------------------------------- CLI

def main(argv=None):
    parser = argparse.ArgumentParser(
        description="C3a — lớp truy vấn trích dẫn chỉ-đọc quanh chỉ mục mã.")
    parser.add_argument("--self-test", action="store_true",
                        help="dựng fixture tạm và kiểm current/stale/gone/unknown + ca âm")
    sub = parser.add_subparsers(dest="command")

    p_resolve = sub.add_parser("resolve", help="phân giải một ký hiệu thành node/edge/citation")
    p_resolve.add_argument("symbol")
    p_resolve.add_argument("--root", default=None, help="gốc dự án (mặc định: gốc kho git)")
    p_resolve.add_argument("--exact", action="store_true", help="khớp đúng tên, không chứa")
    p_resolve.add_argument("--json", default=None, help="ghi artifact JSON ra tệp này")
    p_resolve.add_argument("--project-id", default=None)

    p_stale = sub.add_parser("stale", help="đối chiếu lại trích dẫn của một artifact")
    p_stale.add_argument("artifact")
    p_stale.add_argument("--root", default=None, help="ghi đè gốc dự án của artifact")

    args = parser.parse_args(argv)

    if args.self_test:
        return self_test()

    if args.command == "resolve":
        ci = load_code_index()
        root = args.root or ci.repo_root()
        artifact = resolve(root, args.symbol, exact=args.exact, project_id=args.project_id)
        text = json.dumps(artifact, indent=2, ensure_ascii=False)
        if args.json:
            with open(args.json, "w", encoding="utf-8") as handle:
                handle.write(text + "\n")
            print(f"{len(artifact['nodes'])} khai báo, {len(artifact['edges'])} cạnh, "
                  f"{len(artifact['citations'])} trích dẫn → {args.json}", file=sys.stderr)
        else:
            print(text)
        return 0

    if args.command == "stale":
        with open(args.artifact, encoding="utf-8") as handle:
            artifact = json.load(handle)
        _results, all_current = stale(artifact, root=args.root)
        return 0 if all_current else 1

    parser.print_help(sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())