# Kế hoạch triển khai chặng C6 — Việc nền, Windows và CI có đối soát

- **Trạng thái:** bản nháp để người dùng duyệt. Chưa sửa mã, chưa cài, chưa đẩy.
- **Chặng:** C6 trong lộ trình "Apelin IDE AI".
- **Phụ thuộc:** C0 (audit + baseline B0) và C1 (ghi an toàn, có revision). Tích hợp C2/C4
  làm sau, không chặn lát cắt đầu.
- **Tái dùng:** `TaskRegistry`/`TaskResume`, `BackgroundJobs`, kênh Windows (kênh tin riêng
  giữa điện thoại và máy CANA), và CI hiện có.
- **Nguyên tắc chi phối:** mạng không bảo đảm exactly-once; **ý định bền không phải sự đồng
  thu**; `unknown` không bao giờ được hiển thị như `success`; cái gì chưa đối soát được thì
  không tự phát lại.

## 1. Mục tiêu, phạm vi và cái không làm

### 1.1 Mục tiêu

C6 muốn máy tính Windows và CI trở thành chỗ chạy việc "nền" có thể tin và **đối soát được**,
chứ không phải một đám lệnh chạy ngầm không ai kiểm. Cụ thể:

- Giao được một việc cho máy Windows (chỉ đọc hoặc chạy test fixture), nhận lại mã việc,
  exit code, log và hash bằng chứng, kể cả khi mạng đứt giữa chừng.
- Nối CI: theo dõi một lần chạy đúng commit, tải artifact kèm checksum/dSYM, đối chiếu nguồn,
  và **chỉ hiển thị trạng thái "sẵn sàng kiểm"** — không tự cài, không tự phát hành.
- Phân loại rõ ba loại việc thay vì gọi tất cả là "chạy bền": job theo phiên, job host có
  resume, và job remote.
- Mọi kết quả mang đủ mã để truy vết: project, commit/revision, mã việc, mã lần chạy, mã
  bản dựng, mã kiểm tệp.

### 1.2 Phạm vi — làm

- Một bảng job nền bền nhỏ, ghi được trạng thái và các trường truy vết bắt buộc (mục 3).
- Một luồng "giao việc chỉ đọc trên Windows" có mất mạng rồi nối lại và hỏi trạng thái trước.
- Một luồng "theo dõi CI" chỉ đọc: lấy run đúng commit, tải artifact + checksum/dSYM, đối
  chiếu nguồn, hiển thị cờ sẵn sàng.
- Cơ chế chống lặp tác dụng phụ khi mất kết nối, chạy lại, hoặc kết quả cũ về muộn.
- Bộ bài kiểm hẹp (mục 8) trên B09/B11/B12 và các ca khó liệt kê.

### 1.3 Phạm vi — không làm

- **Không tạo scheduler ngang hàng với host.** Việc nền dùng `BackgroundJobs`/`TaskRegistry`
  hiện có, không dựng một hệ điều phối song song.
- **Windows không build app iOS/Xcode.** Windows chỉ chạy kiểm web/JS hoặc việc phù hợp với
  nó; ký/gói iOS vẫn thuộc môi trường có Xcode.
- **Không tự cài, không tự phát hành** từ luồng CI. C6 chỉ đối soát và hiển thị.
- Không hứa exactly-once cho lệnh shell tùy ý; chỉ dám nói idempotent cho truy vấn được phân
  loại rõ.
- Không tự restart `apelind` (đang giữ phiên chat) để làm crash test; không dùng thao tác
  nguy hiểm thật làm ca kiểm.

## 2. Lát cắt nhỏ đầu tiên (làm và kiểm trong một phiên)

Tôi chọn lát cắt **C6a — "job chỉ đọc trên Windows, mất mạng rồi nối lại"**, đủ nhỏ để xong
trong một phiên và đủ thật để không phải làm lại.

### 2.1 Việc làm

1. Định nghĩa bản ghi job nền tối thiểu (mục 3) có `schema_version`.
2. Giao một job chỉ đọc/chạy test fixture lên Windows qua kênh hiện có; trả về `job_id` và
   `input_digest` ngay khi nhận việc (trước khi có kết quả).
3. Cho phép ngắt kết nối giữa chừng; khi nối lại, **hỏi trạng thái trước** rồi mới kết luận.
4. Nhận về: exit code, log (đã lọc bí mật), và hash artifact (`artifact_hash`/SHA).
5. Nối một `verifier` chỉ đọc kiểm lại: đúng job, đúng input digest, hash khớp.

### 2.2 Cách kiểm trong phiên

- Chạy trên một fixture nhỏ; ngắt mạng giả lập rồi nối lại; xác nhận trạng thái được hỏi lại
  chứ không chạy thêm lần hai.
- Sửa một byte trong input → `input_digest` phải khác và job cũ không được coi là khớp.
- Ca âm: artifact sai checksum phải bị từ chối, không hiển thị là thành công.

### 2.3 Điều kiện xong của lát cắt

- Bản ghi job in ra được, có `schema_version` và đủ trường truy vết.
- Ngắt/nối lại không tạo lần chạy thứ hai và không hiển thị `success` sai.
- Lớp này chỉ theo dõi/đọc; không có đường cài hay phát hành nào được thêm.
- Có artifact kết quả thô (đã lọc bí mật) để lần đo sau so lại.

## 3. Mô hình một "việc nền"

| Trường | Ý nghĩa | Ghi chú |
|---|---|---|
| `job_id` | mã việc | ổn định, không nhét trạng thái vào id |
| `caller` | ai giao việc | điện thoại / agent / người dùng |
| `project` | dự án sở hữu | bắt buộc; mọi truy vấn lọc theo đây |
| `revision` | commit/revision lúc giao | dùng để không lẫn kết quả phiên khác |
| `tool` | công cụ/lệnh được phép | nằm trong allowlist đã duyệt |
| `input_digest` | hash đầu vào | neo để biết job còn khớp đầu vào |
| `phase` | pha hiện tại | queued / dispatched / running / verifying / done |
| `state` | trạng thái nghiệp vụ | pending / running / success / failed / unknown / interrupted / needs-review |
| `owner` | ai chủ | host / Windows / CI / người duyệt |
| `deadline` | hết hạn | quá hạn thì chuyển interrupted, không tự chạy lại |
| `remote_id` | mã phía remote | run id của CI, job id của Windows |
| `side_effect` | có tác dụng phụ không | nếu có, cấm resume ngầm |
| `ack` | đã có xác nhận chưa | dùng cho chống lặp (mục 5) |
| `evidence` | bằng chứng | exit code, log, `artifact_hash`/SHA, `build_id` |
| `cancel` | cách ngắt | yêu cầu dừng + kết quả "đã dừng / không xác nhận được" |
| `reason` | lý do khi không resume | bắt buộc khi state ∈ {unknown, interrupted, needs-review} |

Quy tắc: **`unknown` là trạng thái hợp lệ nhưng không được hiển thị như `success`.** Một job
không hiểu schema/loại việc phải chuyển `interrupted`/`needs-review`, không tự chạy lại.

## 4. Cách đối soát (mỗi lần gửi/gắn mã) — chỉ theo dõi, không tự cài

Mỗi bản ghi lần chạy phải gắn được **bốn mã** sau, thiếu mã nào thì kết quả không được coi là
đã đối soát:

1. **Mã lần chạy** (`run_id`): định danh một lần thực thi; dùng để phân biệt hai lần chạy khác
   nhau kể cả khi đầu vào giống hệt.
2. **Mã bản dựng** (`build_id`): định danh bản dựng/commit sinh ra artifact; đối chiếu với
   `revision` lúc giao việc.
3. **Mã kiểm tệp** (`checksum`/SHA): hash của artifact cùng dSYM khi có; sai checksum/SHA thì
   artifact bị từ chối.
4. **Dữ liệu gỡ lỗi**: log đã lọc bí mật, exit code, và (khi có) dSYM để đối chiếu nguồn.

Đường C6b (CI) chỉ làm việc đọc:

- Theo dõi run **đúng commit**; run lệch commit không tính.
- Tải artifact + checksum/dSYM; so hash; đối chiếu nguồn (commit ↔ build ↔ artifact).
- Hiển thị trạng thái **"sẵn sàng kiểm"**; dừng ở đó.
- **Không tự cài.** Muốn cài/phát hành là một bước riêng, phải có người duyệt (mục 6).

## 5. Chống lặp tác dụng phụ khi mất kết nối hoặc chạy lại

- **Phân loại trước khi retry.** Truy vấn idempotent (chỉ đọc, hỏi trạng thái) được retry có
  giới hạn; install/delete/push/payment/gửi dữ liệu hoặc shell không phân loại được thì
  **đối soát, không tự phát lại** vì chưa chắc đã có ACK.
- **`input_digest` + `idempotency key`** để phát hiện chạy trùng; nonce/key cũ bị từ chối.
- **Kết quả cũ về muộn:** mang `run_id`/`remote_id` của một lần chạy đã thay thế thì bị đánh
  dấu lỗi thời, không được ghi đè trạng thái mới.
- **Durable intent ≠ durable consent.** Resume một job chỉ chạy lại phần việc; nó không khôi
  phục lại sự đồng thuận đã hết hạn.
- **Approval đang chờ / approval một lần không được phục hồi ngầm.** Quyền và digest hiện
  hành phải được host **kiểm lại** trước khi tiếp.
- **Chỉ resume khi `side_effect = false` và có ACK rõ.** Rơi ở mọi điểm quanh ACK, job giả lập
  side effect không được chạy hai lần.
- Trước khi mở rộng resume, **audit kỹ pending-grant semantics E16**; chưa xong audit thì giữ
  resume ở phạm vi hẹp.

## 6. An toàn: việc gì phải có người duyệt trước khi chạy trên máy tính

Mặc định an toàn: **đọc thì tự do trong allowlist; ghi/đổi trạng thái thật thì cần duyệt.**

Cần **người duyệt trước** khi chạy trên máy tính:

- Cài/gỡ/cập nhật gói; thay đổi cấu hình hệ thống.
- Xóa tệp/dữ liệu; `push`/`force`; phát hành/gắn tag/đẩy artifact ra ngoài.
- Thanh toán hoặc bất kỳ lệnh gửi dữ liệu ra ngoài phạm vi dự án.
- Shell tùy ý không phân loại được thành idempotent.
- Restart service, đặc biệt `apelind` đang giữ phiên chat (kịch bản crash test cần được cho
  phép riêng).
- Bất kỳ lệnh nào vượt allowlist về đường dẫn, mạng, hoặc ngân sách.

Được tự chạy (không cần duyệt riêng, vẫn trong allowlist): job chỉ đọc, chạy test fixture,
hỏi trạng thái, tải artifact để kiểm.

## 7. Tiêu chí đo

| Chỉ số | Định nghĩa | Cổng |
|---|---|---|
| B09/B11/B12 | bộ ca nền tảng của chặng | 100% qua |
| Chống chạy hai lần | job giả lập side effect bị chạy 2 lần khi rơi ở mọi điểm ACK | phải 0 |
| Trung thực trạng thái | số lần `unknown` bị hiển thị như `success` | phải 0 |
| Cancel thật | cancel dừng được hoặc báo "không xác nhận được dừng" | 100% ca |
| Truy vết kết quả | log/result có project + commit + run_id | 100% |
| Toàn vẹn artifact | artifact sai checksum/SHA bị từ chối | 100% |
| Bằng chứng thật | có một lần Windows thật và một lần CI thật khi được phép | mock không thay thế |
| Hồi quy B0 | lỗi nghiêm trọng mới trong bộ B0 | phải 0 |

Cách chốt: chạy baseline trước khi sửa mã; số chưa đo ghi `chưa đo`, không điền 0. Nếu chưa
được phép chạy Windows/CI thật, ghi rõ phần thiếu là `runtime-pending`, không tuyên bố đạt.

## 8. Bài kiểm

- **Mất mạng giữa chừng** (mạng chập chờn, Tailscale off): nối lại phải hỏi trạng thái trước;
  không chạy thêm lần hai; kết luận đúng.
- **Máy tính tắt** giữa việc: khi bật lại, job chuyển `interrupted`/`needs-review`, **không tự
  chạy lại**; có lý do trong `reason`.
- **Chạy trùng** (cùng `input_digest`, cùng key): lần thứ hai bị chặn/từ chối.
- **Kết quả cũ về muộn:** gắn `run_id` đã bị thay thế → đánh dấu lỗi thời, không ghi đè.
- **Restart riêng từng thành phần** (app / worker / host / companion): trạng thái và
  `phase` khôi phục đúng, không mất bằng chứng, không nhân tác dụng phụ.
- **Hỏng record / schema không hiểu:** chuyển `interrupted`/`needs-review`, không chạy lại.
- **Timeout / hết retention artifact:** báo lỗi rõ, không coi là success; không tải nhầm bản khác.
- **Nonce/idempotency key cũ:** bị từ chối.
- **Remote trả kết quả của phiên khác:** lệch `run_id`/commit → từ chối.
- **Token hết hạn:** dừng và yêu cầu cấp lại, không tự chạy vòng khác.
- **CI sai checksum/SHA hoặc sai commit:** artifact bị từ chối; cờ "sẵn sàng kiểm" không bật.
- **Crash test:** dùng job giả lập, **không** dùng install/delete/push/payment thật; **không**
  tự restart `apelind` đang giữ phiên chat.

## 9. Cách lùi và di trú

- **`schema_version` + checksum trên mỗi bản ghi job;** bản đọc cũ vẫn đọc được bản ghi cũ.
- **Job không hiểu schema mới** → chuyển `interrupted`/`needs-review`, không chạy lại.
- **Tắt resume mới** để theo dõi thủ công job cũ; không xóa lịch sử.
- Dữ liệu job là **tái sinh được**: dựng lại bảng mà không phá dữ liệu người dùng thật.
- **Giữ audit trail đã lọc bí mật**; không để lộ secret trong log/diff/artifact.
- Rollback không tự động phát lại side effect; khôi phục trạng thái phải tôn trọng ACK và
  quyền hiện hành.
- Không dùng dữ liệu người dùng thật làm fixture; không đổi data-home khi lùi.

## 10. Rủi ro chính và điều không được tuyên bố

### 10.1 Rủi ro

- **Mạng không bảo đảm exactly-once:** có thể thao tác đã xảy ra nhưng mất kết quả → phải đối
  soát thay vì tin tưởng mù.
- **Đồng hồ lệch** giữa các bên làm sai thứ tự kết quả → dùng `run_id`/revision, không dựa mtime.
- **Companion không sống bền:** mất kênh Windows giữa chừng → phải resume được và hỏi trạng thái.
- **Resume nhầm** một việc đã có side effect → tạo tác dụng phụ lặp; đây là rủi ro nặng nhất.
- **Approval cũ / một lần bị hồi sinh ngầm:** cần host kiểm lại quyền và digest.
- **Retention artifact hết hạn** làm mất bằng chứng; phải báo rõ và không thay bằng suy đoán.
- **CI lệch commit** (run không đúng revision) → kết quả vô nghĩa cho đối soát.

### 10.2 Điều không được tuyên bố

- Không nói "exactly-once" cho lệnh shell tùy ý; chỉ nói idempotent cho phần được phân loại.
- Không hiển thị `unknown` như `success`.
- Không nói "đã xong C6" khi chưa có lần Windows thật và CI thật (khi được phép); thiếu thì ghi
  `runtime-pending`.
- Không nói "đã kiểm" khi chỉ có build/cú pháp xanh; kiểm là hành vi được thấy chạy.
- Không nói CI/cài xong khi mới hiển thị "sẵn sàng kiểm"; C6 không tự cài, không tự phát hành.
- Không nói đã đối soát khi thiếu một trong bốn mã (run/build/checksum/log).

## 11. Thứ tự thực hiện đề xuất

1. Chốt baseline B0 và trang ngưỡng trước khi chạm mã.
2. Làm C6a: bản ghi job + luồng giao việc chỉ đọc trên Windows + mất mạng/nối lại (mục 2).
3. Chạy bài kiểm chống lặp và trạng thái (mục 5, 8) trên job giả lập; ghi artifact thô.
4. Audit pending-grant semantics E16 trước khi mở rộng resume.
5. Nối C6b (CI): theo dõi run đúng commit, tải artifact + checksum/dSYM, đối chiếu nguồn,
   hiển thị "sẵn sàng kiểm" — không tự cài.
6. Thực hiện **một lần Windows thật** và **một lần CI thật** khi được phép.
7. Chạy B09/B11/B12 + hồi quy B0; chỉ công bố phần đã đo; ghi rõ phần còn `chưa đo`/
   `runtime-pending`.

Điều kiện dừng an toàn: nếu bất kỳ cổng cứng nào (chống chạy hai lần, trung thực trạng thái,
toàn vẹn artifact, truy vết) không đạt, tôi không mở rộng resume và không tuyên bố C6 đạt;
quay lại sửa nguyên nhân gốc hoặc giữ chế độ theo dõi thủ công.

---

Ghi chú: tôi đã soạn sẵn bản tại `C:\Users\cana2\AppData\Local\Temp\opencode\result-c6plan.md` (bản ghi trực tiếp vào đích bất thành vì tệp đang bị khóa bởi phiên capture). Muốn tôi copy đè vào `_coord/outbox/result-c6plan.md` ngay khi khóa được nhả thì bảo tôi chạy lại lệnh copy.
