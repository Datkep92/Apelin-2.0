#!/usr/bin/env python3
"""Giao việc cho máy tính Windows (CANA) qua kênh Máy tính của Apelin.

Mục đích: chuẩn bị sẵn một lối "gửi .ps1 → chạy nền → lấy nhật ký/kết quả"
cho các việc nặng, chạy lâu trên máy tính, dùng được từ mọi phiên agent.
Kênh lệnh chính vẫn là Scripts/computer.py (xem Documents/Computers/DUNG-CANA.md).

Các lệnh:
  check                     thử nối nhanh (6 giây) tới máy đã ghép đôi
  sysinfo                   chạy một lệnh liệt kê máy tính có gì
  hand <tệp.ps1> [--name N] gửi tệp lên Documents\\Apelin\\jobs\\, chạy nền, ghi log
  wait <N> [--timeout S]    chờ tới khi có dấu .done
  result <N> [--save DIR]   tải nhật ký + mã thoát về máy này
  lsjobs                    xem các việc đã giao trong Documents\\Apelin\\jobs

Tệp trạng thái dùng chung: ~/Documents/.apelin-computer.json (host/token CANA).
"""
import argparse
import json
import os
import re
import socket
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
COMPUTER = os.path.join(HERE, "computer.py")
STATE = os.path.join(os.path.expanduser("~"), "Documents", ".apelin-computer.json")
JOBS_REMOTE = "jobs"


def load_state():
    try:
        with open(STATE, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return {}


HOST_ARGS = []  # --host/--port do người dùng chỉ định, chuyển tiếp cho computer.py


def computer(*args, timeout=90):
    """Gọi computer.py, trả (mã thoát, stdout, stderr)."""
    cmd = [sys.executable, COMPUTER] + list(HOST_ARGS) + list(args)
    p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    return p.returncode, p.stdout, p.stderr


def do_check(timeout=6):
    st = load_state()
    host = st.get("host")
    port = int(st.get("port") or 47778)
    # --host/--port trên dòng lệnh thắng tệp trạng thái
    if "--host" in HOST_ARGS:
        host = HOST_ARGS[HOST_ARGS.index("--host") + 1]
    if "--port" in HOST_ARGS:
        port = int(HOST_ARGS[HOST_ARGS.index("--port") + 1])
    if not host:
        print("chưa ghép đôi máy tính nào (~/Documents/.apelin-computer.json trống)")
        return 1
    s = socket.socket()
    s.settimeout(timeout)
    t0 = time.time()
    try:
        s.connect((host, port))
        print(f"OK  {st.get('name')} {host}:{port}  ({time.time() - t0:.2f}s)")
        return 0
    except Exception as e:
        print(f"KHÔNG NỐI ĐƯỢC  {st.get('name')} {host}:{port}  ({type(e).__name__})")
        return 1
    finally:
        s.close()


SYSINFO = (
    "echo === may === & ver & echo USERPROFILE=%USERPROFILE% & "
    "echo === python === & (py -3 --version 2>&1 || python --version 2>&1) & "
    "echo === node === & (node --version 2>&1 || echo khong) & "
    "echo === git === & (git --version 2>&1 || echo khong) & "
    "echo === winget === & (winget --version 2>&1 || echo khong) & "
    "echo === gpu === & (powershell -NoProfile -Command \"Get-CimInstance Win32_VideoController | Select-Object -ExpandProperty Name\" 2>&1) & "
    "echo === ram === & (powershell -NoProfile -Command \"[math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory/1GB,1)\" 2>&1) & "
    "echo === cpu === & (powershell -NoProfile -Command \"(Get-CimInstance Win32_Processor).Name\" 2>&1) & "
    "echo === tai nguyen === & (powershell -NoProfile -Command \"Get-PSDrive -PSProvider FileSystem | Select-Object Name,@{n='GB';e={[math]::Round($_.Free/1GB,1)}} | Format-Table -HideTableHeaders\" 2>&1)"
)


def do_sysinfo():
    rc, out, err = computer("run", SYSINFO, timeout=120)
    print(out)
    if rc != 0 and err.strip():
        print(err, file=sys.stderr)
    return rc


def safe_name(name):
    name = re.sub(r"[^A-Za-z0-9_.-]+", "_", name)
    return name or "job"


def do_hand(path, name=None):
    if not os.path.isfile(path):
        print(f"không có tệp: {path}", file=sys.stderr)
        return 1
    name = safe_name(name or os.path.splitext(os.path.basename(path))[0])
    with open(path, "r", encoding="utf-8-sig") as f:
        body = f.read()
    # Bọc: chạy tệp trong cùng thư mục, ghi log + .done rồi thoát.
    runner = (
        "$ErrorActionPreference = 'Continue'\r\n"
        f"$dir = Join-Path (Join-Path $env:USERPROFILE 'Documents') 'Apelin\\jobs'\r\n"
        f"$name = '{name}'\r\n"
        "$log = Join-Path $dir ($name + '.log')\r\n"
        "$done = Join-Path $dir ($name + '.done')\r\n"
        "try { Remove-Item -LiteralPath $done -Force -ErrorAction SilentlyContinue } catch { }\r\n"
        "\"bat dau $(Get-Date -Format o)\" | Set-Content -LiteralPath $log -Encoding UTF8\r\n"
        "& (Join-Path $dir ($name + '.ps1')) *>&1 | Add-Content -LiteralPath $log -Encoding UTF8\r\n"
        "$code = if ($?) { 0 } else { 1 }\r\n"
        "\"ket thuc $(Get-Date -Format o)\" | Add-Content -LiteralPath $log -Encoding UTF8\r\n"
        "\"exit=$code\" | Set-Content -LiteralPath $done -Encoding UTF8\r\n"
    )
    tmp_script = os.path.join("/tmp", f"cana-{name}.ps1")
    tmp_runner = os.path.join("/tmp", f"cana-{name}.run.ps1")
    # Ghi kèm BOM để PowerShell 5 đọc tệp là UTF-8 (không có BOM nó đọc theo bảng mã ANSI).
    with open(tmp_script, "w", encoding="utf-8-sig") as f:
        f.write(body)
    with open(tmp_runner, "w", encoding="utf-8-sig") as f:
        f.write(runner)
    for local, remote in ((tmp_script, f"{JOBS_REMOTE}/{name}.ps1"),
                          (tmp_runner, f"{JOBS_REMOTE}/{name}.run.ps1")):
        rc, out, err = computer("put", local, remote)
        if rc != 0:
            print(f"put {remote} hỏng: {err or out}", file=sys.stderr)
            return rc
        print(out.strip())
    # Chạy nền: start /b để lệnh run trả về ngay, tiến trình chạy tiếp.
    start_cmd = (
        'start "" /b powershell -NoProfile -ExecutionPolicy Bypass -File '
        '"%USERPROFILE%\\Documents\\Apelin\\jobs\\' + name + '.run.ps1"'
    )
    rc, out, err = computer("run", start_cmd, timeout=30)
    if rc != 0:
        print(f"khởi chạy hỏng: {err or out}", file=sys.stderr)
        return rc
    print(f"đã giao việc '{name}' — chờ bằng: python3 Scripts/cana.py wait {name}")
    return 0


def remote_done_exists(name):
    rc, out, _ = computer("ls", JOBS_REMOTE, timeout=30)
    if rc != 0:
        return False
    return f"{name}.done" in out


def do_wait(name, timeout=1800, interval=5):
    name = safe_name(name)
    t0 = time.time()
    while True:
        if remote_done_exists(name):
            print("xong")
            return do_result(name)
        if time.time() - t0 > timeout:
            print(f"hết thời gian chờ ({timeout}s), việc '{name}' chưa xong")
            return 2
        time.sleep(interval)


def decode_log(raw):
    """PowerShell có lúc ghi trộn UTF-8 và UTF-16LE trong cùng một tệp; đọc cả hai."""
    if raw.startswith(b"\xef\xbb\xbf"):
        raw = raw[3:]
    if b"\x00" not in raw:
        return raw.decode("utf-8", errors="replace")
    out, buf, i, n = [], bytearray(), 0, len(raw)
    while i < n:
        # Ký tự UTF-16LE tiếng Việt/ASCII có byte thứ hai là 0x00, 0x01 hoặc 0x1E;
        # tiếp theo trong UTF-8 không bao giờ rơi vào các giá trị này.
        if i + 1 < n and raw[i + 1] in (0x00, 0x01, 0x1E):
            if buf:
                out.append(buf.decode("utf-8", errors="replace"))
                buf.clear()
            out.append(raw[i:i + 2].decode("utf-16-le", errors="replace"))
            i += 2
        else:
            buf.append(raw[i])
            i += 1
    if buf:
        out.append(buf.decode("utf-8", errors="replace"))
    return "".join(out)


def do_result(name, save=None):
    name = safe_name(name)
    rc, out, err = computer("ls", JOBS_REMOTE, timeout=30)
    if rc != 0:
        print(f"không xem được danh sách việc: {err or out}", file=sys.stderr)
        return rc
    lines = out.splitlines()
    done = next((l for l in lines if l.rstrip().endswith(name + ".done")), None)
    log = next((l for l in lines if l.rstrip().endswith(name + ".log")), None)
    dest = save or "/tmp"
    os.makedirs(dest, exist_ok=True)
    local_log = os.path.join(dest, name + ".log")
    if log:
        rc, o, e = computer("get", f"{JOBS_REMOTE}/{name}.log", local_log, timeout=120)
        if rc == 0 and os.path.exists(local_log):
            with open(local_log, "rb") as f:
                raw = f.read()
            text = decode_log(raw)
            print(text[-20000:])
        else:
            print(f"không tải được log: {e or o}", file=sys.stderr)
    else:
        print(f"(chưa có log cho '{name}')")
    if done:
        rc, o, e = computer("get", f"{JOBS_REMOTE}/{name}.done", os.path.join(dest, name + ".done"), timeout=30)
        print(o.strip())
    return 0


def do_lsjobs():
    rc, out, err = computer("ls", JOBS_REMOTE, timeout=30)
    if rc != 0:
        print(err or out, file=sys.stderr)
        return rc
    print(out)
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", help="địa chỉ máy tính (mặc định: máy đã ghép đôi)")
    ap.add_argument("--port", help="cổng kênh tin (mặc định 47778)")
    sub = ap.add_subparsers(dest="cmd")
    sub.add_parser("check")
    sub.add_parser("sysinfo")
    h = sub.add_parser("hand")
    h.add_argument("file")
    h.add_argument("--name")
    w = sub.add_parser("wait")
    w.add_argument("name")
    w.add_argument("--timeout", type=int, default=1800)
    r = sub.add_parser("result")
    r.add_argument("name")
    r.add_argument("--save")
    sub.add_parser("lsjobs")
    args = ap.parse_args()

    if args.host:
        HOST_ARGS.extend(["--host", args.host])
    if args.port:
        HOST_ARGS.extend(["--port", str(args.port)])

    if args.cmd == "check":
        return do_check()
    if args.cmd == "sysinfo":
        return do_sysinfo()
    if args.cmd == "hand":
        return do_hand(args.file, args.name)
    if args.cmd == "wait":
        return do_wait(args.name, args.timeout)
    if args.cmd == "result":
        return do_result(args.name, args.save)
    if args.cmd == "lsjobs":
        return do_lsjobs()
    ap.print_help()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
