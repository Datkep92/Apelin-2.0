# Trợ thủ Máy tính cho Apelin (Windows 10/11)

Tệp `ApelinCompanion.ps1` chạy được ngay, không phải cài thêm gì, không cần quyền quản trị.

1. Tải tệp `ApelinCompanion.ps1` về máy Windows (trong app Apelin, tab Máy tính, hoặc chép sang bằng cáp).
2. Bấm chuột phải tệp `ApelinCompanion.ps1` → **Run with PowerShell**.
3. Lần đầu Windows hỏi tường lửa → bấm **Allow** (cho phép).
4. Cửa sổ hiện **mã 6 số** → nhập mã đó vào app Apelin, điện thoại và máy tính cùng một mạng Wi-Fi.
5. Giữ cửa sổ mở trong lúc dùng; muốn nhờ điện thoại chạy lệnh thì gõ `push run <lệnh>` rồi Enter.
6. Tệp điện thoại gửi sang nằm trong thư mục `Documents\Apelin` của máy tính.

## Dùng bằng dòng lệnh (cho agent làm việc thay Sếp)

Ngoài màn Máy tính trong app, máy này còn có công cụ dòng lệnh `Scripts/computer.py`
nói cùng giao thức, để agent chạy lệnh và truyền tệp trên máy tính mà không cần
chạm vào màn hình app:

```bash
python3 Scripts/computer.py discover                      # nghe quảng bá
python3 Scripts/computer.py --host 192.168.1.20 pair --code 123456
python3 Scripts/computer.py run "dir C:\"                 # chạy lệnh, xem đầu ra
python3 Scripts/computer.py job "xong.ps1"                # việc dài
python3 Scripts/computer.py ls ""                          # thư mục chia sẻ
python3 Scripts/computer.py get notes.txt /tmp/notes.txt   # tải về
python3 Scripts/computer.py put /tmp/x.txt docs/x.txt      # gửi sang
python3 Scripts/computer.py info                           # máy đang nối là máy nào
python3 Scripts/computer.py forget                         # quên máy đã ghép đôi
```

Địa chỉ và token đã ghép đôi được lưu ở `~/Documents/.apelin-computer.json`
(quyền 0600, chỉ máy này đọc được), nên sau lần ghép đôi đầu chỉ cần chạy `run`.

Điều kiện: cửa sổ trợ thủ còn mở trên máy tính và hai máy cùng một mạng Wi-Fi;
mất Wi-Fi hoặc đóng cửa sổ thì lệnh đang chạy dừng. `run` chỉ chạy lệnh, mọi thao
tác ghi tệp nên nằm trong thư mục chia sẻ để `list`/`get`/`put` dùng lại được.

## Giao việc cho agent

1. Mở `ApelinCompanion.ps1` trên máy tính (chuột phải → **Run with PowerShell**) và giữ cửa sổ mở.
2. Ghép đôi một lần: nhập mã 6 số hiện trên cửa sổ vào app Apelin, tab **Máy tính**. Lần sau không phải nhập lại.
3. Điện thoại **đang mở app Apelin**, cùng một mạng Wi-Fi với máy tính.
4. Trong cửa sổ trợ thủ gõ `task <việc cần làm>` rồi Enter, ví dụ `task kiểm tra thư mục Documents giúp tôi`.
5. Dòng `Đã giao việc …` là đã gửi; tiếp theo là `Agent đã nhận việc (phiên …)`.
6. Chờ dòng `Kết quả việc …` rồi phần trả lời của agent in ngay bên dưới. Muốn xem còn việc nào chưa xong thì gõ `tasks`.

Việc đang chờ chỉ nằm trong bộ nhớ của app: tắt app, đóng kết nối hay mất Wi-Fi
giữa chừng thì việc đó mất, máy tính không nhận được kết quả muộn.
