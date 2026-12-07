#!/usr/bin/env python3
"""Trợ thủ Máy tính giả lập, chạy ngay trên iPhone để thử tính năng Máy tính
khi không có máy Windows. Bám đúng Documents/Computers/PROTOCOL.md.

Chạy: python3 Scripts/companion-mock.py [--code 123456]
Rồi trong app: Cài đặt -> Máy tính, chọn máy "iPhone (giả lập)", nhập mã.
"""

import argparse
import base64
import json
import os
import secrets
import shutil
import socket
import struct
import subprocess
import threading
import time
import uuid
from datetime import datetime, timezone

DISCOVERY_PORT = 47779
CHANNEL_PORT = 47778
MAX_FRAME = 16 * 1024 * 1024

MACHINE_ID = "mock-iphone-companion"
MACHINE_NAME = "iPhone (giả lập)"


def now_iso():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def log(line):
    print(f"[{time.strftime('%H:%M:%S')}] {line}", flush=True)


class Companion:
    def __init__(self, code, share, task=None, task_project=None, task_delay=3.0, token=None):
        self.code = code
        self.share = share
        self.token = token
        self.wrong = 0
        self.task = task
        self.task_project = task_project
        self.task_delay = task_delay
        self.task_sent = False
        os.makedirs(self.share, exist_ok=True)

    # ---------- khung tin ----------

    @staticmethod
    def send(sock, obj):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        if len(body) > MAX_FRAME:
            return
        sock.sendall(struct.pack(">I", len(body)) + body)

    @staticmethod
    def frames(sock):
        buf = b""
        while True:
            data = sock.recv(1 << 16)
            if not data:
                return
            buf += data
            while len(buf) >= 4:
                length = struct.unpack(">I", buf[:4])[0]
                if length == 0 or length > MAX_FRAME:
                    return
                if len(buf) < 4 + length:
                    break
                body = buf[4:4 + length]
                buf = buf[4 + length:]
                try:
                    yield json.loads(body.decode("utf-8"))
                except Exception:
                    continue

    # ---------- đường dẫn trong thư mục chia sẻ ----------

    def safe(self, path):
        path = (path or "").replace("\\", "/").lstrip("/")
        full = os.path.realpath(os.path.join(self.share, path))
        root = os.path.realpath(self.share)
        if full != root and not full.startswith(root + os.sep):
            raise ValueError("ngoài thư mục chia sẻ")
        return full

    # ---------- một kết nối ----------

    def serve(self, sock, address):
        log(f"kết nối từ {address}")
        puts = {}
        try:
            for frame in self.frames(sock):
                kind = frame.get("t")
                if kind == "hello":
                    if self.handle_hello(sock, frame):
                        self.maybe_send_task(sock)
                elif kind == "ping":
                    self.send(sock, {"t": "pong"})
                elif kind == "req":
                    self.handle_request(sock, frame, puts)
                elif kind == "chunk":
                    fid = frame.get("id")
                    if fid in puts:
                        puts[fid]["data"].extend(base64.b64decode(frame.get("data") or ""))
                elif kind == "eof":
                    fid = frame.get("id")
                    if fid in puts:
                        pending = puts.pop(fid)
                        self.finish_put(sock, fid, pending["path"], bytes(pending["data"]))
                elif kind == "res":
                    log(f"điện thoại trả lời {frame.get('id')}: {str(frame)[:120]}")
                elif kind == "cancel":
                    log(f"điện thoại huỷ {frame.get('id')}")
        except Exception as error:  # noqa: BLE001 - giữ trợ thủ sống
            log(f"lỗi kết nối {address}: {error}")
        finally:
            try:
                sock.close()
            except OSError:
                pass
            log(f"đóng kết nối {address}")

    def handle_hello(self, sock, frame):
        log(f"hello nhận được: {json.dumps(frame, ensure_ascii=False)[:200]}")
        code = frame.get("code")
        token = frame.get("token")
        if code is not None:
            if str(code) == self.code:
                self.token = secrets.token_hex(32)
                self.wrong = 0
                log("ghép đôi bằng mã: đúng")
                self.send(sock, {"t": "hello", "ok": True, "token": self.token,
                                 "name": MACHINE_NAME, "id": MACHINE_ID})
                return True
            else:
                self.wrong += 1
                log(f"ghép đôi sai mã (lần {self.wrong})")
                self.send(sock, {"t": "hello", "ok": False, "error": "mã ghép đôi sai"})
                return False
        elif token is not None:
            if self.token and token == self.token:
                log("nối lại bằng token: đúng")
                self.send(sock, {"t": "hello", "ok": True, "token": self.token,
                                 "name": MACHINE_NAME, "id": MACHINE_ID})
                return True
            else:
                log("nối lại bằng token: sai")
                self.send(sock, {"t": "hello", "ok": False, "error": "token không đúng"})
                return False
        else:
            self.send(sock, {"t": "hello", "ok": False, "error": "thiếu mã hoặc token"})
            return False

    # ---------- nhờ điện thoại làm việc (Mức 2) ----------

    def maybe_send_task(self, sock):
        """Gửi một khung `push` op `task` sau khi ghép đôi, đúng như cửa sổ trợ
        thủ ở máy tính thật làm. Chỉ gửi một lần cho mỗi lần chạy."""
        if not self.task or self.task_sent:
            return
        self.task_sent = True
        frame = {"t": "push", "id": str(uuid.uuid4()), "op": "task", "text": self.task}
        if self.task_project:
            frame["project"] = self.task_project

        def worker():
            time.sleep(self.task_delay)
            log(f"gửi việc cho điện thoại: {self.task}")
            try:
                self.send(sock, frame)
            except OSError as error:
                log(f"gửi việc lỗi: {error}")

        threading.Thread(target=worker, daemon=True).start()

    def handle_request(self, sock, frame, puts):
        fid = frame.get("id")
        op = frame.get("op")
        try:
            if op in ("exec", "job"):
                self.run_command(sock, fid, frame.get("cmd") or "", int(frame.get("timeout") or 120))
            elif op == "list":
                self.do_list(sock, fid, frame.get("path") or "")
            elif op == "get":
                self.do_get(sock, fid, frame.get("path") or "")
            elif op == "put":
                log(f"nhận tệp {frame.get('path')} ({frame.get('size')} byte)")
                puts[fid] = {"path": frame.get("path") or "", "data": bytearray()}
            else:
                self.send(sock, {"t": "res", "id": fid, "ok": False, "error": f"op lạ: {op}"})
        except Exception as error:  # noqa: BLE001
            self.send(sock, {"t": "res", "id": fid, "ok": False, "error": str(error)})

    def run_command(self, sock, fid, command, timeout):
        log(f"chạy lệnh: {command}")
        limit = max(1, min(timeout or 120, 3600))
        try:
            shell = shutil.which("bash") or shutil.which("sh")
            process = subprocess.Popen(command, shell=True, executable=shell,
                                       stdout=subprocess.PIPE,
                                       stderr=subprocess.STDOUT, text=True, bufsize=1)
            started = time.time()
            for line in process.stdout:
                self.send(sock, {"t": "out", "id": fid, "text": line})
                if time.time() - started > limit:
                    process.kill()
                    break
            code = process.wait()
        except Exception as error:  # noqa: BLE001
            self.send(sock, {"t": "res", "id": fid, "ok": False, "error": str(error)})
            return
        log(f"xong, mã thoát {code}")
        self.send(sock, {"t": "res", "id": fid, "ok": True, "code": code})

    def do_list(self, sock, fid, path):
        full = self.safe(path)
        entries = []
        for name in sorted(os.listdir(full)):
            item = os.path.join(full, name)
            try:
                info = os.stat(item)
            except OSError:
                continue
            entries.append({
                "name": name,
                "dir": os.path.isdir(item),
                "size": 0 if os.path.isdir(item) else info.st_size,
                "modified": datetime.fromtimestamp(info.st_mtime, timezone.utc)
                .strftime("%Y-%m-%dT%H:%M:%SZ"),
            })
        log(f"liệt kê {path or '/'}: {len(entries)} mục")
        self.send(sock, {"t": "res", "id": fid, "ok": True, "entries": entries})

    def do_get(self, sock, fid, path):
        full = self.safe(path)
        with open(full, "rb") as handle:
            data = handle.read()
        name = os.path.basename(full)
        log(f"gửi tệp {name} ({len(data)} byte)")
        self.send(sock, {"t": "res", "id": fid, "ok": True, "size": len(data), "name": name})
        step = 128 * 1024
        for start in range(0, len(data), step):
            piece = data[start:start + step]
            self.send(sock, {"t": "chunk", "id": fid, "data": base64.b64encode(piece).decode()})
        self.send(sock, {"t": "eof", "id": fid})

    def finish_put(self, sock, fid, path, data):
        if not path:
            path = f"upload-{fid[:8]}.bin"
        full = self.safe(path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "wb") as handle:
            handle.write(data)
        log(f"đã nhận {len(data)} byte vào {full}")
        self.send(sock, {"t": "res", "id": fid, "ok": True, "bytes": len(data)})


def local_addresses():
    """Địa chỉ IPv4 của máy trên Wi-Fi, để gói quảng bá tới được cả chính máy.
    `SIOCGIFADDR` bị chặn trên iOS, nên hỏi bằng một socket "đã nối" (không gửi gói)."""
    found = []
    probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        probe.settimeout(1.0)
        probe.connect(("8.8.8.8", 80))
        address = probe.getsockname()[0]
        if address and address != "0.0.0.0":
            found.append((address, DISCOVERY_PORT))
    except OSError:
        pass
    finally:
        probe.close()
    return found


def broadcast(companion):
    packet = json.dumps({"apelin": "computer", "v": 1, "id": MACHINE_ID,
                         "name": MACHINE_NAME, "port": CHANNEL_PORT}).encode()
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    targets = [("127.0.0.1", DISCOVERY_PORT), ("255.255.255.255", DISCOVERY_PORT)]
    targets += local_addresses()
    log(f"quảng bá tới {targets}")
    while True:
        for host in targets:
            try:
                sock.sendto(packet, host)
            except OSError:
                pass
        time.sleep(2)


def main():
    parser = argparse.ArgumentParser(description="Trợ thủ Máy tính giả lập cho Apelin")
    parser.add_argument("--code", default="123456", help="mã ghép đôi 6 số")
    parser.add_argument("--share", default=os.path.expanduser("~/Documents/Apelin-share"),
                        help="thư mục chia sẻ")
    parser.add_argument("--task", default=None,
                        help="gửi luôn một việc cho điện thoại sau khi ghép đôi")
    parser.add_argument("--task-project", default=None,
                        help="dự án để mở việc đó trong")
    parser.add_argument("--task-delay", type=float, default=3.0,
                        help="chờ bao nhiêu giây sau khi ghép đôi mới gửi việc")
    parser.add_argument("--token", default=None,
                        help="đặt sẵn token (để thử tự động, khỏi ghép đôi bằng mã)")
    args = parser.parse_args()

    companion = Companion(args.code, args.share, task=args.task,
                          task_project=args.task_project, task_delay=args.task_delay,
                          token=args.token)
    log(f"mã ghép đôi: {args.code}")
    log(f"thư mục chia sẻ: {companion.share}")

    threading.Thread(target=broadcast, args=(companion,), daemon=True).start()

    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind(("0.0.0.0", CHANNEL_PORT))
    server.listen(4)
    log(f"nghe kênh tin ở cổng {CHANNEL_PORT}")
    while True:
        sock, address = server.accept()
        threading.Thread(target=companion.serve, args=(sock, address), daemon=True).start()


if __name__ == "__main__":
    main()
