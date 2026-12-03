---
name: on-device-build
description: Build, kiểm và đóng gói tweak/app ngay trên iPhone này bằng clang Procursus + SDK đã đăng ký (không cần toolchain Apple, vòng lặp vài giây), gồm lệnh chính xác, cách ký để chương trình chạy được, giới hạn JIT đã đo, trần song song theo phần cứng, lỗi thường gặp. Đọc trước khi build, chạy thử hay đóng gói bất cứ thứ gì trên máy này.
---

# Build ngay trên máy

## Sự thật đã đo (02–03/12/2026, iPhone10,6 / iOS 16.6 / rootless)

- **Toolchain Apple CLT: không bản nào cài được** trên máy này (mọi bản cần CPU feature `FEAT_LRCPC`). Đừng thử cài, đừng bảo Sếp vào Settings ▸ Toolchains. Việc đó không phải điều kiện để build ở đây.
- **Đã có sẵn và đã chạy thật:** clang 16.0 Procursus (`/usr/bin/clang`, mặc định target `arm64-apple-ios16.0`), SDK `iphoneos16.4` (196 framework, có cả header và `.tbd`, 351 header UIKit), `swiftc` 5.9.2 (build được dylib Swift với SDK này), `ldid` 2.1.5, `dpkg-deb` 1.22.6, `libsubstrate.dylib` (symlink → `libellekit.dylib`).
- **Số đo:** dịch 1 tệp ObjC → `.o` 1,7 s; link dylib 2,7 s; `dpkg-deb -b` 1,3 s. Vòng sửa → ra `.deb` khoảng **6 giây**.
- **Phần cứng:** 6 nhân nhưng chỉ ~2,76 GB RAM dùng được ⇒ **tối đa 4 tiến trình dịch cùng lúc**; nhiều hơn dễ bị hệ thống giết.

## Đường dẫn — lấy động, không ghi cứng

- `clang`, `ldid`, `dpkg-deb`, `make`, `python3`: có trên PATH của `shell_run`.
- SDK: lấy từ `apelin_sdk_list`; giá trị hiện tại `/var/mobile/Documents/wiki.qaq.apelin/SDKs/iphoneos16.4-7e4638db`. Trong script dùng biến `SDK`, và đọc từ `apelin-project.json` khi dự án khai báo.
- Thư viện hook: `LIB=$(ls -d /private/preboot/*/dopamine-*/procursus/usr/lib)` — **glob, không ghi cứng** đường dẫn preboot (đổi theo máy).
- Không có `substrate.h` trong bootstrap: tự khai báo `extern void MSHookMessageEx(Class, SEL, IMP, IMP *);`

## Vòng lặp

```bash
SDK=$(apelin_sdk_list ... | ...)      # hoặc biến môi trường của dự án
LIB=$(ls -d /private/preboot/*/dopamine-*/procursus/usr/lib)

# 1. dịch từng tệp khi đang lặp (-O0)
clang -target arm64-apple-ios16.0 -isysroot "$SDK" -fobjc-arc -O0 -c Sources/Tweak.m -o build/Tweak.o
# 2. link (chỉ bước này chạy lại khi sửa 1 tệp)
clang -target arm64-apple-ios16.0 -isysroot "$SDK" -dynamiclib build/*.o \
  -o build/Tweak.dylib -L"$LIB" -lsubstrate -framework Foundation -undefined dynamic_lookup
```

- `-O2` chỉ cho bản phát hành; khi lặp dùng `-O0` cho nhanh.
- Cảnh báo `-undefined dynamic_lookup is deprecated on iOS` là vô hại.
- Swift: `swiftc -target arm64-apple-ios16.0 -sdk "$SDK" -emit-library x.swift -o libx.dylib` (đã tạo được dylib thật; **chưa kiểm** Swift hook bằng `MSHookMessageEx`).

## Chạy thử để kiểm

- **`ldid -S` trơn KHÔNG đủ trên máy này**: chương trình vẫn bị `Killed: 9` (`exit 137`). Phải ký bằng một tệp entitlements — đo thật 03/12/2026, tệp tối thiểu này chạy được:

  ```xml
  <?xml version="1.0" encoding="UTF-8"?>
  <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
  <plist version="1.0"><dict>
  <key>platform-application</key><true/>
  <key>com.apple.private.security.no-sandbox</key><true/>
  <key>com.apple.private.security.container-required</key><false/>
  <key>get-task-allow</key><true/>
  <key>dynamic-codesigning</key><true/>
  </dict></plist>
  ```

  ```bash
  ldid -S/tmp/ent.plist ./tool && ./tool
  ```

  Dùng GPU/IOSurface/VideoToolbox thì thêm danh sách IOKit class của skill `apelin-device-executables`.
- Dịch và chạy được trong `/tmp`; không cần để trong dự án.
- **Dylib không chạy trực tiếp được.** Kiểm bằng một trong hai đường: (a) đóng gói, cài, `apelin_package_confirm_loaded` đọc dòng log mốc; (b) tách logic ra một executable riêng và chạy nó — nhanh hơn nhiều khi đang lặp.

## JIT và WebAssembly: nhân KHÔNG cho — đo 03/12/2026

Đừng mất thời gian thử mở JIT cho tiến trình thường (kể cả `node.real` của bootstrap):

| Cách | Kết quả |
|---|---|
| Ký entitlements có `dynamic-codesigning`/`get-task-allow` | vẫn chết |
| `jbctl proc_set_debugged <pid>` (báo "Successfully marked proc ... as debugged") rồi chạy | vẫn chết |
| Khởi chạy ở trạng thái treo sẵn, đánh dấu xong mới thả (`SIGCONT`) — không còn khe thời gian | vẫn chết |
| `mmap(..., PROT_READ\|PROT_WRITE\|PROT_EXEC, MAP_PRIVATE\|MAP_ANON\|0x800)` trong chương trình tự viết, đã ký + đã đánh dấu | `Invalid argument` |

Kết luận: `MAP_JIT` bị từ chối cho mọi tiến trình không do hệ thống cấp quyền; chỉ WebKit mới chạy được wasm (đã kiểm bằng trang thử trong Safari: `add(20,22) = 42`). Muốn kiểm một đoạn wasm trên máy thì làm một trang HTML rồi mở bằng Safari, đừng cố chạy trong tiến trình của mình.

Mẫu bộ khởi chạy "treo sẵn → đánh dấu debug → thả" (dùng được cho việc khác, không mở được JIT):

```c
posix_spawnattr_setflags(&attr, 0x0080 /* POSIX_SPAWN_START_SUSPENDED */);
posix_spawnp(&pid, argv[1], NULL, &attr, &argv[1], environ);
/* chạy jbctl proc_set_debugged <pid> bằng fork/exec — system() bị cấm trên iOS */
kill(pid, SIGCONT); waitpid(pid, &st, 0);
```

## Đóng gói

Chỉ đóng gói **trong script build của workspace** mà `apelin_project_build` chạy; không tự tay `dpkg-deb` ngoài quy trình, không copy `.deb` vào dự án.

```bash
mkdir -p stage/Library/MobileSubstrate/DynamicLibraries stage/DEBIAN
cp build/Tweak.dylib stage/Library/MobileSubstrate/DynamicLibraries/
printf '{ Filter = { Bundles = ( "com.apple.springboard" ); }; }\n' > stage/Library/MobileSubstrate/DynamicLibraries/Tweak.plist
# stage/DEBIAN/control: Package/Name/Version/Architecture iphoneos-arm64/Description/Maintainer/Author/Section
dpkg-deb --root-owner-group -b stage out.deb     # chạy mobile, không phải root ⇒ bắt buộc --root-owner-group
```

Rồi `apelin_package_install` với artifact của build.

## Song song

- Dịch nhiều tệp: chạy **4** lệnh nền rồi `wait`; nhiều hơn 4 dễ bị kill vì RAM.
- Đọc/tìm/kiểm độc lập: 4–8 lệnh mỗi lượt công cụ.
- Trong lúc chờ link/đóng gói/CI: làm việc khác, đừng ngồi chờ.

## Lỗi thường gặp

| Hiện tượng | Nguyên nhân | Cách xử |
|---|---|---|
| `Killed: 9`, `exit 137` | chưa ký, hoặc ký `ldid -S` trơn | `ldid -S<plist>` với entitlements ở trên rồi chạy lại |
| `ld: library not found for -lsubstrate` | `-L` sai hoặc glob preboot rỗng | kiểm `LIB` bằng `ls` trước |
| `'system' is unavailable: not available on iOS` | SDK cấm `system()` | dùng `posix_spawnp` + `waitpid` |
| `Undefined symbols: _pthread_jit_write_protect_np` | hàm chỉ có trên arm64e, máy này arm64 | bỏ lời gọi, không cần cho arm64 |
| `mmap MAP_JIT: Invalid argument` | nhân không cấp JIT cho tiến trình thường | không có cách; xem mục JIT ở trên |
| `stat: invalid option -- '%'` | `stat` của GNU, không phải macOS | dùng `wc -c` |
| `file not found: Foundation.h` | thiếu `-isysroot` hoặc SDK sai | kiểm `SDK` |
| Swift `unable to load standard library` | thiếu `-sdk` | thêm `-sdk "$SDK"` |

## Hiệu lực

File này **thay** phần "Nothing here compiles until the user has set a toolchain up in Settings ▸ Toolchains" của skill `apelin-device-executables`: trên máy này câu đó sai, đã chứng minh bằng thực nghiệm. Quy tắc ký, entitlements và cách chạy của skill đó vẫn đúng và vẫn áp dụng.
