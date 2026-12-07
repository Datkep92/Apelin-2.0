#!/usr/bin/env python3
"""Chạy lệnh và truyền tệp trên máy tính đã nối với Apelin, từ dòng lệnh trên
điện thoại — để agent dùng được kênh Máy tính mà không cần mở màn hình app.

Cùng giao thức với app và với `Documents/Computers/ApelinCompanion.ps1`
(xem `Documents/Computers/PROTOCOL.md`).

  python3 Scripts/computer.py discover
  python3 Scripts/computer.py pair --host 192.168.1.20 --code 123456
  python3 Scripts/computer.py run "dir C:\\" 
  python3 Scripts/computer.py ls ""            # thư mục chia sẻ
  python3 Scripts/computer.py get notes.txt /tmp/notes.txt
  python3 Scripts/computer.py put /tmp/x.txt docs/x.txt
  python3 Scripts/computer.py info
  python3 Scripts/computer.py forget

Địa chỉ và token đã ghép đôi nằm ở `~/Documents/.apelin-computer.json`,
chỉ máy này đọc được (quyền 0600). `--host` hoặc `--token` ghi đè tạm.
"""

import argparse
import base64
import json
import os
import socket
import struct
import sys
import time
import uuid

DISCOVERY_PORT = 47779
CHANNEL_PORT = 47778
MAX_FRAME = 16 * 1024 * 1024
STATE = os.path.expanduser("~/Documents/.apelin-computer.json")


# ---------- khung tin ----------

def send(sock, obj):
    body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
    if len(body) > MAX_FRAME:
        raise SystemExit("khung quá lớn")
    sock.sendall(struct.pack(">I", len(body)) + body)


def receive(sock):
    head = b""
    while len(head) < 4:
        piece = sock.recv(4 - len(head))
        if not piece:
            raise SystemExit("máy tính đóng kết nối")
        head += piece
    size = struct.unpack(">I", head)[0]
    if size == 0 or size > MAX_FRAME:
        raise SystemExit("khung hỏng")
    body = b""
    while len(body) < size:
        piece = sock.recv(size - len(body))
        if not piece:
            raise SystemExit("máy tính đóng kết nối")
        body += piece
    try:
        return json.loads(body.decode("utf-8"))
    except Exception:
        raise SystemExit("máy tính gửi dữ liệu không đọc được")


# ---------- trạng thái đã ghép đôi ----------

def load_state():
    try:
        with open(STATE, encoding="utf-8") as handle:
            return json.load(handle)
    except (OSError, ValueError):
        return {}


def save_state(state):
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    temporary = STATE + ".tmp"
    with open(temporary, "w", encoding="utf-8") as handle:
        json.dump(state, handle, ensure_ascii=False)
    os.chmod(temporary, 0o600)
    os.replace(temporary, STATE)


# ---------- dò máy ----------

def discover(seconds=6.0):
    probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    probe.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        probe.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
    except OSError:
        pass
    probe.bind(("0.0.0.0", DISCOVERY_PORT))
    probe.settimeout(0.5)
    found = {}
    deadline = time.time() + seconds
    while time.time() < deadline:
        try:
            data, origin = probe.recvfrom(4096)
        except socket.timeout:
            continue
        try:
            packet = json.loads(data.decode("utf-8"))
        except ValueError:
            continue
        if packet.get("apelin") != "computer":
            continue
        found[packet.get("id") or origin[0]] = {
            "id": packet.get("id"),
            "name": packet.get("name") or origin[0],
            "port": packet.get("port") or CHANNEL_PORT,
            "host": origin[0],
        }
    probe.close()
    return list(found.values())


# ---------- kết nối ----------

class Computer:
    def __init__(self, host, port=CHANNEL_PORT, timeout=30):
        self.sock = socket.create_connection((host, port), timeout=timeout)
        self.sock.settimeout(None)

    def close(self):
        try:
            self.sock.close()
        except OSError:
            pass

    def hello_code(self, code):
        send(self.sock, {"t": "hello", "v": 1, "code": code})
        return receive(self.sock)

    def hello_token(self, token):
        send(self.sock, {"t": "hello", "v": 1, "token": token})
        return receive(self.sock)

    def request(self, op, on_output=None, **fields):
        ident = str(uuid.uuid4())
        frame = {"t": "req", "id": ident, "op": op}
        frame.update(fields)
        send(self.sock, frame)
        while True:
            answer = receive(self.sock)
            kind = answer.get("t")
            if answer.get("id") != ident:
                if kind == "push":
                    on_output and on_output(f"[máy tính] {json.dumps(answer, ensure_ascii=False)[:300]}\n")
                continue
            if kind == "out":
                on_output and on_output(answer.get("text") or "")
                continue
            if kind == "res":
                return answer
            if kind == "chunk":
                self.pending_chunk = answer.get("data") or ""
                continue


# ---------- lệnh ----------

def address(args, state):
    host = args.host or state.get("host")
    port = args.port or state.get("port") or CHANNEL_PORT
    if not host:
        raise SystemExit("chưa biết máy tính nào: chạy `pair` hoặc cho --host")
    return host, port


def connect(args, state):
    host, port = address(args, state)
    computer = Computer(host, port)
    token = args.token or state.get("token")
    if not token:
        raise SystemExit("chưa ghép đôi: chạy `pair --code <mã 6 số>` trước")
    answer = computer.hello_token(token)
    if not answer.get("ok"):
        raise SystemExit(f"máy tính từ chối: {answer.get('error') or 'token không đúng'}")
    return computer, answer


def main():
    parser = argparse.ArgumentParser(description="Dùng kênh Máy tính của Apelin từ dòng lệnh")
    parser.add_argument("--host", help="địa chỉ máy tính (mặc định: máy đã ghép đôi)")
    parser.add_argument("--port", type=int, help="cổng kênh tin (mặc định 47778)")
    parser.add_argument("--token", help="token đã ghép đôi (mặc định: token đã lưu)")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("discover", help="nghe quảng bá để tìm máy tính")
    pair = sub.add_parser("pair", help="ghép đôi bằng mã 6 số")
    pair.add_argument("--code", required=True)
    run = sub.add_parser("run", help="chạy lệnh trên máy tính")
    run.add_argument("cmd")
    run.add_argument("--timeout", type=int, default=600)
    run.add_argument("--cwd")
    job = sub.add_parser("job", help="chạy việc dài trên máy tính")
    job.add_argument("cmd")
    job.add_argument("--timeout", type=int, default=86400)
    ls = sub.add_parser("ls", help="liệt kê thư mục chia sẻ")
    ls.add_argument("path", nargs="?", default="")
    get = sub.add_parser("get", help="tải một tệp từ máy tính")
    get.add_argument("path")
    get.add_argument("local")
    put = sub.add_parser("put", help="gửi một tệp sang máy tính")
    put.add_argument("local")
    put.add_argument("path")
    sub.add_parser("info", help="hỏi máy tính đang nối")
    sub.add_parser("forget", help="quên máy đã ghép đôi")
    args = parser.parse_args()

    state = load_state()

    if args.command == "discover":
        found = discover()
        if not found:
            print("không thấy máy tính nào đang quảng bá")
        for item in found:
            print(f"{item['name']}  {item['host']}:{item['port']}  id={item['id']}")
        return

    if args.command == "forget":
        if os.path.exists(STATE):
            os.remove(STATE)
        print("đã quên máy tính đã ghép đôi")
        return

    if args.command == "pair":
        host, port = address(args, state)
        computer = Computer(host, port)
        answer = computer.hello_code(args.code)
        if not answer.get("ok"):
            raise SystemExit(f"ghép đôi hỏng: {answer.get('error') or 'mã sai'}")
        state = {
            "host": host,
            "port": port,
            "token": answer.get("token"),
            "name": answer.get("name"),
            "id": answer.get("id"),
        }
        save_state(state)
        print(f"đã ghép đôi với {state['name']} ({host}:{port})")
        return

    computer, info = connect(args, state)

    if args.command == "info":
        print(f"{info.get('name')}  {state.get('host')}:{state.get('port')}  id={info.get('id')}")
        answer = computer.request("exec", cmd="ver" if os.name == "nt" else "uname -a", timeout=30,
                                  on_output=lambda text: print(text, end=""))
        print(f"mã thoát: {answer.get('code')}")
        return

    if args.command in ("run", "job"):
        answer = computer.request("exec" if args.command == "run" else "job",
                                  cmd=args.cmd, timeout=args.timeout,
                                  cwd=args.cwd or "",
                                  on_output=lambda text: (print(text, end=""), sys.stdout.flush()))
        if not answer.get("ok"):
            raise SystemExit(f"máy tính báo lỗi: {answer.get('error')}")
        print(f"\n[mã thoát {answer.get('code')}]")
        return

    if args.command == "ls":
        answer = computer.request("list", path=args.path)
        if not answer.get("ok"):
            raise SystemExit(f"máy tính báo lỗi: {answer.get('error')}")
        for entry in answer.get("entries") or []:
            mark = "DIR " if entry.get("dir") else "    "
            print(f"{mark}{entry.get('size', 0):>10}  {entry.get('modified', '')}  {entry.get('name')}")
        return

    if args.command == "get":
        ident = str(uuid.uuid4())
        send(computer.sock, {"t": "req", "id": ident, "op": "get", "path": args.path})
        chunks = []
        while True:
            frame = receive(computer.sock)
            if frame.get("id") != ident:
                continue
            kind = frame.get("t")
            if kind == "chunk":
                chunks.append(base64.b64decode(frame.get("data") or ""))
            elif kind == "eof":
                break
            elif kind == "res" and not frame.get("ok"):
                raise SystemExit(f"máy tính báo lỗi: {frame.get('error')}")
        data = b"".join(chunks)
        with open(args.local, "wb") as handle:
            handle.write(data)
        print(f"đã tải {args.path} → {args.local} ({len(data)} byte)")
        return

    if args.command == "put":
        with open(args.local, "rb") as handle:
            data = handle.read()
        ident = str(uuid.uuid4())
        send(computer.sock, {"t": "req", "id": ident, "op": "put", "path": args.path, "size": len(data)})
        for start in range(0, len(data), 128 * 1024):
            piece = data[start:start + 128 * 1024]
            send(computer.sock, {"t": "chunk", "id": ident, "data": base64.b64encode(piece).decode()})
        send(computer.sock, {"t": "eof", "id": ident})
        while True:
            answer = receive(computer.sock)
            if answer.get("id") != ident:
                continue
            if answer.get("t") != "res":
                continue
            if not answer.get("ok"):
                raise SystemExit(f"máy tính báo lỗi: {answer.get('error')}")
            print(f"đã gửi {args.local} → {args.path} ({answer.get('bytes')} byte)")
            return


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(130)
