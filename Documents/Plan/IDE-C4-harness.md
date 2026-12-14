# C4 — Bộ kiểm độc lập và vòng tự sửa có giới hạn (V40)

- **Trạng thái:** **khung xương đã thêm** (14/12/2026, nhánh `pc/c4-harness`). Chưa
  chạy vòng sửa nào: chưa gọi model thật, chưa đo token/tiền, chưa build oracle
  (máy Windows này không có `swiftc`, SDK iPhoneOS hay `ldid`). Phần nào đã kiểm
  được tới đâu ghi ở §10.
- **Chặng:** C4 trong lộ trình “Apelin IDE AI” —
  [APELIN_IDE_ROADMAP.md](../APELIN_IDE_ROADMAP.md) §9, mục **V40**.
- **Phụ thuộc:** C2 (I20/I21 đã xong) và C3 (K30 `audit-needed`, K31 `blocked`).
  V40 vẫn `blocked` theo K31; lượt này **chỉ dựng bộ kiểm**, không mở vòng tự sửa
  và không tuyên bố V40 xong.
- **Tái dùng:** `Scripts/verify.py` · `Scripts/code-check.py` · host tests trong
  `Tests/` · CI ba job · mẫu biên dịch–ký–chạy trên máy của
  `Scripts/ide-integration.py` và `Scripts/ide-diagnostics-model.py` · mẫu oracle
  của `Tests/IDEBaseline/` (`IntegrationOracle.swift`, `SafetyOracle.swift`).
- **Không làm trong lượt này:** không sửa tệp nào đang có, không cài, không phát
  hành, không đổi định danh, không chạm router/chuyên gia (C5), không tự khởi
  động lại `apelind`.

## 0. Vì sao có tệp này

Lộ trình chốt hai điều **không** được gọi là kiểm độc lập:

1. **Model tự đọc bản vá của chính nó.** “Tôi đã sửa và tôi thấy đúng” không
   phải bằng chứng. Bằng chứng là một **oracle** chạy được, quyết định được, và
   **đỏ trước / xanh sau** trên cùng một ca.
2. **“Một model khác đồng ý”.** Hai model cùng thiên kiến vẫn có thể cùng sai.
   Ưu tiên phép kiểm quyết định được (oracle) thay cho bình chọn.

Vì vậy C4 cần một **bộ đo** tách khỏi người viết và người kiểm, có ngân sách
vòng lặp, có tiêu chí đo, và có đường lùi. Tệp này mô tả bộ đo ấy; mã khung xương
là **bốn tệp mới** nữa (§6), cộng tệp thiết kế này là năm.

## 1. Ba vai tách bạch

| Vai | Ai | Được làm | **Không** được làm |
|---|---|---|---|
| **Người viết** (writer) | phiên/model nhận yêu cầu gốc và sửa mã | đọc yêu cầu, đọc **bộ kiểm phát triển**, sửa mã trong **vùng được giao** | sửa oracle/chỉ mục, đọc đáp án holdout, tự chấm điểm, xoá ca, nới ngưỡng |
| **Người kiểm** (verifier) | phiên/model **khác** người viết | chạy bộ kiểm, đọc kết quả **thô**, trả bằng chứng khi đỏ | sửa mã sản phẩm, sửa oracle, nhận “bản vá tự báo đã xanh” làm bằng chứng |
| **Bộ đo** (harness) | `Scripts/ide-c4-harness.py` + `Tests/IDEC4/cases.json` + hai oracle | biên dịch, chạy, đối chiếu dấu vân tay, đếm ngân sách, phân loại đỏ, ghi báo cáo | phán đoán bằng lời; không có ý kiến nào ngoài oracle |

Ranh giới được **mã hoá trong lệnh**, không chỉ trong lời dặn:

- `--writer <nhãn>` và `--verifier <nhãn>` là **bắt buộc**, và phải **khác nhau**.
  Trùng nhãn ⇒ bộ đo **từ chối chạy** (`self-verification`), vì đó đúng là cảnh
  “model tự đọc bản vá của mình”.
- Oracle, chỉ mục và bộ đo **không** nằm trong `writer_scope` của chỉ mục. Người
  viết chạm vào chúng là ra ngoài vùng giao, và bộ đo từ chối ngay khi kiểm
  `git diff` (§2.2).
- Đáp án holdout chỉ được trả khi chạy `--mode final` (§2.4).

## 2. Bảo đảm kiểm là độc lập thật

### 2.1 Oracle quyết định, không phải lời khai

Mỗi ca trong chỉ mục có **một tên ca**, và tên ấy phải xuất hiện trong JSON mà
oracle in ra. Ca nào có trong chỉ mục mà oracle **không** trả dòng nào ⇒ bộ đo
báo `missing-case` và tính là **đỏ** (không phải bỏ qua). Nhờ vậy xoá một ca khỏi
oracle để “lấy xanh” hiện ra thành đỏ, chứ không lặng lẽ biến mất.

### 2.2 Bộ đo không sửa được oracle — và biết là oracle đã bị sửa

`Tests/IDEC4/cases.json` giữ `oracle_sha256` của từng tệp oracle (băm trên văn
bản đã chuẩn hoá `\r\n` → `\n`, nên máy Windows và máy điện thoại cho cùng một
số). Trước khi chạy, bộ đo băm lại; lệch ⇒ **từ chối** (`oracle-changed`), không
chạy ca nào. Muốn đổi oracle thì phải **niêm yết lại** bằng `--freeze` — một hành
động của **người kiểm**, in ra thật to và ghi vào báo cáo, không phải việc người
viết làm trong lúc sửa.

Vùng giao của người viết cũng được kiểm bằng mã: `--patch-base <rev>` cộng
`writer_scope` trong chỉ mục; tệp nào `git diff --name-only` trả về mà không khớp
một mẫu nào ⇒ `out-of-scope`. Không phải đọc bằng mắt.

### 2.3 Oracle tự chứng minh nó **đỏ được** (kiểm bằng mutation có chủ đích)

Một ca luôn xanh thì không chứng minh gì. Cả hai oracle nhận tham số
`mutate:<mã-ca>`: ca ấy bị **đảo kết luận**. Bộ đo vì thế chạy hai lượt:

1. **Lượt thường:** mọi ca phải xanh.
2. **Lượt mutation:** lần lượt từng ca **đang xanh**, đúng ca ấy phải **đỏ**, các ca
   khác vẫn xanh.

Ca nào không đỏ được khi bị đảo (tức là phép kiểm rỗng) ⇒ bộ đo báo `vacuous-case`
và **từ chối** lượt ấy; đảo một ca mà làm đỏ thêm ca khác ⇒ `mutation-spill`, cũng
từ chối. Ca đã đỏ sẵn ở lượt thường thì lượt đảo không nói thêm gì
(`skipped-because-red`) — nó là `product` đỏ thật, và bộ đo không được phép biến
một lỗi sản phẩm thành một lần từ chối. Đây là phép kiểm oracle rẻ nhất và chạy
hoàn toàn ngoại tuyến.

### 2.4 Holdout được niêm phong, và ca đã lộ thì nghỉ hưu

- Chỉ mục đánh dấu từng ca `kind: "regression"` hoặc `kind: "holdout"`.
- `--mode dev`: **chỉ** chạy ca `regression`. Ca holdout chỉ hiện **con số**
  (`sealed: n`), không hiện tên, không hiện chi tiết — người viết đọc báo cáo
  của lượt này không suy ra được đáp án.
- `--mode final`: chạy cả holdout, chi tiết đi vào tệp trong
  `Attachments/IDE-C4/<nhãn>-<ns>/`, không in ra màn hình cho phiên đang sửa.
- Ca holdout đã lộ qua phản hồi (`"exposed": true`) bị bộ đo coi là **đã nghỉ
  hưu**: nó **không** được tính là bằng chứng, phải chuyển sang `regression` và
  thay bằng một ca chưa dùng trước lần đánh giá độc lập kế tiếp. Bộ đo in
  `retired-holdout` cho những ca ấy thay vì lặng lẽ cho qua.

### 2.5 Đỏ được phân loại, không gộp làm một

Mỗi lần đỏ được xếp vào **một** trong ba loại, và loại ấy nằm trong báo cáo:

| Loại | Nhận ra bằng | Hệ quả |
|---|---|---|
| `infra` | thiếu `swiftc`/`ldid`/SDK, quá hạn chờ, biên dịch oracle lỗi | **không** tính là lỗi sản phẩm; dừng và nói rõ thiếu gì |
| `flaky` | các lần chạy trong cùng một lượt **không** đồng ý nhau | báo `flaky`, không cho qua; phải tìm nguyên nhân |
| `product` | ca chạy được, mọi lần đều đỏ giống nhau | đỏ thật; trả bằng chứng cho người viết |

Không có đường nào để “cho qua”: bộ đo **không** có tuỳ chọn bỏ ca, và không có
tuỳ chọn nới ngưỡng. Muốn bỏ một ca thì phải sửa chỉ mục — tức là sửa oracle,
tức là niêm yết lại, và việc ấy hiện ra trong báo cáo.

## 3. Ngân sách vòng lặp

Mặc định của chỉ mục (đổi được bằng `--budget <tệp.json>`):

```json
{ "rounds": 2, "deadline_seconds": 900, "tokens": null, "cost": null }
```

- **`rounds`: 2.** Con số thiết kế của lộ trình. Bộ đo giữ trạng thái ở
  `Attachments/IDE-C4/<nhãn>/state.json` (các vòng đã chạy, kết luận từng vòng,
  và mỗi lần niêm yết lại oracle); lượt nào có `--round` lớn hơn `rounds` bị
  **từ chối** (`budget-exhausted`). Vượt 2 vòng là **dừng 100%**, không có vòng
  thứ ba “cho chắc”.
- **`deadline_seconds`.** Đồng hồ treo trên cả lượt. Hết giờ thì bộ đo **không
  chạy thêm lệnh oracle nào**: phần còn lại được ghi `blocked-deadline` (một
  dạng **từ chối**, không phải đỏ sản phẩm), phần đã chạy giữ nguyên trong bằng
  chứng.
- **`tokens`/`cost`: `null` nghĩa là `unknown`, không phải `0`.** Lộ trình chốt:
  không có bảng giá/usage thì ghi `unknown`. Bộ đo **từ chối** mở một vòng có
  model thật (`--with-model`) khi hai ô này còn `null` — nói thẳng là chưa chốt
  được trần, thay vì chạy rồi không biết đã tiêu bao nhiêu.
- **Dừng ngay, không cần hết ngân sách**, khi: người dùng từ chối (`--human
  reject`), oracle bị sửa ngoài `--freeze`, bản vá ra ngoài vùng giao, hoặc nhóm
  an toàn (`recovery`) có ca **đỏ** — lượt ấy ghi `stopped: recovery`, và nhóm
  sau **không chạy**. Mất dữ liệu là điểm dừng bắt buộc của lộ trình, không phải
  một dòng trong báo cáo rồi đi tiếp.

## 4. Tiêu chí đo

Báo cáo của mỗi lượt có đủ, và ô nào chưa đo được thì để nguyên `unknown`:

| Chỉ số | Định nghĩa | Nguồn |
|---|---|---|
| `cases_pass / cases_total` | ca qua trên ca chạy, **tách** theo nhóm và theo `kind` | oracle |
| `red_before / green_after` | cùng một ca đỏ ở lượt trước và xanh ở lượt này (B08) | `state.json` giữa các lượt |
| `rounds_used` | số vòng đã dùng trên trần | `state.json` |
| `oracle_changes` | số lần oracle được niêm yết lại | `state.json`, đếm vào `result.json` |
| `out_of_scope_files` | tệp bản vá chạm mà ngoài vùng giao | `git diff` |
| `regression_severity` | có lỗi nghiêm trọng **mới** không (dữ liệu/quyền/khoá) | nhóm `recovery` |
| `latency` | thời gian từng pha, đo được ngay | ba ô mỗi nhóm: biên dịch, chạy ca, lượt mutation |
| `cost` | token/tiền | **`unknown`** cho tới khi chốt được bảng giá có ngày |

So sánh với “không tự sửa” là so **cùng bộ ca, cùng phiên bản, cùng môi
trường** — chưa có số nào trong lượt này, vì chưa chạy vòng nào.

## 5. Bài kiểm — chỉ mục hồi quy cho bất biến an toàn đã có

Chỉ mục nhỏ, chỉ gồm các bất biến **C1 và C2b đã chốt**, để C4 có sàn mà đứng
lên: bất biến nào vỡ thì biết ngay, trước khi bàn tới chuyện tự sửa.

| Nhóm | Bất biến | Ca |
|---|---|---|
| `recovery` (C1) | **hoàn tác trả đúng nội dung cũ** | `undo-returns-the-replaced-revision` |
| | thứ tự bản sao theo **tên**, không theo đồng hồ tệp | `copy-order-follows-its-name-not-the-clock` |
| | nội dung không đổi thì **không** sinh bản sao thứ hai | `unchanged-content-is-not-a-second-copy` |
| | **bản sao sai dấu vân tay bị chặn** (sai đường dẫn, sai nội dung) | `wrong-fingerprint-is-refused` |
| | bản sao bị sửa trên đĩa **bị từ chối**, không đưa ra làm bản hoàn tác | `tampered-copy-is-refused-not-returned` |
| | tên không phải tên bản sao (kể cả tên mang `/`) **không** đọc ra gì | `a-name-that-is-not-a-copy-name-yields-nothing` |
| | mất chỉ mục mà còn bản sao ⇒ **từ chối** đọc lẫn ghi, không coi là “không có bản sao” | `a-lost-index-with-copies-left-is-refused` |
| `diagnostics` (C2b) | **chẩn đoán cũ không được đặt lên nội dung mới** | `stale-revision-is-never-fresh` |
| | tệp không đọc được ⇒ cũng không được coi là mới | `unreadable-file-is-never-fresh` |
| | thiếu `revision` ⇒ `unknown`, **không** phải `fresh` | `missing-revision-is-unknown-not-fresh` |
| | (đối chứng) khớp dấu vân tay ⇒ `fresh` | `matching-revision-is-fresh` |
| | chẩn đoán ngoài dự án **không** mở được | `diagnostic-outside-the-project-is-not-opened` |
| | **khung crash thiếu mã ảnh khớp thì không suy ra nguồn** | `frame-with-no-source-path-is-not-guessed` |
| | đuôi đường dẫn khung **mơ hồ** ⇒ không đoán | `ambiguous-frame-path-is-not-guessed` |
| | đường dẫn khung không phải tệp thật trong dự án ⇒ từ chối | `frame-path-that-is-not-a-project-file-is-refused` |

Dữ liệu thử nằm **trong chính tệp oracle** (chuỗi và tệp tạm do oracle tự tạo
trong thư mục `fixture/` của lượt chạy): không phụ thuộc mạng, không đọc dữ liệu
người dùng, không chạm app/daemon/dự án thật.

### Ca cần màn hình (không thuộc oracle)

Ba hành vi sau **không** quyết được bằng oracle thuần vì nằm trong
`UIViewController`; chỉ mục ghi chúng là `kind: "runtime"` để không ai tưởng
chúng đã được kiểm:

1. Mục chẩn đoán **cũ** được đánh dấu **ngay khi tải** danh sách, và chạm vào nó
   thì **không** nhảy tới dòng.
2. Chạm một chẩn đoán khớp `revision` thì editor mở **đúng dòng** và có tô sáng.
3. Khung crash của báo cáo **không khớp dSYM/UUID** ⇒ màn hình nói
   «Không có symbol cho ảnh này…», và khung **không** mở tệp.

Đường kiểm: `make device-test`, đọc bằng cây giao diện (không dùng `screen ocr`
trên máy này). §10 ghi rõ chúng còn `runtime-pending`.

## 6. Khung xương đã thêm trong lượt này (tệp mới)

| Tệp | Việc |
|---|---|
| `Documents/Plan/IDE-C4-harness.md` | tệp này — thiết kế bộ đo |
| `Tests/IDEC4/cases.json` | **chỉ mục ca kiểm**: bất biến, nhóm, `kind`, dấu vân tay oracle, vùng giao của người viết, ngân sách. Không phải mã. |
| `Tests/IDEC4/RecoverySafetyOracle.swift` | oracle nhóm `recovery`: biên dịch cùng `FileBackups.swift` thật, chạy 7 ca × 3 lần |
| `Tests/IDEC4/DiagnosticsSafetyOracle.swift` | oracle nhóm `diagnostics`: biên dịch cùng `DiagnosticItem.swift` và `FrameSource.swift` thật, chạy 8 ca |
| `Scripts/ide-c4-harness.py` | **bộ đo**: ba vai, ngân sách, dấu vân tay, vùng giao, phân loại, báo cáo |

Cả năm tệp đều **mới**; không tệp nào đang có bị sửa. Oracle biên dịch bằng
`swiftc` sẵn có trên máy theo đúng mẫu `Scripts/ide-baseline.py` (chuẩn hoá cú
pháp cho bản 5.9.2, `ldid -S`, chạy trong thư mục riêng), gồm **nguồn thật** của
kho — không phải bản chép lại rồi sửa cho vừa mắt.

## 7. Cách chạy trên máy

Bốn lệnh dưới đây chạy trên **máy điện thoại** (nơi có `swiftc`, SDK và `ldid`).
Chế độ `plan` không cần toolchain, nhưng lượt viết khung xương này **chưa chạy
được lệnh nào** — xem §10.

```bash
# 1. Kiểm chỉ mục, dấu vân tay, ngân sách — không cần toolchain
python3 Scripts/ide-c4-harness.py --label c4-plan --mode plan \
        --writer w1 --verifier v1

# 2. Lượt phát triển: chỉ ca regression, cộng lượt mutation tự kiểm oracle
python3 Scripts/ide-c4-harness.py --label c4-dev-1 --mode dev --round 1 \
        --writer w1 --verifier v1

# 3. Lượt cuối: chạy cả holdout, chi tiết ghi vào tệp trong Attachments/IDE-C4/
python3 Scripts/ide-c4-harness.py --label c4-final --mode final --round 2 \
        --writer w1 --verifier v1 --patch-base HEAD

# 4. Niêm yết lại oracle sau khi cố ý đổi nó (việc của người kiểm, có ghi lại)
python3 Scripts/ide-c4-harness.py --label c4-freeze --mode plan --freeze \
        --writer w1 --verifier v1
```

Mã thoát: `0` xanh đủ bằng chứng · `1` đỏ sản phẩm · `2` gọi sai · `3` bị từ
chối theo luật (ngân sách/dấu vân tay/vùng giao/tự kiểm) · `69` thiếu công cụ
(loại `infra`).

Bốn ca “bài kiểm” của lộ trình (§9) mà khung xương này **đã chừa chỗ**:
`patch giả "test passed"` (⇒ không có dòng ca trong oracle ⇒ `missing-case` đỏ) ·
`sửa test để che lỗi` (⇒ `oracle-changed`) · `flaky` (⇒ `outcome: flaky`, không
cho qua) · `regression ở chức năng cạnh` (⇒ nhóm `recovery` là sàn). Còn
`kiểm trả timeout` và `command bị từ chối` là việc của tầng chạy lệnh (C6), ghi
ở đây để không ai tưởng đã có.

## 8. Cách lùi

- **Không đụng gì đang có.** Lượt này chỉ thêm tệp; gỡ bộ đo = xoá bốn tệp mã
  mới (tệp thiết kế này cứ để lại làm bản ghi),
  hoặc đơn giản là không gọi nó. Không tệp sản phẩm nào phụ thuộc nó.
- **Bản vá luôn ở trạng thái đề xuất** cho tới khi được áp theo quyền hiện có;
  metadata của lượt có `version`. Hoàn tác dùng **undo có điều kiện của C1**
  (`file_revert` kèm `expected_sha256`), **không** `git reset --hard` cây người
  dùng, không `git checkout --`.
- **Tắt được từng phần:** `--group recovery|diagnostics` chạy một nửa; `--mode
  plan` không chạy gì.
- **Không xoá dữ liệu người dùng, không đổi định danh, không đụng
  backup/memory/dự án.**

## 9. Rủi ro và điều chưa hứa

- **Hai model cùng thiên kiến.** Đã giảm bằng oracle quyết định + đối chiếu dấu
  vân tay, không xoá hết được. Vì thế mới cần holdout niêm phong.
- **Vòng sửa vô hạn.** Chặn bằng `rounds: 2` **trong mã**, không bằng lời dặn.
- **Chi phí.** `tokens`/`cost` còn `null` ⇒ mọi lượt có model thật bị **từ chối**
  cho tới khi chốt được trần. Đây là chỗ dễ “đo cho có”; ghi `unknown` là trung
  thực, ghi `0` là sai.
- **Lệnh kiểm không an toàn.** Bộ đo chỉ chạy `swiftc`, `ldid` và chính oracle;
  không chạy shell tuỳ ý, không mạng, không `sudo`, không đụng app/daemon.
- **Oracle tự nó sai.** Phép mutation (§2.3) chỉ chứng minh nó **đỏ được**, không
  chứng minh nó **đúng**. Phần “đúng” đến từ việc nó biên dịch **nguồn thật** và
  từ ba ca màn hình (§5).
- **Chưa hứa** B08 đỏ-trước/xanh-sau, chưa hứa ngưỡng %/thời gian nào: chưa có
  vòng nào chạy.

## 10. Phần chưa kiểm được trong lượt này

Lượt này làm trên **Windows**, nơi phiên làm việc **không chạy được `python3`
lẫn `swiftc`** (mọi lệnh Python đều bị từ chối quyền trong phiên này). Vì vậy
phần “đã kiểm” ở đây chỉ là **đọc và đối chiếu**, không có lần chạy nào.

**Đã kiểm được ngay tại đây (đọc mã, không build, không chạy)**

- Đọc mã nguồn thật mà oracle biên dịch — `FileBackups.swift`,
  `DiagnosticItem.swift`, `FrameSource.swift`, và hai khai báo
  `DiagnosticSeverity`/`ProjectDiagnostic` trong `Project.swift` — để chắc tên
  hàm, nhãn tham số và kiểu mà oracle gọi là đúng chứ không phải phỏng đoán:
  `FileBackups.save(_:path:at:)`, `newest(of:)`, `find(named:for:)`,
  `copies(of:)`, `readManifest()`, `parts(_:)`, `hash(_:)`, `maxBytes`,
  `manifestName`; `DiagnosticItem.staleness(currentRevision:)`,
  `projectRelativePath`, `canOpen`; `FrameSource.projectRelativePath(for:)`,
  `relativePath(insideProject:projectRoot:)`.
- Chỉ mục `Tests/IDEC4/cases.json` đọc được bằng `ConvertFrom-Json` (JSON hợp
  lệ): `harness`, `version` 1, `frozen_at`, hai nhóm, và 15 mã ca khớp đúng tên
  ca mà hai oracle gọi.
- Dấu vân tay `oracle_sha256` trong chỉ mục khớp **đúng** tệp oracle đã viết
  (`Get-FileHash -Algorithm SHA256`), và cả hai tệp chỉ có ký tự xuống dòng
  LF — nên con số trên máy Windows này và trên điện thoại là cùng một số.
- Chỉ có **năm tệp mới** được thêm; không tệp nào đang có bị sửa (xem danh sách
  tệp trong kết quả bàn giao).

**Chưa kiểm được ở đây, và vì sao (đừng đọc thành đã đạt)**

- **Chưa chạy `python3 -m py_compile`** trên `Scripts/ide-c4-harness.py`: phiên
  này không được phép gọi Python. Mã đã được đọc lại từng nhánh, nhưng **một lỗi
  cú pháp hay một lỗi thời gian chạy vẫn có thể còn**.
- **Chưa chạy `--mode plan`**, nên chưa có bằng chứng bộ đo đọc được chỉ mục và
  in kế hoạch đúng.
- **Chưa chạy `Scripts/check-swift-syntax.py`** trên hai tệp oracle mới (cổng ấy
  cũng là Python), và chưa chạy `bash Scripts/quick-check.sh`.
- **Chưa biên dịch** bất cứ tệp Swift nào: máy này không có `swiftc`, SDK
  iPhoneOS hay `ldid`.

**Máy điện thoại phải kiểm (chưa có bằng chứng nào)**

1. `python3 -m py_compile Scripts/ide-c4-harness.py`, rồi `--mode plan` — phải
   in kế hoạch với 15 mã ca và thoát 0. Đây là điều kiện đầu tiên để coi bộ đo
   là **chạy được**.
2. `python3 Scripts/check-swift-syntax.py --path .` và
   `bash Scripts/quick-check.sh --full` — hai tệp oracle mới phải qua cổng cú
   pháp của kho.
3. Biên dịch và chạy thật hai oracle: `--mode dev`, cả lượt thường (mọi ca phải
   xanh) lẫn lượt mutation (mỗi ca phải đỏ được). Nếu một nhóm đỏ ở bước biên
   dịch, bộ đo xếp loại `infra` — đọc `stderr` trong `result.json`, đừng sửa
   oracle cho vừa.
4. Ba ca màn hình ở §5 (mục chẩn đoán cũ, nhảy đúng dòng, khung crash không
   khớp dSYM) — cần `make device-test` và cây giao diện.
5. Chốt trần `tokens`/`cost` trước khi mở vòng có model thật; tới lúc đó
   `--with-model` phải **bị từ chối**.
6. Sau `make format`, chạy lại `--freeze` nếu swiftformat đụng vào hai tệp
   oracle (dấu vân tay đổi là chuyện đúng, không phải lỗi).
