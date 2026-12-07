# Apelin — giao thức nối điện thoại với máy tính

Bản 1. Dùng chung cho hai phía: app trên điện thoại (Swift) và trợ thủ trên Windows
(`ApelinCompanion.ps1`). Mọi thay đổi phải sửa cả hai phía.

## 1. Tìm nhau (UDP)

Trợ thủ Windows mở UDP cổng **47779**, mỗi 2 giây gửi một gói quảng bá tới
`255.255.255.255:47779` (và địa chỉ quảng bá của từng card mạng):

```json
{"apelin":"computer","v":1,"id":"<guid ổn định của máy>","name":"DESKTOP-ABC","port":47778}
```

Điện thoại chỉ nghe, không hỏi. Máy tính không thấy được thì cũng nhập tay được địa chỉ IP.

## 2. Kênh tin (TCP 47778)

Điện thoại luôn là bên mở kết nối. Mỗi khung: 4 byte độ dài (big-endian) + JSON UTF-8.
Khung tối đa 16 MB.

### Bắt tay

Điện thoại → máy tính, một trong hai:

```json
{"t":"hello","v":1,"token":"<hex 32 byte>"}   // máy đã ghép đôi
{"t":"hello","v":1,"code":"123456"}            // lần ghép đôi đầu
```

Máy tính trả lời:

```json
{"t":"hello","ok":true,"token":"<hex 32 byte>","name":"DESKTOP-ABC","id":"<guid>"}
{"t":"hello","ok":false,"error":"mã ghép đôi sai"}
```

Ghép đôi bằng mã thì máy tính sinh token mới và trả về; điện thoại lưu lại.
Sai mã 5 lần liên tiếp trong 5 phút thì trợ thủ đổi mã mới.

### Sống

Điện thoại gửi `{"t":"ping"}` mỗi 15 giây; máy tính trả `{"t":"pong"}`.
Bên nào im lặng quá 45 giây thì bên kia đóng kết nối.

## 3. Việc điện thoại nhờ máy tính

```json
{"t":"req","id":"<uuid>","op":"exec","cmd":"dir","cwd":"C:\\","timeout":120}
```

Máy tính trả trong lúc chạy:

```json
{"t":"out","id":"<uuid>","text":"..."}                 // đầu ra, gộp stdout và stderr
{"t":"res","id":"<uuid>","ok":true,"code":0}           // xong
{"t":"res","id":"<uuid>","ok":false,"error":"..."}     // hỏng
```

Điện thoại huỷ: `{"t":"cancel","id":"<uuid>"}`.

Các `op`:

| op | tham số | trả lời |
|---|---|---|
| `exec` | `cmd`, `cwd` (tuỳ chọn), `timeout` (giây, mặc định 120, tối đa 3600) | `out`… rồi `res{ok,code}` |
| `job` | như `exec`, `timeout` tối đa 24 giờ | như `exec`; huỷ được |
| `list` | `path` (tương đối trong thư mục chia sẻ, hoặc tuyệt đối trong đó) | `res{ok,entries:[{name,dir,size,modified}]}` |
| `get` | `path` | `res{ok,size,name}` rồi `chunk`… rồi `eof` |
| `put` | `path`, `size` | điện thoại gửi `chunk`… `eof`, máy tính trả `res{ok,bytes}` |

`chunk`: `{"t":"chunk","id":"<uuid>","data":"<base64>"}` (mỗi khung ≤ 256 KB nhị phân)
`eof`: `{"t":"eof","id":"<uuid>"}`

Thư mục chia sẻ của trợ thủ: `%USERPROFILE%\Documents\Apelin`. `get`/`put`/`list`
không ra ngoài thư mục đó.

## 4. Việc máy tính nhờ điện thoại

Máy tính gửi bất cứ lúc nào trên kênh đang mở:

```json
{"t":"push","id":"<uuid>","op":"run","cmd":"ls"}
{"t":"push","id":"<uuid>","op":"info"}
{"t":"push","id":"<uuid>","op":"task","text":"<yêu cầu làm việc>","project":"<tên dự án, tuỳ chọn>"}
```

| op | tham số | trả lời |
|---|---|---|
| `run` | `cmd`, `timeout` (giây) | `res{ok,code,text}` |
| `info` | — | `res{ok,text}` với JSON: phiên bản app, iOS, tên các dự án |
| `task` | `text` (việc), `project` (tuỳ chọn) | `res{ok,accepted,chat}` ngay khi nhận, rồi `res{ok,text}` khi agent làm xong |

Việc khác: `res{ok:false,error:"unsupported"}`.

### Giao việc cho agent

`task` mở một phiên làm việc trên điện thoại với đúng nội dung `text` và để agent
làm; máy tính nhận hai lần trả lời cùng `id`:

```json
{"t":"res","id":"<uuid>","ok":true,"accepted":true,"chat":"<id phiên>"}
{"t":"res","id":"<uuid>","ok":true,"text":"<câu trả lời cuối của agent>"}
```

Không mở được phiên, hoặc agent dừng giữa lượt: `res{ok:false,error:"..."}`. Việc
đang chờ chỉ nằm trong bộ nhớ của app: tắt app giữa chừng thì máy tính chỉ thấy
kênh đóng, không có kết quả muộn.


## 5. An toàn

Chỉ trong cùng mạng Wi-Fi. Chỉ máy đã ghép đôi (có token) mới vào được; token so
sánh theo kiểu không lộ thời gian. Mã ghép đôi 6 số, hiện trên cửa sổ trợ thủ.
