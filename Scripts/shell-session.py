#!/usr/bin/env python3
"""Cửa sổ lệnh sống — một bash chạy nền giữ nguyên thư mục đang làm, biến môi
trường và tiến trình nền giữa các lần gọi.

    python3 Scripts/shell-session.py start [--cwd DIR] [--name TÊN]
    python3 Scripts/shell-session.py run "<lệnh>" [--timeout GIÂY] [--name TÊN]
    python3 Scripts/shell-session.py status [--name TÊN]
    python3 Scripts/shell-session.py stop   [--name TÊN]

Vì sao cần: mỗi lần shell_run là một tiến trình mới, `cd`/`export` và tiến trình
nền khởi động bằng `... &` đều mất khi lệnh kết thúc. Ở đây một trình chủ nền
(daemon) giữ một bash sống dai; lệnh gửi tới nó qua unix socket nên `cd`/`export`
còn nguyên cho lần sau, và một tiến trình nền do `run` khởi động vẫn sống.

Trình chủ tách phiên bằng os.fork + os.setsid (chỉ `nohup ... &` thì chết ngay
khi lệnh shell_run kết thúc — lỗi đã gặp ở companion-mock). Socket và tệp trạng
thái nằm trong ~/Documents/.apelin-tools/ (ngoài kho).
"""

import argparse
import errno
import json
import os
import secrets
import shutil
import signal
import socket
import struct
import subprocess
import sys
import time

TOOLS_DIR = os.path.expanduser("~/Documents/.apelin-tools")
DEFAULT_TIMEOUT = 120.0
MAX_FRAME = 64 * 1024 * 1024


# --------------------------------------------------------------------------
# Đường dẫn
# --------------------------------------------------------------------------

def session_paths(name):
    base = "shell-session" if name == "default" else "shell-session-" + name
    return (os.path.join(TOOLS_DIR, base + ".sock"),
            os.path.join(TOOLS_DIR, base + ".json"),
            os.path.join(TOOLS_DIR, base + ".log"))


def inside_tools(path):
    root = os.path.realpath(TOOLS_DIR)
    full = os.path.realpath(path)
    return full == root or full.startswith(root + os.sep)


def unlink_tools(path):
    """Chỉ xoá một tệp nằm trong thư mục công cụ."""
    if not inside_tools(path):
        return
    try:
        os.unlink(path)
    except OSError:
        pass


# --------------------------------------------------------------------------
# Khung tin: 4 byte độ dài lớn-trước + JSON
# --------------------------------------------------------------------------

def send_msg(sock, obj):
    body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
    sock.sendall(struct.pack(">I", len(body)) + body)


def recv_exact(sock, count):
    buf = b""
    while len(buf) < count:
        chunk = sock.recv(count - len(buf))
        if not chunk:
            return None
        buf += chunk
    return buf


def recv_msg(sock):
    header = recv_exact(sock, 4)
    if header is None:
        return None
    (length,) = struct.unpack(">I", header)
    if length == 0 or length > MAX_FRAME:
        return None
    body = recv_exact(sock, length)
    if body is None:
        return None
    try:
        return json.loads(body.decode("utf-8"))
    except ValueError:
        return None


def decode(data):
    return bytes(data).decode("utf-8", "replace")


# --------------------------------------------------------------------------
# Bash sống dai
# --------------------------------------------------------------------------

class ShellRunner:
    """Giữ một bash đọc lệnh từ stdin; trạng thái (cd/export/việc nền) còn nguyên."""

    def __init__(self, cwd):
        self.initial_cwd = cwd
        self.shell = shutil.which("bash") or shutil.which("sh") or "/bin/sh"
        self.nonce = secrets.token_hex(8)
        self.marker = ("\n__APELIN_SS_" + self.nonce + "_END:").encode("ascii")
        self.trailer = ("\nprintf '\\n__APELIN_SS_" + self.nonce
                        + "_END:%s\\n' \"$?\"\n")
        self.proc = None
        self.start()

    def start(self):
        self.proc = subprocess.Popen(
            [self.shell, "--norc", "--noprofile"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            cwd=self.initial_cwd, bufsize=0, close_fds=True)

    def alive(self):
        return self.proc is not None and self.proc.poll() is None

    def restart(self):
        self.close()
        self.start()

    def close(self):
        if self.proc is None:
            return
        try:
            self.proc.kill()
            self.proc.wait(timeout=2)
        except Exception:  # noqa: BLE001
            pass
        try:
            self.proc.stdin.close()
        except Exception:  # noqa: BLE001
            pass
        try:
            self.proc.stdout.close()
            self.proc.stderr.close()
        except Exception:  # noqa: BLE001
            pass
        self.proc = None

    def _drain(self, stream, sink):
        end = time.time() + 0.25
        while True:
            remaining = end - time.time()
            if remaining <= 0:
                return
            ready, _, _ = select_streams([stream], remaining)
            if not ready:
                return
            data = os.read(stream.fileno(), 1 << 16)
            if not data:
                return
            sink += data

    def run(self, command, timeout):
        if not self.alive():
            self.start()
        payload = command + self.trailer
        try:
            self.proc.stdin.write(payload.encode("utf-8"))
            self.proc.stdin.flush()
        except (BrokenPipeError, OSError):
            self.start()
            self.proc.stdin.write(payload.encode("utf-8"))
            self.proc.stdin.flush()

        out = bytearray()
        err = bytearray()
        deadline = time.time() + timeout
        p_out, p_err = self.proc.stdout, self.proc.stderr

        while True:
            remaining = deadline - time.time()
            if remaining <= 0:
                self.restart()
                return {"ok": True, "code": None, "timeout": True,
                        "restarted": True,
                        "stdout": decode(out), "stderr": decode(err),
                        "note": "quá hạn chờ — đã khởi động lại shell (trạng thái cũ mất)"}
            ready, _, _ = select_streams([p_out, p_err], min(remaining, 1.0))
            if not ready:
                continue
            eof = False
            for stream in ready:
                data = os.read(stream.fileno(), 1 << 16)
                if not data:
                    eof = True
                    continue
                if stream is p_out:
                    out += data
                else:
                    err += data
            idx = out.find(self.marker)
            if idx != -1:
                rest = bytes(out[idx + len(self.marker):])
                newline = rest.find(b"\n")
                token = rest[:newline] if newline != -1 else rest
                try:
                    code = int(token.strip() or "0")
                except ValueError:
                    code = 0
                self._drain(p_err, err)
                content = bytes(out[:idx])
                if content.endswith(b"\n"):
                    content = content[:-1]
                return {"ok": True, "code": code, "timeout": False,
                        "stdout": decode(content), "stderr": decode(err)}
            if eof and not self.alive():
                self.restart()
                return {"ok": True, "code": None, "timeout": False,
                        "restarted": True,
                        "stdout": decode(out), "stderr": decode(err),
                        "note": "shell đã thoát giữa lệnh — đã khởi động lại"}


def select_streams(streams, timeout):
    import select
    try:
        return select.select(streams, [], [], timeout)
    except (OSError, ValueError):
        time.sleep(min(timeout, 0.2))
        return ([], [], [])


# --------------------------------------------------------------------------
# Trình chủ nền
# --------------------------------------------------------------------------

def _become_daemon_stdio(log_path):
    try:
        null = os.open(os.devnull, os.O_RDWR)
        os.dup2(null, 0)
        os.dup2(null, 1)
        os.dup2(null, 2)
        if null > 2:
            os.close(null)
    except OSError:
        pass


def _log(log_path, line):
    try:
        with open(log_path, "a") as handle:
            handle.write("[%s] %s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), line))
    except OSError:
        pass


def daemon_main(sock_path, state_path, log_path, cwd):
    _become_daemon_stdio(log_path)
    try:
        signal.signal(signal.SIGHUP, signal.SIG_IGN)
    except (ValueError, OSError):
        pass

    unlink_tools(sock_path)
    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        server.bind(sock_path)
    except OSError as error:
        _log(log_path, "bind lỗi: %s" % error)
        os._exit(1)
    os.chmod(sock_path, 0o600)
    server.listen(4)

    try:
        shell = ShellRunner(cwd)
    except Exception as error:  # noqa: BLE001
        _log(log_path, "không mở được shell: %s" % error)
        unlink_tools(sock_path)
        os._exit(1)

    with open(state_path, "w") as handle:
        json.dump({"pid": os.getpid(), "socket": sock_path,
                   "cwd": cwd, "shell": shell.shell,
                   "started": time.time()}, handle)

    _log(log_path, "trình chủ chạy pid %d, shell %s" % (os.getpid(), shell.shell))

    running = True
    while running:
        try:
            conn, _ = server.accept()
        except OSError as error:
            if error.errno == errno.EINTR:
                continue
            break
        try:
            running = _serve(conn, shell, state_path, cwd)
        except Exception as error:  # noqa: BLE001
            _log(log_path, "lỗi phục vụ: %s" % error)
        finally:
            try:
                conn.close()
            except OSError:
                pass

    shell.close()
    unlink_tools(sock_path)
    unlink_tools(state_path)
    _log(log_path, "trình chủ dừng")
    os._exit(0)


def _serve(conn, shell, state_path, cwd):
    msg = recv_msg(conn)
    if msg is None:
        return True
    op = msg.get("op")
    if op == "run":
        try:
            timeout = float(msg.get("timeout") or DEFAULT_TIMEOUT)
        except (TypeError, ValueError):
            timeout = DEFAULT_TIMEOUT
        timeout = max(1.0, min(timeout, 3600.0))
        send_msg(conn, shell.run(msg.get("cmd") or "", timeout))
        return True
    if op == "status":
        probe = shell.run("pwd", 3.0)
        alive = not probe.get("restarted")
        send_msg(conn, {
            "ok": True, "alive": alive, "pid": os.getpid(),
            "socket": "", "cwd": probe.get("stdout", "").strip() or cwd,
            "bash": shell.shell})
        return True
    if op == "stop":
        send_msg(conn, {"ok": True})
        return False
    send_msg(conn, {"ok": False, "error": "op lạ: %s" % op})
    return True


def spawn_daemon(sock_path, state_path, log_path, cwd):
    """Tách trình chủ ra khỏi phiên của lệnh gọi (fork + setsid + fork)."""
    sys.stdout.flush()
    sys.stderr.flush()
    pid = os.fork()
    if pid > 0:
        return pid
    # con
    try:
        os.setsid()
    except OSError:
        pass
    pid2 = os.fork()
    if pid2 > 0:
        os._exit(0)
    try:
        daemon_main(sock_path, state_path, log_path, cwd)
    except Exception:  # noqa: BLE001
        pass
    os._exit(0)


# --------------------------------------------------------------------------
# Phía khách
# --------------------------------------------------------------------------

def connect(sock_path, timeout=5.0):
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.settimeout(timeout)
    sock.connect(sock_path)
    sock.settimeout(None)
    return sock


def is_up(sock_path):
    if not os.path.exists(sock_path):
        return False
    try:
        sock = connect(sock_path, 2.0)
    except OSError:
        return False
    try:
        send_msg(sock, {"op": "status"})
        return recv_msg(sock) is not None
    except OSError:
        return False
    finally:
        sock.close()


def cmd_start(args):
    sock_path, state_path, log_path = session_paths(args.name)
    os.makedirs(TOOLS_DIR, exist_ok=True)
    if is_up(sock_path):
        print("đã chạy sẵn: %s" % sock_path)
        return 0
    unlink_tools(sock_path)  # socket cũ không ai nghe
    cwd = os.path.abspath(args.cwd or os.getcwd())
    if not os.path.isdir(cwd):
        print("lỗi: thư mục không tồn tại: %s" % cwd, file=sys.stderr)
        return 1
    spawn_daemon(sock_path, state_path, log_path, cwd)
    deadline = time.time() + 10.0
    while time.time() < deadline:
        if is_up(sock_path):
            print("đã mở cửa sổ lệnh: %s (thư mục %s)" % (sock_path, cwd))
            return 0
        time.sleep(0.1)
    print("lỗi: trình chủ không lên (xem %s)" % log_path, file=sys.stderr)
    return 1


def cmd_run(args):
    sock_path, _, _ = session_paths(args.name)
    if not os.path.exists(sock_path):
        print("chưa mở: chạy `start` trước", file=sys.stderr)
        return 1
    try:
        sock = connect(sock_path, 5.0)
    except OSError as error:
        print("không nối được vào %s: %s" % (sock_path, error), file=sys.stderr)
        return 1
    try:
        send_msg(sock, {"op": "run", "cmd": args.command, "timeout": args.timeout})
        resp = recv_msg(sock)
    finally:
        sock.close()
    if resp is None:
        print("trình chủ không trả lời", file=sys.stderr)
        return 1
    if not resp.get("ok"):
        print("lỗi: %s" % resp.get("error"), file=sys.stderr)
        return 1
    if resp.get("restarted"):
        print("[!] %s" % resp.get("note", "shell đã khởi động lại"), file=sys.stderr)
    sys.stdout.write(resp.get("stdout", ""))
    if resp.get("stdout") and not resp["stdout"].endswith("\n"):
        sys.stdout.write("\n")
    sys.stdout.flush()
    if resp.get("stderr"):
        sys.stderr.write(resp["stderr"])
        if not resp["stderr"].endswith("\n"):
            sys.stderr.write("\n")
        sys.stderr.flush()
    code = resp.get("code")
    print("mã thoát: %s" % ("hết hạn chờ" if code is None else code))
    if code is None:
        return 124
    return int(code)


def cmd_status(args):
    sock_path, _, _ = session_paths(args.name)
    if not os.path.exists(sock_path):
        print("không chạy")
        return 1
    sock = None
    try:
        sock = connect(sock_path, 3.0)
        send_msg(sock, {"op": "status"})
        resp = recv_msg(sock)
    except OSError as error:
        print("không chạy (socket cũ: %s)" % error)
        return 1
    finally:
        if sock is not None:
            try:
                sock.close()
            except OSError:
                pass
    if resp is None:
        print("không chạy")
        return 1
    print("đang chạy · pid %s · bash %s · thư mục %s"
          % (resp.get("pid"), resp.get("bash"), resp.get("cwd")))
    return 0


def cmd_stop(args):
    sock_path, state_path, _ = session_paths(args.name)
    if not os.path.exists(sock_path):
        print("không chạy")
        return 0
    try:
        sock = connect(sock_path, 3.0)
        send_msg(sock, {"op": "stop"})
        recv_msg(sock)
    except OSError as error:
        print("không nối được (%s) — dọn socket cũ" % error, file=sys.stderr)
    finally:
        try:
            sock.close()
        except Exception:  # noqa: BLE001
            pass
    unlink_tools(sock_path)
    unlink_tools(state_path)
    print("đã dừng")
    return 0


def main():
    parser = argparse.ArgumentParser(
        description="Cửa sổ lệnh sống: bash nền giữ trạng thái giữa các lần gọi")
    parser.add_argument("--name", default="default", help="tên phiên (mặc định: default)")
    sub = parser.add_subparsers(dest="action", required=True)

    p_start = sub.add_parser("start", help="mở phiên")
    p_start.add_argument("--cwd", default=None, help="thư mục bắt đầu")
    p_start.set_defaults(func=cmd_start)

    p_run = sub.add_parser("run", help="chạy một lệnh trong phiên")
    p_run.add_argument("command", help="lệnh bash")
    p_run.add_argument("--timeout", type=float, default=DEFAULT_TIMEOUT,
                       help="giây chờ tối đa (mặc định %d)" % int(DEFAULT_TIMEOUT))
    p_run.set_defaults(func=cmd_run)

    p_status = sub.add_parser("status", help="xem phiên còn sống không")
    p_status.set_defaults(func=cmd_status)

    p_stop = sub.add_parser("stop", help="đóng phiên")
    p_stop.set_defaults(func=cmd_stop)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
