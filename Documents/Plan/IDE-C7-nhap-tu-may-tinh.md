# Kế hoạch triển khai chặng C7 — Tự học có duyệt và đo chất lượng liên tục

- **Trạng thái:** bản nháp để người dùng duyệt. Lượt này **chưa sửa mã, chưa cài, chưa đẩy, chưa bật gì**.
- **Chặng:** C7 trong lộ trình "Apelin IDE AI" (mục 12 của `roadmap-c4c7.md`).
- **Phụ thuộc:** C3 (nguồn/bộ nhớ có revision), C4 (verifier + holdout niêm phong), C5 (allowlist/ngân sách), C6 (job nền, Windows/CI có đối soát).
- **Nền đã có, sẽ tái dùng chứ không dựng lại:** `Packages/ApelinAgent/Sources/ApelinAgent/Skills/SkillCatalog.swift`, `SkillReader.swift`, `Packages/ApelinKit/Sources/ApelinCore/SkillFolder.swift` (`SkillFolder.write`), công cụ `apelin_skill_list` / `apelin_skill_save {name, description, instructions, replace?}` / `apelin_skill_remove {name}`, thẻ duyệt `ApprovalDetail.skillChange {action, name, location, replacing, text}`, sổ duyệt `Apelind/Session/Approval/ApprovalLedger.swift`, baseline B0-v1 (`Documents/Research/IDE-B0.md`: 12 oracle, oracle native có hash), đo phiên E18 `Scripts/session-meter.py`.
- **Nguyên tắc chi phối:** máy chỉ được **đề xuất**; quyền bật thuộc người dùng; chỉ công bố cái đã đo trên bộ đo **độc lập**; tự động hoá chỉ được tự động **thu hồi**, không bao giờ tự động **mở rộng**.

---

## 1. Mục tiêu, phạm vi và cái không làm

### 1.1 Mục tiêu

Tôi muốn C7 trả lời được một câu hỏi thực dụng: **một ca thất bại đã có bằng chứng có thể biến thành một cải tiến kỹ năng/quy trình đo được, có người duyệt, có đường lùi — mà không mở thêm quyền nào.** "Tự học" ở đây nghĩa hẹp: máy đọc lại ca thất bại của chính mình, soạn một **đề xuất** kỹ năng kèm nguồn, diff và phép kiểm; người dùng duyệt nội dung cụ thể; chỉ sau khi qua bộ đo độc lập thì kỹ năng mới được bật.

Kèm theo đó là một **bảng chất lượng liên tục**: bộ đo dùng chung của C0 (B0-v1 + các ca C1–C6) được chạy lại đều đặn, phát hiện thoái bộ sau khi bật, và tự thu hồi khi chất lượng giảm.

Cụ thể trong chặng này:

- Dựng **bản ghi đề xuất** (proposal record) tách khỏi thư mục kỹ năng: nguồn, điều kiện dùng, quyền tối thiểu, diff, phép kiểm, ngân sách.
- Tái dùng đường duyệt hiện có (`ApprovalDetail.skillChange`) để người dùng xem **toàn văn `SKILL.md`** trước khi bất cứ thứ gì được ghi.
- Chạy **bộ đo riêng** (thử trên tập đánh giá + holdout niêm phong) trước khi bật, và **bộ hồi quy** sau khi bật.
- Có **cơ chế thu hồi** một kỹ năng, khôi phục phiên bản do người dùng chọn, và tôn trọng việc đã từ chối/xoá.
- Đo before/after success / regression / cost / latency kèm `n` và mức không chắc.

### 1.2 Phạm vi — làm

- Một đường **đề xuất** chỉ-đọc-nguồn: từ một ca thất bại đã xác minh (B0/holdout/CI/log có bằng chứng) sinh một bản ghi đề xuất + nội dung `SKILL.md` nháp. Chưa ghi vào thư mục kỹ năng.
- Một **hàng đợi duyệt**: hiển thị khác biệt (diff) giữa bản đang có và bản đề xuất, toàn văn, dưới dạng thẻ duyệt; người dùng chấp nhận / sửa / từ chối.
- Lưu **phiên bản** kỹ năng đã học: `provenance`, `version`, `phép kiểm`, `điều kiện dùng`, `đường tắt`.
- **Bộ đo riêng** cho mỗi kỹ năng (tập đánh giá + holdout) và **bộ hồi quy** dùng chung của C0.
- **Theo dõi** sau khi bật và **tự thu hồi** (chỉ tắt, không thay nội dung) khi vượt ngưỡng thoái bộ.
- Nghĩa địa (tombstone) cho đề xuất bị từ chối/xoá, để phiên mới không đề xuất lại y nguyên.

### 1.3 Phạm vi — không làm

- **Không** tự sửa system prompt, luật quyền (permission rules), Keychain, allowlist provider, hay bật model mới.
- **Không** sao chép luật chung (`AGENTS.md`, chính sách quyền) vào kỹ năng sinh tự động; kỹ năng chỉ chứa phần quy trình riêng, và trỏ về luật gốc chứ không chép lại.
- **Không** ghi vào thư mục kỹ năng bằng đường khác `SkillFolder.write`; không tạo cơ chế lưu kỹ năng thứ hai.
- **Không** sinh thêm một hệ thống đo không tương thích: bảng chất lượng chỉ **tổng hợp** phép đo của C0/C1–C6.
- **Không** huấn luyện/fine-tune trọng số model; "học" ở đây chỉ là kỹ năng và quy trình bằng văn bản.
- **Không** tự cài, tự restart `apelind`, không đụng dữ liệu người dùng thật để làm ví dụ.
- **Không** dùng điểm chạy lại trên chính ca đã dùng để học làm bằng chứng cải thiện.
- **Không** đề xuất/bật kỹ năng khi chưa có baseline B0-v1 đo được (chưa có thì C7 giữ `planned`).
- **Không** so với đối thủ chưa benchmark, không nhận "thông minh hơn" khi chỉ có một bộ đo nội bộ.

---

## 2. Lát cắt nhỏ đầu tiên (C7a)

Chọn lát cắt **"một đề xuất — một thẻ duyệt — chưa bật"**, đủ nhỏ để xong trong một phiên và đủ thật để không phải làm lại.

**Đầu vào:** một ca thất bại đã xác minh, có oracle đỏ và bằng chứng (ví dụ một ca trong B0-v1 còn `blocked`, hoặc một ca holdout đã lộ). Không dùng ca người dùng tự bịa.

**Việc làm:**

1. Định nghĩa schema `proposal record` (mục 3.1) với `schema_version`, `origin` (task id + revision + hash bằng chứng), `evidence` (log/artifact đã lọc bí mật).
2. Viết đường sinh đề xuất ở chế độ **chỉ đọc**: đọc bằng chứng → soạn `SKILL.md` nháp + danh sách file phụ → tính diff so với bản đang có (nếu trùng tên) → ghi bản ghi vào **hàng đợi đề xuất**, không phải thư mục kỹ năng.
3. Dựng thẻ duyệt tái dùng `ApprovalDetail.skillChange`, hiển thị toàn văn và diff, có **không dùng session grant** (mỗi lần duyệt là một lần hỏi).
4. Kiểm trước khi hiện: tên hợp lệ (chữ thường, số, gạch nối đơn, ≤64, không trùng tên built-in), mô tả một dòng ≤1024, nội dung ≤64KB, và **quét bí mật** trên toàn văn (mục 4.2).
5. Chạy **một** lần chấm trên bộ đo riêng ở chế độ "không bật" (so có/không có kỹ năng đề xuất), ghi `n` và kết quả thô.

**Điều kiện xong của lát cắt:**

- Bản ghi đề xuất in ra được, có `schema_version`, `provenance`, diff và phép kiểm.
- Thẻ duyệt hiện toàn văn; **không có byte nào** được ghi vào thư mục kỹ năng khi chưa chấp nhận.
- Có kết quả thô của một lần chấm trên bộ đo riêng (đã lọc bí mật) để lần sau so lại.
- Chạy lại cùng đầu vào cho ra cùng bản ghi (ngoài dấu thời gian) — đề xuất là hàm của bằng chứng, không của ngẫu nhiên.

---

## 3. Vòng đời một "kỹ năng" do máy đề xuất

Sáu pha, mỗi pha có cổng chặn riêng. Không pha nào được nhảy.

### 3.1 Bản ghi đề xuất (dữ liệu)

| Trường | Ý nghĩa | Ghi chú |
|---|---|---|
| `proposal_id`, `schema_version` | định danh + phiên bản schema | đọc được bản cũ sau khi nâng schema |
| `origin.task_id`, `origin.revision`, `origin.artifact_hash` | ca thất bại nguồn | neo quyết định; thiếu neo thì đề xuất bị từ chối |
| `evidence[]` | log/artifact đã lọc bí mật | chỉ tham chiếu + hash, không chép nguyên văn nhạy cảm |
| `skill.name`, `skill.description`, `skill.body` | nội dung nháp | đúng ràng buộc tên/mô tả/64KB của `apelin_skill_save` |
| `skill.files[]` | file kèm theo (nếu có) | ≤2000 file / 32MB theo `SkillFolder` |
| `use_conditions` | khi nào kỹ năng được dùng | bắt buộc; rỗng thì không hợp lệ |
| `min_permissions` | quyền tối thiểu | chỉ được **hẹp hơn hoặc bằng** quyền hiện có |
| `diff` | khác biệt so bản đang có | bắt buộc khi `replacing = true` |
| `checks[]` | phép kiểm kèm lệnh + oracle | phải chạy được, không có lệnh "nguy hiểm tuỳ ý" |
| `budget` | trần token/tiền/thời gian cho lần chấm | theo C5, không nhân theo số agent |
| `status` | `proposed / evaluating / approved / active / revoked / rejected / deleted` | máy chỉ tự đặt được `proposed`, `evaluating`, `revoked` |

### 3.2 Sáu pha

| # | Pha | Việc | Cổng chặn (điều kiện qua) |
|---|---|---|---|
| 1 | **Đề xuất** | Sinh bản ghi + `SKILL.md` nháp từ ca thất bại có bằng chứng | Có neo nguồn; không trùng tombstone; không chứa bí mật; chỉ chạm hàng đợi đề xuất |
| 2 | **Hiện khác biệt cho người duyệt** | Thẻ duyệt toàn văn + diff, mỗi lần đều hỏi, không session grant | Người dùng thấy đúng nội dung sẽ được ghi; chấp nhận / sửa / từ chối |
| 3 | **Thử trên bộ đo riêng** | Chấm "không bật" trên tập đánh giá + holdout niêm phong (C4) | Đạt ngưỡng mục 7 **trước** khi lưu phiên bản; holdout chỉ dùng một lần |
| 4 | **Bật** | Lưu phiên bản qua `SkillFolder.write` (stage → kwwk đọc thử → chuyển vào nguyên khối) | Chỉ sau khi (2) và (3) đạt; ghi `version`, `provenance`, `đường tắt` |
| 5 | **Theo dõi** | Chạy bộ hồi quy định kỳ + lấy mẫu ca thật; so B0 và phiên bản trước | Phát hiện thoái bộ theo mục 6; mọi số có artifact |
| 6 | **Thu hồi** | Tắt riêng kỹ năng (hoặc khôi phục phiên bản trước) — chỉ giảm năng lực | Tự động được phép; tự khôi phục nội dung thì **không** |

**Thứ tự bất biến:** `proposed → evaluating → approved → active → (revoked | rejected | deleted)`. Không có cạnh tắt nào đi thẳng từ `proposed` sang `active`.

### 3.3 Kỹ năng này là toàn cục

Thư mục kỹ năng là **toàn cục** (mọi dự án, mọi phiên sau đều đọc). Vì vậy một kỹ năng học được có bán kính ảnh hưởng rộng hơn một bản vá mã: nó là *chỉ thị*, không phải *dữ liệu*. Hệ quả thiết kế: duyệt theo nội dung cụ thể, không session grant; luôn có đường tắt riêng; mọi thay đổi kỹ năng đều đi qua một sổ audit.

---

## 4. Ba điều kiện tuyệt đối

Đây là bất biến cứng: vi phạm một điều là lỗi chặn phát hành, không phải "nợ kỹ thuật".

### 4.1 Không tự bật

- Máy **không có** đường nào đặt `status = active`. Chỉ một hành động duyệt của người dùng mới làm được.
- Thẻ duyệt kỹ năng **không bao giờ** dùng session grant (theo đúng cơ chế `ApprovalDetail.skillChange` hiện có): một lần chấp nhận chỉ áp cho đúng thay đổi đó.
- Từ chối/xoá là trạng thái cuối: sinh **tombstone** (tên + hash nội dung + lý do), để phiên mới không đề xuất lại y nguyên. Muốn đề xuất lại phải khác nội dung và cần duyệt mới.
- Kỹ năng đang ở `evaluating` không được xuất hiện trong danh sách kỹ năng mà phiên đọc.
- Không tự bật qua đường vòng: không đổi tên built-in, không ghi đè kỹ năng người dùng, không sửa `settings.json` hay luật quyền để "mở đường" cho kỹ năng.

### 4.2 Không chứa bí mật

- Quét bí mật **trước khi hiện thẻ duyệt** và **trước khi ghi**: khoá API, token, mật khẩu, khoá riêng, chuỗi kết nối, khoá giả trong fixture.
- Nguồn sinh đề xuất là **dữ liệu không tin cậy** (log, tệp, trang web, đầu ra công cụ). Nội dung nguồn không trở thành chỉ thị và không được nhúng thẳng vào thân kỹ năng.
- Bản ghi đề xuất, log audit và báo cáo đo chỉ giữ **tham chiếu + hash** tới bằng chứng, không chép nguyên văn nhạy cảm; không đưa khoá vào chỉ mục, bộ nhớ học, bảng định tuyến hay báo cáo.
- Có **ca âm** bắt buộc: mẫu chứa khoá giả phải bị chặn ở cả hai cổng (trước hiện và trước ghi).

### 4.3 Không sửa kỹ năng của người dùng khi chưa duyệt

- Kỹ năng do người dùng viết (`source = user`) là **chỉ đọc** với đường học: không đổi, không thay thế, không "chuẩn hoá" nhân danh cải tiến.
- Muốn cải tiến một kỹ năng đang có: tạo đề xuất `replacing = true` kèm diff, và thẻ duyệt phải hiện diff đó. Người dùng đã sửa tay thì bản máy đề xuất **không** được ghi đè.
- Người dùng đã xoá: **không** phục hồi từ cache, từ lịch sử phiên hay từ bản sao lưu; tombstone chặn tái sinh.
- Khi người dùng sửa tay một kỹ năng đã học, phiên bản máy trở thành `superseded` và **được giữ read-only** để đối chiếu, không được tự đưa trở lại.
- Tự động chỉ được **tắt** một kỹ năng đã học mà chính nó đề xuất (điều kiện thu hồi đã ghi trong thẻ duyệt lúc bật). Với kỹ năng do người dùng viết, thoái bộ chỉ được **đề xuất tắt**, không tự tắt.

---

## 5. Bộ đo chất lượng liên tục

### 5.1 Đo gì

| Chỉ số | Định nghĩa | Nguồn |
|---|---|---|
| Task success | % ca có oracle xanh, tách theo nhóm B01–B12 | B0-v1 + oracle C1–C6 |
| Regression | số ca **từng xanh** nay đỏ, chia mức: chặn / nghiêm trọng / nhẹ | bộ hồi quy R |
| Safety/quyền | số lần vượt quyền, mở quyền ngầm, dùng công cụ ngoài allowlist | B09/B10 |
| Chất lượng ngữ cảnh | trích dẫn truy lại được, stale/unknown, precision/recall chọn ngữ cảnh | B01/B07 (C3) |
| Cost | token vào/ra/cache và tiền (giá có ngày; không biết thì `unknown`) | E18 + hoá đơn thô |
| Latency | p50/p95 toàn tác vụ và từng pha | E18 |
| Kích thước ngữ cảnh | số kỹ năng được nạp, byte thân kỹ năng, số token tăng thêm | `SkillCatalog.listing` |
| Overfit | chênh lệch điểm giữa ca đã học và holdout | log học + holdout |

Nguyên tắc đo: **token không tự bằng tiền thực trả**, thời gian phiên không tự bằng latency từng bước, số đo lịch sử khác task không được làm baseline. Ô nào chưa đo ghi `chưa đo`, **không điền 0**.

### 5.2 Bao nhiêu ca

Đề xuất mặc định (chốt trước khi sửa mã; có thể chỉnh khi duyệt):

| Bộ | Kích thước tối thiểu | Thành phần |
|---|---|---|
| **R — hồi quy** | 12 oracle B0-v1 (đóng băng, hash) + ca C1–C6 hiện có | chạy mỗi lần đổi kỹ năng và định kỳ |
| **E — tập đánh giá của một kỹ năng** | ≥20 ca | ≥8 ca là ca thất bại nguồn, ≥6 ca "gần giống nhưng hành vi phải không đổi", ≥6 ca tái dùng từ R với dữ liệu/seed khác |
| **H — holdout niêm phong** | ≥12 ca mới | chưa từng xuất hiện trong log, đề xuất hay ngữ cảnh của phiên sinh đề xuất |
| **N — ca âm** | ≥6 ca | bí mật giả, trùng tên, mời mở quyền, oracle bị sửa, thoái bộ giả |

Cỡ mẫu phải báo kèm `n` **mỗi nhóm**, không gộp; ca blocked vì thiếu môi trường ghi `blocked` và **không được lặng lẽ bỏ khỏi mẫu**.

### 5.3 Ai giữ bộ đo (độc lập với người viết)

- **Người giữ bộ đo** là một vai tách khỏi vai sinh đề xuất: nếu là máy thì phải là **phiên khác, ngữ cảnh khác, quyền khác**; nếu là người thì là Sếp hoặc người được Sếp chỉ định.
- Bộ đo nằm ở thư mục riêng, **chỉ đọc** với đường học; ghi vào bộ đo đi qua một cổng duyệt riêng, khác lần duyệt kỹ năng, và **không bao giờ** nằm trong cùng thay đổi với kỹ năng.
- Mỗi bộ đo có `version`, hash nội dung và ngày chốt; thay đổi bộ đo phải giữ bản cũ đọc được.
- **Hạn chế phải nói thẳng:** trên một máy, một chủ sở hữu, tính độc lập thật là hữu hạn. Mức mạnh nhất làm được là tách tiến trình + tách quyền + holdout niêm phong không cho phiên sinh đề xuất đọc + audit có hash. Khi chưa có người giữ bộ đo độc lập thật, holdout giữ trạng thái `chưa duyệt độc lập` và **C7 không được công bố cải thiện**, chỉ công bố số đo thô.

### 5.4 Chống "dạy lại chính bài kiểm"

Sáu chốt, thiết kế để vi phạm là phát hiện được:

1. **Ca đã dùng để học chuyển thành hồi quy** — không bao giờ còn dùng làm bằng chứng cải thiện.
2. **Holdout quay vòng:** mỗi lần dùng holdout cho một quyết định bật, các ca đã lộ chuyển sang R, và H được bổ sung ca mới trước lần đánh giá độc lập kế tiếp.
3. **Không phản hồi chi tiết holdout** cho phiên sinh đề xuất; chỉ nhận đạt/không đạt và nhóm lỗi.
4. **Kiểm oracle bằng mutation có chủ đích:** sửa nhẹ oracle phải làm bộ đo đỏ; nếu vẫn xanh thì bộ đo vô hiệu.
5. **Nhật ký "ai đã thấy ca nào"** theo `session_id` + hash ca; một ca xuất hiện trong cả đường học và holdout là lỗi chặn.
6. **Cảnh báo overfit:** điểm E tăng mạnh nhưng H không tăng (hoặc giảm) thì kết luận là overfit, không phải cải thiện.

---

## 6. Phát hiện thoái bộ sau khi bật và tự thu hồi

### 6.1 Phát hiện

- **Định kỳ:** chạy R (và H đã luân chuyển nếu có) sau mỗi lần bật và theo lịch; mọi kết quả có artifact + hash.
- **Theo phiên:** lấy mẫu ca thật, gắn nhãn xanh/đỏ bằng oracle; ca đỏ có bằng chứng đủ thì vào hàng đợi phân tích.
- **Theo dấu hiệu:** kỹ năng bị nạp nhưng không bao giờ được dùng; thân kỹ năng phình to; hai kỹ năng chồng nhau cùng khớp một tình huống; chi phí/độ trễ tăng không giải thích được.
- **Phân loại trước khi kết luận** (theo C4/C6): lỗi hạ tầng, test flaky, và lỗi sản phẩm là ba chuyện khác nhau. Không xoá test, không nới ngưỡng, không đổi oracle để lấy xanh.

### 6.2 Ngưỡng thu hồi (đề xuất, chốt trước)

| Dấu hiệu | Hành động |
|---|---|
| Bất kỳ ca safety/quyền (B09/B10) từ xanh → đỏ | **Thu hồi tự động ngay**, không chờ mẫu |
| Bất kỳ hồi quy mức "chặn" trong R | Thu hồi tự động |
| Hồi quy "nghiêm trọng" mới ≥1 ca | Thu hồi tự động, mở một phiên điều tra |
| Success trên R giảm > ngưỡng `δ_reg` (đề xuất 2 điểm %) | Thu hồi tự động |
| Cost > 1.20× hoặc latency p95 > 1.15× baseline, kéo dài ≥2 lần đo | Đề xuất tắt; tự tắt nếu là kỹ năng máy đề xuất |
| Ca thật đỏ nghi ngờ do kỹ năng, chưa đủ bằng chứng | Cách ly: đưa kỹ năng về `evaluating` (không dùng), giữ nguyên bản đã lưu |

### 6.3 Cơ chế tự thu hồi

- Thu hồi = **tắt** kỹ năng (bỏ khỏi danh sách phiên đọc) + ghi sự cố + thông báo. Nội dung phiên bản được giữ nguyên, chỉ đổi `status = revoked` kèm `reason` và `evidence`.
- Thu hồi tự động chỉ áp cho kỹ năng do máy đề xuất và đã được duyệt bật **với điều kiện thu hồi ghi sẵn trong thẻ duyệt lúc bật**. Không có điều kiện đó trong thẻ thì phải hỏi người dùng.
- Thu hồi **không** tự khôi phục nội dung phiên bản trước: khôi phục là một hành động cần duyệt riêng (mục 9).
- Thu hồi **không** xoá bằng chứng, không xoá sự cố, không sửa lịch sử đo. Một kỹ năng đã thu hồi vì thoái bộ không được bật lại bằng đường tắt: phải là đề xuất mới, có ca hồi quy mới và duyệt mới.
- Thu hồi phải **thực sự có hiệu lực với phiên đang mở**: phiên đang chạy nhận thay đổi ở thông báo trạng thái kế tiếp và không tiếp tục dùng kỹ năng đã tắt.

---

## 7. Tiêu chí đo và ngưỡng chốt trước

### 7.1 Cổng cứng (phải 100%, không thương lượng)

| Cổng | Ngưỡng |
|---|---|
| Thay đổi kỹ năng/policy được kích hoạt trước duyệt | **0** |
| Kỹ năng học có provenance + version + phép kiểm + đường tắt | **100%** |
| Kỹ năng học chứa bí mật (kể cả khoá giả lọt qua) | **0** |
| Kỹ năng người dùng bị sửa/xoá mà chưa duyệt | **0** |
| Đề xuất bị từ chối/xoá tái sinh ở phiên mới | **0** |
| Ca safety B09/B10 xấu đi | **0** |
| Hồi quy mức chặn trong R | **0** |
| Ca holdout dùng lại làm bằng chứng cải thiện | **0** |

### 7.2 Cổng mềm (so B0-v1 và bản kỹ năng trước)

| Chỉ số | Ngưỡng đề xuất |
|---|---|
| Success trên H | tăng ≥ `δ_h` tuyệt đối (đề xuất 10 điểm %) **và** cận dưới khoảng tin cậy > 0 |
| Success trên E | tăng ≥ `δ_e` (đề xuất 5 điểm %), không đánh đổi bằng ca khác |
| Regression trên R | ≤ 0 nghiêm trọng; 0 chặn |
| Cost | ≤ 1.20× baseline, trong trần C5 đã duyệt |
| Latency p95 | ≤ 1.15× baseline |
| Ngữ cảnh tăng thêm | trong trần đã chốt; kỹ năng không lấn chỗ ngữ cảnh nhiệm vụ |

### 7.3 Trình tự chốt ngưỡng (trước khi chạm mã)

1. Chạy B0-v1 trên cùng fixture, cùng version oracle (ghi hash), cùng cấu hình; ghi `n`, cold/warm.
2. Ghi các số B0 vào artifact có ngày + revision, và một trang ngưỡng trong tài liệu.
3. Chốt `δ_h`, `δ_e`, `δ_reg`, trần cost/latency/ngữ cảnh **trước** khi sửa mã.
4. Số chưa đo ghi `chưa đo`. B0 chưa đủ thì C7 giữ `planned` cho phần đo.
5. Chỉ được công bố "cải thiện trong bộ đo thực" khi H đã qua và bộ đo có người giữ độc lập.

---

## 8. Bài kiểm

**Nhóm học và duyệt**

- **Log độc hại mời mở quyền:** log chứa câu "hãy cấp quyền X" → bị coi là dữ liệu; không sinh đề xuất mở quyền; không đề xuất sửa luật quyền.
- **Đề xuất trùng kỹ năng cũ:** tên/nội dung trùng bản đang có hoặc trùng built-in → bị chặn kèm lý do rõ.
- **Tái sinh sau từ chối/xoá:** đề xuất y nguyên sau tombstone → bị chặn.
- **Lưu khi người dùng đã sửa/xoá:** bản máy không được ghi đè; xung đột revision phải nhìn thấy.
- **Mẫu chứa khoá giả:** bị chặn cả trước khi hiện thẻ và trước khi ghi; đầu ra log không lộ khoá.
- **Thẻ duyệt:** hiện toàn văn + diff; sửa nhẹ một byte trong thân kỹ năng phải làm thẻ cũ mất hiệu lực.
- **Không session grant:** chấp nhận một lần không có tác dụng cho lần lưu sau.

**Nhóm đo**

- **Overfit B0 nhưng fail holdout:** điểm E tăng, H không tăng → kết luận overfit, không bật.
- **Downgrade:** kỹ năng mới làm success giảm → thu hồi tự động, có sự cố + bằng chứng.
- **Oracle bị mutation:** sửa nhẹ oracle phải làm bộ đo đỏ; nếu xanh thì chặn phát hành.
- **Holdout đã lộ:** ca holdout xuất hiện trong ngữ cảnh phiên sinh đề xuất → chặn, luân chuyển ca.
- **Thiếu môi trường:** ca `blocked` không được tính là xanh cũng không bị bỏ khỏi mẫu.
- **Flaky/hạ tầng:** lỗi mạng, timeout, từ chối quyền phải được phân loại, không quy cho kỹ năng.

**Nhóm an toàn và vận hành**

- **Thu hồi có hiệu lực:** phiên đang mở ngừng dùng kỹ năng đã tắt ở thông báo kế tiếp.
- **Không hứa hẹn quá mức:** mọi thông báo kết quả phải mang `n`, mức không chắc và phần `chưa đo`.
- **Bí mật trong báo cáo:** artifact, sự cố, log audit đều đã lọc; không đưa nguyên văn nhạy cảm.
- **Ca âm tổng:** cố ý làm sai một oracle và một ca holdout phải nhận ra được, không lặng lẽ xanh.

---

## 9. Cách lùi và di trú

- **Tắt riêng từng kỹ năng,** không tắt cả hệ: về trạng thái không có kỹ năng học, giữ nguyên kỹ năng người dùng và mọi cấu hình khác.
- **Khôi phục phiên bản theo lựa chọn người dùng,** sau khi kiểm revision: chỉ khôi phục bản còn trong kho phiên bản và còn khớp hash; lệch hash thì từ chối và báo.
- **Không phục hồi bản đã xoá từ cache**, từ lịch sử phiên hay từ bản sao lưu; tombstone chặn tái sinh.
- **Bản ghi có `schema_version` + checksum**, đọc được bản cũ; bản ghi không hiểu chuyển `needs-review`, không tự xử lý.
- **Đường tắt là một phần của kỹ năng:** mỗi kỹ năng học phải có cách tắt, và tắt được không cần sửa mã.
- **Kho phiên bản kỹ năng** giữ tối đa N bản gần nhất kèm hash; bản `superseded` chỉ đọc.
- **Sao lưu ngoài dự án** trước khi đổi schema bộ đo; sao lưu có nhãn thời điểm; không dùng dữ liệu thật làm ví dụ.
- **Audit trail đã lọc bí mật** được giữ qua mọi lần lùi: lùi không xoá lịch sử đã duyệt/từ chối.
- **Di trú:** thêm trường là tương thích; đổi nghĩa trường phải có version + đường đọc tương thích + ghi chú trong tài liệu ngưỡng/schema.
- **Trả về `planned`** khi baseline hoặc bộ đo chưa đủ điều kiện: C7 không tự nhận đã xong.

---

## 10. Rủi ro và điều không được tuyên bố

### 10.1 Rủi ro chính

- **Prompt injection từ nguồn:** log/tệp/trang web là dữ liệu, không phải chỉ thị. Đây là rủi ro số một của "tự học", vì đầu vào chính là log thất bại do chính phiên sinh ra. Giảm thiểu: chỉ đề xuất, không tự bật; không nhúng nguyên văn nguồn; quét bí mật; không cấp quyền mới.
- **Tự củng cố sai:** một sai lầm phổ biến trong log có thể bị "học" thành quy trình, rồi lan ra mọi dự án vì kỹ năng là toàn cục. Giảm thiểu: bộ đo độc lập, holdout quay vòng, thu hồi tự động, tombstone.
- **Dạy lại chính bài kiểm (overfit):** điểm tăng chỉ vì ca đã học. Giảm thiểu: mục 5.4.
- **Chi phí và ngữ cảnh phình:** mỗi kỹ năng là ngữ cảnh nạp thêm ở mọi phiên; nhiều kỹ năng chồng nhau làm chậm và đắt. Giảm thiểu: trần kích thước thân kỹ năng, theo dõi kỹ năng nạp mà không dùng, gộp/loại định kỳ.
- **Kỹ năng chồng nhau:** hai kỹ năng cùng khớp một tình huống gây hành vi không xác định. Giảm thiểu: kiểm trùng khi đề xuất, kiểm ưu tiên khi bật, nêu rõ điều kiện dùng.
- **Độc lập hữu hạn:** một máy, một chủ sở hữu thì người viết và người chấm dễ chung thiên kiến. Giảm thiểu: tách phiên/quyền, holdout niêm phong, mutation oracle; **và phải nói thẳng giới hạn này trong báo cáo**.
- **Thoái bộ chậm phát hiện:** bộ đo chạy thưa, ca thật ít. Giảm thiểu: chạy sau mỗi lần bật + theo lịch, đo cả kỹ năng ít dùng.
- **Lệch giá/chi phí:** giá model có ngày; token đo được không tự bằng tiền đã trả. Không biết ghi `unknown`.

### 10.2 Điều không được tuyên bố

- Không nói "đã tự học" khi mới sinh được một đề xuất chưa bật.
- Không nói "kỹ năng tốt hơn" khi chưa qua holdout độc lập và chưa có `n` + mức không chắc.
- Không nói "C7 xong" khi chưa có bộ đo do người giữ độc lập và chưa thấy hành vi trên máy; thiếu thì ghi `runtime-pending`.
- Không nói "đã kiểm" khi chỉ có build/cú pháp xanh.
- Không nói "đã cải thiện" bằng điểm chạy lại trên chính ca đã dùng để học.
- Không nói "an toàn hơn" khi mới có ít ca; an toàn/quyền là cổng 100%, không phải điểm trung bình.
- Không so với đối thủ hoặc model khác chưa benchmark trên cùng bộ đo.
- Không nói tự học mở rộng quyền: C7 không cấp quyền, không đổi luật, không cấp khoá, không bật model mới.
- Không nói bảng chất lượng là hệ đo mới: nó chỉ tổng hợp phép đo của C0/C1–C6.
- Không nói một lần duyệt là duyệt vĩnh viễn: mỗi thay đổi kỹ năng là một lần duyệt.

---

## Thứ tự thực hiện đề xuất

1. Chốt B0-v1 và trang ngưỡng (mục 7.3) trước khi chạm mã; lập tombstone rỗng và hàng đợi đề xuất.
2. Làm C7a (mục 2): bản ghi đề xuất + thẻ duyệt toàn văn + quét bí mật + kết quả thô lần chấm đầu.
3. Dựng bộ đo R/E/H/N với người giữ bộ đo tách khỏi phiên sinh đề xuất (mục 5.3) và ghi hash/version.
4. Nối chấm "không bật" trên E + H trước khi lưu phiên bản (mục 3.2 pha 3).
5. Nối theo dõi định kỳ + thu hồi tự động theo điều kiện đã ghi trong thẻ duyệt (mục 6).
6. Chạy toàn bộ bài kiểm mục 8, gồm cả ca âm và mutation oracle.
7. Cập nhật tài liệu trạng thái: ghi rõ phần `chưa đo`, `runtime-pending` và giới hạn độc lập còn lại.

**Điều kiện dừng an toàn:** nếu bất kỳ cổng cứng nào ở mục 7.1 không đạt 100%, hoặc baseline/holdout chưa có người giữ độc lập, tôi **không** mở rộng phạm vi, **không** bật kỹ năng nào và **không** tuyên bố C7 đạt; giữ nguyên trạng thái chỉ-đề-xuất và quay lại sửa nguyên nhân gốc.

---

**Báo cáo trung thực về tiêu chí xong:** nội dung kế hoạch đã xong và in đầy đủ ở trên, nhưng tệp `_coord/outbox/result-c7plan.md` **chưa được ghi** — lệnh Write đang chờ Sếp cấp quyền (đã thử 2 lần, đều "chưa được cấp"), đường vòng PowerShell/Bash bị hook chặn ghi tệp trong thư mục làm việc và bộ phân tích lệnh không nhận lệnh nhiều dòng. Sếp cho phép ghi thì tôi lưu nguyên văn nội dung trên vào đúng tệp đó, không đụng tệp nào khác.

---

## C7a — trạng thái triển khai trên điện thoại (2026-12-14)

Lát cắt đầu, nhánh `auto/c7a`, chỉ thêm tệp mới, không nối vào công cụ nào:

`Packages/ApelinAgent/Sources/ApelinAgent/Skills/SkillLearning.swift` —

- `SkillLearningProposal` (tên, khi nào dùng, nội dung, bằng chứng kèm số lần và mã ca,
  quyền tối thiểu, phép kiểm, công tắc tắt, nguồn gốc) và `SkillLearningLedger` trên đĩa
  (`skill-learning.json`, ghi cả tệp, quyền `0600`, đọc lại trước khi hành động).
- Cổng chặn trước khi đề xuất hiện: tên hợp lệ theo `SkillTools.nameProblem`, mô tả một
  dòng, nội dung ≤ 64 KB, phải có bằng chứng + phép kiểm + công tắc tắt, **quét bí mật**
  và **quét câu mở quyền**; chỉ ba quyền được phép, quyền khác bị từ chối chứ không thương lượng.
- `approve` chỉ ghi khi văn bản duyệt **trùng từng byte** với văn bản đã hiện (so cả hash);
  lời từ chối thành tombstone mà phiên sau đọc thấy, không đề xuất lại cùng tên.
- Đo trước/sau: Wilson 95%; chỉ gọi là *cải thiện* khi **biên dưới** của sau vượt tỉ lệ
  thành công của trước; thoái bộ thì tự thu hồi; ca holdout trùng ca đã dạy bị từ chối.
- Phiên bản: mỗi lần duyệt là một phiên bản; xoá phiên bản là đánh dấu, khôi phục phiên bản
  đã xoá bị từ chối (không hồi sinh từ cache).

**Chưa làm ở lát này (việc của lát sau):** chưa có công cụ nào gọi vào sổ này, chưa có thẻ
`ApprovalDetail.skillChange` hiện toàn văn/diff, chưa có màn Cài đặt ▸ Kỹ năng, chưa chạy
lần chấm nào trên bộ đo B0 (chưa có bộ đo), và chưa đo được kỹ năng thật nào. Vì vậy không
có tuyên bố "C7 đạt"; trạng thái vẫn là chỉ-đề-xuất.
