#!/usr/bin/env python3
"""Chạy thử một đoạn mã bằng một lệnh: dịch, ký rồi chạy ngay trên máy.

    python3 Scripts/run-snippet.py <tệp.c|.m|.mm|.cpp> [--arg ...]
    python3 Scripts/run-snippet.py -e 'int main(){return 3;}' [--lang c]
    python3 Scripts/run-snippet.py <tệp> --keep

Tự dịch bằng clang với SDK đã đăng ký (mặc định iphoneos16.4), target
arm64-apple-ios16.0, KÝ bằng ldid (bắt buộc: không ký thì bị `Killed: 9`),
rồi chạy và in stdout/stderr/mã thoát.

Tệp tạm để trong ~/Documents/.apelin-tools/; mặc định xoá sau khi chạy, `--keep`
giữ lại và in đường dẫn.
"""

import argparse
import os
import shutil
import subprocess
import sys
import tempfile

TOOLS_DIR = os.path.expanduser("~/Documents/.apelin-tools")
DEFAULT_SDK = "/var/mobile/Documents/wiki.qaq.apelin/SDKs/iphoneos16.4-7e4638db"
TARGET = "arm64-apple-ios16.0"
DEFAULT_ENTITLEMENTS = os.path.join(TOOLS_DIR, "run-snippet.entitlements")

# Ký `ldid -S` trần (không entitlements) bị Killed: 9 trên máy này: tiến trình
# ngoài container cần ít nhất `platform-application`. Đây là bộ tối thiểu đã
# chạy được, kèm danh sách IOKit của skill `apelin-device-executables` để chương
# trình dùng GPU/IOSurface/media cũng chạy.
ENTITLEMENTS_XML = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>platform-application</key>
    <true/>
    <key>com.apple.private.security.no-sandbox</key>
    <true/>
    <key>com.apple.private.security.storage.AppBundles</key>
    <true/>
    <key>com.apple.private.security.storage.AppDataContainers</key>
    <true/>
    <key>com.apple.private.security.container-required</key>
    <false/>
    <key>get-task-allow</key>
    <true/>
    <key>dynamic-codesigning</key>
    <true/>
    <key>com.apple.security.iokit-user-client-class</key>
    <array>
        <string>AGXCommandQueue</string>
        <string>AGXDevice</string>
        <string>AGXDeviceUserClient</string>
        <string>AGXSharedUserClient</string>
        <string>AGXGLContext</string>
        <string>IOAccelerator</string>
        <string>IOAccelContext</string>
        <string>IOAccelContext2</string>
        <string>IOAccelDevice</string>
        <string>IOAccelDevice2</string>
        <string>IOAccelSharedUserClient</string>
        <string>IOAccelSharedUserClient2</string>
        <string>IOAccelSubmitter2</string>
        <string>IOGPUDeviceUserClient</string>
        <string>IOSurfaceRootUserClient</string>
        <string>IOSurfaceAcceleratorClient</string>
        <string>IOMobileFramebufferUserClient</string>
        <string>IOHIDLibUserClient</string>
    </array>
    <key>com.apple.security.exception.iokit-user-client-class</key>
    <array>
        <string>AGXCommandQueue</string>
        <string>AGXDevice</string>
        <string>AGXDeviceUserClient</string>
        <string>AGXSharedUserClient</string>
        <string>AGXGLContext</string>
        <string>IOAccelerator</string>
        <string>IOAccelContext</string>
        <string>IOAccelContext2</string>
        <string>IOAccelDevice</string>
        <string>IOAccelDevice2</string>
        <string>IOAccelSharedUserClient</string>
        <string>IOAccelSharedUserClient2</string>
        <string>IOAccelSubmitter2</string>
        <string>IOGPUDeviceUserClient</string>
        <string>IOSurfaceRootUserClient</string>
        <string>IOSurfaceAcceleratorClient</string>
        <string>IOMobileFramebufferUserClient</string>
        <string>IOHIDLibUserClient</string>
    </array>
</dict>
</plist>
"""


def default_entitlements_path():
    """Bảo đảm có sẵn tệp entitlements mặc định, trả về đường dẫn."""
    if not os.path.exists(DEFAULT_ENTITLEMENTS):
        with open(DEFAULT_ENTITLEMENTS, "w") as handle:
            handle.write(ENTITLEMENTS_XML)
    return DEFAULT_ENTITLEMENTS

EXT_BY_LANG = {"c": ".c", "objc": ".m", "objc++": ".mm", "c++": ".cpp"}
LANG_BY_EXT = {".c": "c", ".m": "objc", ".mm": "objc++",
               ".cpp": "c++", ".cc": "c++", ".cxx": "c++"}


def inside_tools(path):
    root = os.path.realpath(TOOLS_DIR)
    full = os.path.realpath(path)
    return full == root or full.startswith(root + os.sep)


def tool(name):
    path = shutil.which(name)
    if not path:
        print("lỗi: không tìm thấy `%s` trên PATH" % name, file=sys.stderr)
    return path


def main():
    parser = argparse.ArgumentParser(
        description="Dịch, ký và chạy thử một đoạn mã C/ObjC/C++ trên máy")
    parser.add_argument("file", nargs="?", help="tệp nguồn (.c/.m/.mm/.cpp)")
    parser.add_argument("-e", "--code", help="mã nguồn viết thẳng trong lệnh")
    parser.add_argument("--lang", choices=sorted(EXT_BY_LANG),
                        help="ngôn ngữ cho -e (mặc định: c)")
    parser.add_argument("--sdk", default=DEFAULT_SDK, help="đường dẫn SDK")
    parser.add_argument("--framework", action="append", default=[],
                        help="thêm framework để liên kết (lặp lại được)")
    parser.add_argument("--entitlements", default=None,
                        help="tệp entitlements để ldid ký (mặc định: bộ tự sinh)")
    parser.add_argument("--no-entitlements", action="store_true",
                        help="ký `ldid -S` trần, không entitlements")
    parser.add_argument("--arg", action="append", default=[],
                        help="đối số truyền cho chương trình (lặp lại được)")
    parser.add_argument("--timeout", type=float, default=60.0,
                        help="giây chờ chương trình (mặc định 60)")
    parser.add_argument("--keep", action="store_true",
                        help="giữ tệp tạm và in đường dẫn")
    args = parser.parse_args()

    if not args.file and not args.code:
        parser.error("cần một tệp nguồn hoặc -e")
    if args.file and args.code:
        parser.error("chỉ dùng một trong hai: tệp nguồn hoặc -e")

    clang = tool("clang")
    ldid = tool("ldid")
    if not clang or not ldid:
        return 1
    if not os.path.isdir(args.sdk):
        print("lỗi: không thấy SDK: %s" % args.sdk, file=sys.stderr)
        return 1

    # ngôn ngữ + tên tệp nguồn
    if args.code:
        lang = args.lang or "c"
        name = "main" + EXT_BY_LANG[lang]
        source_text = args.code
    else:
        if not os.path.isfile(args.file):
            print("lỗi: không thấy tệp: %s" % args.file, file=sys.stderr)
            return 1
        ext = os.path.splitext(args.file)[1]
        lang = LANG_BY_EXT.get(ext)
        if lang is None:
            print("lỗi: đuôi tệp không rõ ngôn ngữ: %s" % ext, file=sys.stderr)
            return 1
        name = os.path.basename(args.file) or ("main" + EXT_BY_LANG[lang])
        with open(args.file, "r") as handle:
            source_text = handle.read()

    os.makedirs(TOOLS_DIR, exist_ok=True)
    workdir = tempfile.mkdtemp(prefix="run-snippet-", dir=TOOLS_DIR)
    source_path = os.path.join(workdir, name)
    binary_path = os.path.join(workdir, "snippet")
    with open(source_path, "w") as handle:
        handle.write(source_text)

    # framework mặc định cho ObjC
    frameworks = list(args.framework)
    if lang in ("objc", "objc++") and "Foundation" not in frameworks:
        frameworks.append("Foundation")

    compile_cmd = [clang, "-target", TARGET, "-isysroot", args.sdk,
                   "-O0", "-g0", "-fno-color-diagnostics"]
    for framework in frameworks:
        compile_cmd += ["-framework", framework]
    compile_cmd += ["-o", binary_path, source_path]

    try:
        compiled = subprocess.run(compile_cmd, capture_output=True, text=True)
        if compiled.returncode != 0:
            sys.stderr.write(compiled.stdout)
            sys.stderr.write(compiled.stderr)
            print("dịch lỗi (mã %d)" % compiled.returncode, file=sys.stderr)
            return 1
        if compiled.stderr:
            sys.stderr.write(compiled.stderr)

        if args.no_entitlements:
            entitlements_path = None
        elif args.entitlements:
            entitlements_path = args.entitlements
        else:
            entitlements_path = default_entitlements_path()
        if entitlements_path:
            sign_cmd = [ldid, "-S" + entitlements_path, binary_path]
        else:
            sign_cmd = [ldid, "-S", binary_path]
        signed = subprocess.run(sign_cmd, capture_output=True, text=True)
        if signed.returncode != 0:
            sys.stderr.write(signed.stdout)
            sys.stderr.write(signed.stderr)
            print("ký lỗi (mã %d)" % signed.returncode, file=sys.stderr)
            return 1

        run_cmd = [binary_path] + list(args.arg)
        try:
            ran = subprocess.run(run_cmd, capture_output=True, text=True,
                                 timeout=args.timeout)
        except subprocess.TimeoutExpired as error:
            _emit(error.stdout, error.stderr)
            print("chương trình quá hạn chờ (%gs)" % args.timeout, file=sys.stderr)
            return 124

        _emit(ran.stdout, ran.stderr)
        if ran.returncode < 0:
            print("mã thoát: bị tín hiệu %d" % (-ran.returncode))
            return 128 - ran.returncode
        print("mã thoát: %d" % ran.returncode)
        return ran.returncode
    finally:
        if args.keep:
            print("giữ lại: %s" % workdir)
            print("nguồn: %s" % source_path)
            print("nhị phân: %s" % binary_path)
        elif inside_tools(workdir):
            shutil.rmtree(workdir, ignore_errors=True)


def _emit(stdout, stderr):
    if stdout:
        sys.stdout.write(stdout)
        if not stdout.endswith("\n"):
            sys.stdout.write("\n")
        sys.stdout.flush()
    if stderr:
        sys.stderr.write(stderr)
        if not stderr.endswith("\n"):
            sys.stderr.write("\n")
        sys.stderr.flush()


if __name__ == "__main__":
    sys.exit(main())
