# Dùng tối đa máy tính Windows CANA từ iPhone (công việc Apelin)

Cập nhật: 17/12/2026 22:47. Đọc cùng `computer-link` (skill) và
`Documents/Computers/HUONG-DAN.md` (trợ thủ).

## 1. Trạng thái thật lúc 22:46 ngày 17/12/2026

- **Tailscale ĐÃ THÔNG (17/12 22:41):** trước đó CANA để Tailscale ở `NoState`
  (chưa đăng nhập). Đã chạy `tailscale up --unattended --hostname=cana`, giờ
  `100.72.5.65` là CANA, `100.103.84.68` là iPhone, cả hai cùng tài khoản. Kênh
  lệnh qua Tailscale đạt 0,01 s — dùng được ngoài nhà.
- **SSH đã bật (17/12 22:45):** OpenSSH Server cài qua `Add-WindowsCapability`
  (dịch vụ `sshd` Running/Automatic, cổng 22 mở cả IPv4 lẫn IPv6). Đăng nhập
  bằng khoá ed25519 của iPhone, đã thêm vào
  `%ProgramData%\ssh\administrators_authorized_keys` với ACL Administrators+SYSTEM
  — `ssh cana2@100.72.5.65` vào được không cần mật khẩu.
- **Nối được qua Wi-Fi nhà:** `computer.py discover` thấy CANA tại 192.168.1.4:47778
  (id `54976252-609f-44a0-8afd-d003d4466053`). Lệnh, giao việc, chờ, lấy kết quả
  đều **chạy thật** trên CANA qua địa chỉ này.
- Dùng: `--host 100.72.5.65` khi đi ngoài, `--host 192.168.1.4` khi cùng Wi-Fi.

Nếu `discover` bắt được máy (cùng Wi-Fi) hoặc địa chỉ đổi, ghép đôi lại bằng mã 6
số (gõ `ma` trong cửa sổ trợ thủ): `computer.py --host <ip> pair --code <mã>`.
Địa chỉ/token đã ghép nằm ở `~/Documents/.apelin-computer.json` (host 100.72.5.65,
tên CANA) — dùng chung mọi dự án. **Không sửa/xoá tệp này** trừ khi ghép đôi lại.

## 2. Cách dùng kênh lệnh (đã có: `Scripts/computer.py`)

```bash
python3 Scripts/computer.py info                       # kiểm nối + OS
python3 Scripts/computer.py run "dir C:\\"              # lệnh ngắn (≤ ~1 phút)
python3 Scripts/computer.py job "lệnh dài"              # giữ kết nối, xem dòng chảy ra
python3 Scripts/computer.py ls ""                       # thư mục chia sẻ
python3 Scripts/computer.py put <tệp> <đường_dẫn>       # gửi sang
python3 Scripts/computer.py get <đường_dẫn> <tệp>       # tải về
```

Gốc thư mục chia sẻ trên máy tính: `%USERPROFILE%\Documents\Apelin`
(đường dẫn tương đối trong lệnh `ls/get/put` tính từ đây).

**Lưu ý về độ bền:** `run`/`job` chạy trong cửa sổ trợ thủ và gắn với kết nối
socket; mất kết nối (Wi-Fi/Tailscale, khóa máy, app ngủ) là dừng giữa chừng.
Vì vậy việc lâu dùng cách **chạy nền + tệp kết quả** qua `Scripts/cana.py`.

## 3. Tiện ích `Scripts/cana.py` (gửi .ps1 → chạy nền → lấy kết quả)

```bash
python3 Scripts/cana.py check              # thử nối nhanh 6 giây
python3 Scripts/cana.py sysinfo            # liệt kê máy có gì (python/node/git/winget/GPU/RAM/CPU/ổ)
python3 Scripts/cana.py hand viec.ps1      # gửi scripts lên jobs/viec.ps1, chạy nền, log vào jobs/viec.log
python3 Scripts/cana.py wait viec          # chờ tới khi có jobs/viec.done rồi in log
python3 Scripts/cana.py result viec        # in log (20 KB cuối) + exit code
python3 Scripts/cana.py lsjobs             # xem các việc đã giao
```

- Tệp kết quả trên máy tính: `Documents\Apelin\jobs\<tên>.ps1`, `.run.ps1`,
  `.log` (nhật ký, UTF-8), `.done` (nội dung `exit=<mã>`).
- Tệp cục bộ tải về (khi dùng `result --save DIR`) nằm ở DIR; mặc định `/tmp`.
- Chạy nền bằng `start "" /b powershell -File …\jobs\<tên>.run.ps1` → lệnh
  `run` trả về ngay; việc chạy tiếp kể cả khi điện thoại mất kết nối.
- **Chưa kiểm trên CANA thật** (máy không tới được lúc 20:10). Lần đầu nối lại:
  chạy `check` → `sysinfo` → thử `hand` một script nhỏ ghi `"xin chao"` rồi
  `wait`, ghi lại kết quả ở mục 6.

## 4. Nên giao việc gì cho CANA (khi nối được)

Việc nặng/chạy lâu, việc cần Windows:
- Chạy lâu: tải/cài bằng winget, tải tệp lớn, nén/giải nén, chuyển mã, quét ổ.
- Kiểm web bằng trình duyệt thật trên Windows: mở trang, chụp màn hình, chạy
  JS kiểm tra (headless Chrome/Edge nếu có, hoặc Playwright/Puppeteer), đo tốc
  độ, kiểm layout, thử tải hồ sơ lớn.
- Sinh/tải tệp lớn rồi `get` về iPhone (dùng thư mục `jobs` hoặc thư mục chung).
- Kiểm tương thích PowerShell/Windows của script dùng trong bootstrap/công cụ.
- Truy cập tệp/bộ nhớ đệm/trình duyệt trên máy tính khi Sếp cho phép.

Không nên/không làm được:
- **Không build app iOS** (không có Xcode; app Apelin build bằng CI macOS).
- **Không dùng agent CLI trên Windows** cho việc của Apelin (đã chốt: không dùng được);
  máy tính chỉ là nơi chạy lệnh/script do agent này viết.
- Không thao tác xoá/ghi đè/cài đặt trên máy tính nếu Sếp chưa đồng ý rõ.

## 5. Giới hạn & an toàn

- Không có kênh nào thì báo Sếp việc cần làm (bật máy/Tailscale/trợ thủ), không
  đoán mã, không thử mò.
- Tệp ghi trên máy tính nên nằm trong `Documents\Apelin\` để còn `ls/get/put`.
- Mọi script gửi sang nên tự ghi log UTF-8 (`*>> $log`) và trả exit code; tránh
  chờ nhập bàn phím.

## 6. Nhật ký kiểm thật (ghi thêm mỗi lần thử)

- 17/12/2026 22:14–22:21 — **nối được qua Wi-Fi nhà (192.168.1.4:47778)**.
  `cana.py --host 192.168.1.4 check` đạt 0,01 s; `sysinfo` ra Windows
  10.0.26200.9711, Python 3.12.10, Node v24.16.0, Git 2.54, winget 1.29, GPU Intel
  Iris Xe, RAM 7,7 GB, i5-1135G7, trống ổ C 17,5 / D 61 / E 55,8 / F 3,7 GB.
  Giao việc thật ba lần: `hello` (đạt, 22:16:53→55), `tiengviet` (đạt nhưng chữ
  Việt bị sai mã), `tiengviet2` (đạt, chữ Việt đúng: "Xin chào, đây là CANA.",
  Python 3.12.10). Sửa `cana.py`: thêm `--host`, script gửi kèm BOM cho Windows đọc
  UTF-8, log ghi một kiểu UTF-8, hàm đọc log chịu được log cũ trộn UTF-8/UTF-16LE.
  Qua Tailscale 100.72.5.65 vẫn timeout (~30 s).
- 17/12/2026 20:07–20:10 — `computer.py info` timeout; `discover` rỗng; TCP
  100.72.5.65 (47778/445/3389/135) và 192.168.1.4:47778 đều timeout. Tailscale
  trên iPhone có tiến trình. Chưa nối được → chưa thử `cana.py hand`. 
- 22/11/2026 (cũ, theo memory): `ApelinAwake.cmd on` từ xa chạy tốt; gói đánh
  thức không làm máy tỉnh vì thiếu BIOS WoWLAN.
