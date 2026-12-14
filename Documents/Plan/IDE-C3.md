# C3 — Hiểu mã và bộ nhớ bền có nguồn

- **Trạng thái:** **C3a đã có mã và đã kiểm trên máy** (14/12/2026). Đây là bản
  thay thế cho `Documents/Plan/IDE-C3-nhap-tu-may-tinh.md` (bản nháp máy tính viết
  khi **không được thấy mã**): đã đối chiếu lại từng điểm với mã thật, sửa chỗ
  lệch, và ghi theo đúng thứ đã làm. Phần còn lại của C3 (bộ nhớ có nguồn, đo
  B01/B07/holdout) vẫn mở; K30 `audit-needed`, K31 `blocked`.
- **Chặng:** C3 trong lộ trình "Apelin IDE AI" —
  [APELIN_IDE_ROADMAP.md](../APELIN_IDE_ROADMAP.md) §8.
- **Phụ thuộc:** C0 (audit + baseline B0) và C1 (ghi một tệp an toàn, có revision).
- **Tái dùng:** chỉ mục E09 (`Scripts/code-index.py`), bộ nhớ E10 (`MemoryStore`),
  helper E11 (`Packages/ApelinToolHost`, `SubAgent` trần `max_steps`).
- **Nguyên tắc chi phối:** chỉ công bố cái đã đo; đồ thị sai nguy hiểm hơn không
  có đồ thị; một trích dẫn không truy lại được thì không được gọi là "hiểu mã".

## 1. Đối chiếu bản nháp với mã thật (đã kiểm)

Bản nháp nêu đúng phần lớn, và các đường dẫn nó nêu đều có thật:

| Bản nháp nói | Kiểm trên mã | Kết luận |
|---|---|---|
| `Scripts/code-index.py` đã có khai báo, quan hệ chứa-trong (`container`), và `refs` bằng regex | `cmd_defs`/`cmd_outline`/`cmd_refs`; mỗi ký hiệu là `[start, end, kind, container, container_kind, name]` | **Đúng** |
| `MemoryStore` trong ApelinKit đã có revision, khoá ghi, tệp tạm/fsync/rename | `MemoryStore.swift`: `revision` trên `MemorySnapshot`, `flock(LOCK_EX)`, `fsync`+`renameat` | **Đúng** |
| Helper có ngữ cảnh tách và trần bước | `Packages/ApelinToolHost` (`ToolHostClient` + `limits`); `SubAgent.swift` có trần `max_steps` | **Đúng** |
| `Scripts/verify.py`, `Scripts/code-check.py`, `Scripts/ide-*.py` | Có đủ các tệp ấy | **Đúng** |
| B01/B07 ở baseline B0 | `Documents/Research/IDE-B0.md`: B01/B07 đều `blocked` (mới audit, chưa chạy live) | **Đúng** — chưa có số để so |

Chỗ cần nói lại cho rõ:

- Bản nháp §2.1 bước 4 nói "so hash **vùng byte**". Bản đã làm neo vào **hash cả
  tệp** (mạnh hơn: đổi bất kỳ đâu trong tệp là `stale`), đúng theo chính bản nháp
  §3.4 ("`stale`: hash tệp đổi"). Trường `symbol_range_hash` để sẵn nhưng còn
  `null` — dành cho neo mịn hơn sau này, chưa làm.
- Cạnh `call / import / type` **chưa có** và **không được bịa**: chưa có resolver
  ngữ nghĩa. Hiện chỉ có `contains` (từ chỉ mục, parser thật) và
  `textual-reference` (regex, nhãn rõ). Đúng nguyên tắc lộ trình.

## 2. Lát cắt C3a — trích dẫn có neo revision quanh chỉ mục hiện có (đã làm)

Một mô-đun **chỉ-đọc** `Scripts/ide-code-query.py`, bọc chỉ mục đang có, thêm ba
thứ chưa có: bản ghi có cấu trúc, neo revision, và lệnh kiểm stale.

### 2.1 Việc làm

1. **Schema** `{schema_version, project_id, root, query, nodes, edges, citations}`,
   `schema_version = 1`.
2. **`resolve <tên-ký-hiệu>`** — dùng `code-index.load_index` để lấy khai báo
   (`defs`/`outline`: `start/end/kind/container/name`) và quét `refs`-style
   (regex ranh giới từ) trên `source_files`. Sinh node + edge + citation. Trùng
   tên / lồng nhau được giữ **tách** bằng `symbol.container` (scope), không gộp.
3. **Neo revision:** mỗi node và mỗi trích dẫn mang `revision.content_hash` =
   `sha256:<hex>` của **cả tệp** tại lúc truy vấn. `commit` để `null` (chỉ là ngữ
   cảnh, không phải neo quyết định).
4. **`stale <artifact.json>`** — đọc lại từng tệp được trích, so hash, kết luận
   `current | stale | gone | unknown`; in từng dòng + tổng, **thoát 1** khi có
   trích dẫn không còn `current` (dùng được như cổng kiểm).
5. **Cờ `is_generated`:** vài dòng đầu có "generated / DO NOT EDIT / @generated"
   ⇒ gắn cờ, hạ mức tin; không tự coi là nguồn sửa.

### 2.2 Quy tắc stale/xóa (khớp bản nháp §3.4)

- **`current`** — tệp còn, hash **khớp** đúng `content_hash` đã neo.
- **`stale`** — tệp còn nhưng hash **khác**: nội dung đã đổi, nên trích dẫn thuộc
  revision cũ. **Không** được nâng thành "còn đúng" chỉ vì tên ký hiệu vẫn có.
- **`gone`** — tệp không còn; **không** tự trỏ sang tệp khác cùng tên.
- **`unknown`** — tệp có nhưng không đọc được; "không biết" **không** phải "còn
  đúng".
- **Neo quyết định là hash nội dung.** mtime/size/commit không dùng để kết luận.
- **Chỉ đọc.** Không hàm nào ghi tệp mã hay cấp quyền sửa; đọc ngữ cảnh không mở
  đường ghi (quyền sửa vẫn ở C1 + approval).

### 2.3 Cách chạy

```bash
# Phân giải một ký hiệu trên kho này, ghi artifact
python3 Scripts/ide-code-query.py resolve FrameSource --exact --json /tmp/c3a.json

# Đối chiếu lại: còn current thì thoát 0, có stale/gone/unknown thì thoát 1
python3 Scripts/ide-code-query.py stale /tmp/c3a.json

# Tự kiểm: dựng fixture tạm, kiểm cả bốn trạng thái + ca âm
python3 Scripts/ide-code-query.py --self-test
```

### 2.4 Điều kiện xong của lát cắt (đã đạt)

- Ba loại bản ghi (node/edge/citation) in ra được, có `schema_version`, có neo
  revision. ✔
- `current/stale/gone/unknown` phân biệt đúng trên bộ ca tối thiểu. ✔
- Không có đường ghi nào được thêm; lớp truy vấn chỉ đọc. ✔
- Có artifact kết quả thô để lần đo sau so lại. ✔

### 2.5 Bằng chứng (chạy thật trên máy, 14/12/2026)

- `python3 -m py_compile Scripts/ide-code-query.py` — xanh.
- `python3 Scripts/ide-code-query.py --self-test` — **14/14 đạt**: fixture có
  `def target` lồng trong `def target` (được giữ thành hai node khác scope), một
  tệp "generated" được gắn cờ, `contains` + `textual-reference` cùng có; sửa tệp
  ⇒ `stale`; xoá tệp ⇒ `gone`; trích dẫn có hash sai ⇒ `stale` (không được nâng
  thành `current`); đối chứng hash đúng ⇒ `current`.
- `resolve FrameSource --exact` trên **mã thật**: 3 khai báo, 36 cạnh, 36 trích
  dẫn (`Apelin/Interface/Diagnostics/FrameSource.swift` cùng các bản trong
  `Tests/IDEC4` và `Attachments/`), tất cả `current` khi `stale`.

**Chưa kiểm:** chưa chạy trên một dự án thật *khác* ngoài kho này; chưa có số
precision/recall so B0 (B01/B07 vẫn `blocked` ở B0).

## 2b. Lát cắt C3b — ghi nhớ dài hạn có nguồn và dấu vân tay (đã làm, 14/12/2026)

Chọn lát thứ **2** trong ba gợi ý (bộ nhớ có nguồn), vì đây là lát **đo được ngay
trong CI** (`swift test` của `ApelinKit` và `ApelinAgent` chạy ở job Host tests),
không cần một lượt chat thật với mô hình để biết nó có tác dụng hay không. Lát
này cũng là điều kiện để dựng fixture **B07** (ghi nhớ → đổi/xoá nguồn → phiên
mới) ở mục 3. **Không có tệp nào chỉ cần máy tính viết**: toàn bộ nằm trong tệp
đã có, cộng một tệp kiểm mới.

### 2b.1 Việc làm

1. **`MemorySource`** (`Packages/ApelinKit/Sources/ApelinCore/MemoryStore.swift`):
   `path` (tương đối trong dự án), `contentHash` (`sha256:<hex>` **cả tệp**, ghim
   lúc lưu), `line`, `symbol`. `MemoryRecord` thêm `sources: [MemorySource]?` —
   **tuỳ chọn**, nên `memories.json` của bản cũ vẫn đọc, và tệp do bản này ghi
   vẫn đọc được bởi bản cũ (JSONDecoder bỏ khoá lạ).
2. **Bốn trạng thái, không có trạng thái thứ năm để nói dối**
   (`MemorySource.state(inRoot:)`): `current` (hash khớp) · `stale` (tệp còn,
   nội dung đã khác — **không** nâng thành "còn đúng" chỉ vì tên ký hiệu còn) ·
   `gone` (tệp không còn) · `unpinned` (bản ghi nêu tệp mà không ghim) ·
   `unknown` (không đọc được, quá 4 MiB, hoặc đường dẫn **ra ngoài dự án** kể cả
   qua liên kết). Quyết định chỉ dựa trên hash nội dung, không dùng mtime/size.
3. **Ghim lúc lưu, ở đúng một chỗ** (`MemoryTools.pinnedSources`): `apelin_memory_save`
   nhận `sources: [{path, line?, symbol?}]`; mỗi đường dẫn đi qua `ScopedRoot.resolveExisting`
   (canonical hoá, chặn ra ngoài dự án) rồi mới băm, và **lưu đường dẫn tương đối
   đã canonical hoá**. `sources` vắng mặt khi cập nhật ⇒ **giữ nguyên** nguồn cũ;
   danh sách rỗng ⇒ bỏ hết. Một cuộc gọi trỏ sang dự án khác **theo id** (không
   có thư mục của dự án ấy) thì **từ chối** ghim thay vì ghim sai.
4. **`apelin_memory_list` trả kèm trạng thái** (`MemoryTools.view()` →
   `MemoryView`): mỗi nguồn có `state`. Hình dạng JSON giữ nguyên các trường cũ,
   chỉ thêm `state`. Ghi nhớ vẫn được nạp vào prompt dưới dạng JSON như trước
   (hash là **giá trị đã lưu**, không tính lại mỗi lượt, nên prompt vẫn ổn định
   cho bộ nhớ đệm của nhà cung cấp).
5. **Kiểm hợp lệ khi ghi** (`MemoryStore.validate(_ sources:)`): tối đa 8 nguồn,
   tổng đường dẫn ≤ 2048 byte, không trùng đường dẫn, mỗi đường dẫn an toàn
   (không tuyệt đối, không `~`, không thành phần `.`/`..`, không NUL), hash phải
   đúng dạng `sha256:` + 64 hex thường, `line` trong 1…10 000 000.
6. **Chỉ đọc.** Không hàm nào ghi tệp mã hay cấp quyền sửa; `MemorySource` chỉ
   `open`+`read` để băm. Quyền sửa vẫn ở C1 + approval.

### 2b.2 Điều kiện xong (đã đạt về mặt mã; xem 2b.3 về phép đo)

- Nguồn được lưu cùng bản ghi, ghim nội dung, và đọc lại thì có trạng thái. ✔
- `current/stale/gone/unpinned/unknown` phân biệt đúng trên bộ ca tối thiểu. ✔
- Bản ghi của bản cũ vẫn đọc; cập nhật không âm thầm làm mất ghim. ✔
- Không có đường ghi mới nào được thêm. ✔

### 2b.3 Bằng chứng

Chạy trên máy:

- `bash Scripts/quick-check.sh --full` — **11 đạt / 0 lỗi / 1 bỏ qua** (cổng
  "cú pháp Swift" xanh trên cả tệp mã và tệp kiểm mới).
- `python3 Scripts/check-parallel.py` — **10 đạt / 0 lỗi / 4 bỏ qua** (bốn cổng
  cần macOS: dữ liệu lược đồ, mẫu dự án, đăng ký dịch vụ nền, bản dịch).

Chạy ở CI (máy này **không có** trình biên dịch Swift, nên SwiftPM chỉ chạy được
ở runner macOS — đây là phép đo thật của lát này, ghi theo kết quả CI):

- `swift test` của `ApelinKit` — tệp kiểm mới
  `Packages/ApelinKit/Tests/ApelinCoreTests/MemorySourceTests.swift` (4 ca):
  trạng thái theo nội dung, đường dẫn thoát dự án và liên kết ra ngoài là
  `unknown`, tệp quá lớn không băm được, lưu/đọc lại nguồn, **từ chối** đường dẫn
  độc hại và hash sai dạng, và **bản ghi bản cũ vẫn đọc**.
- `swift test` của `ApelinAgent` — ca mới trong `MemoryTests.swift`: ghim 2 nguồn
  → `current/current`; sửa một tệp + xoá một tệp → `stale/gone`; cập nhật không
  nêu nguồn → giữ nguyên; danh sách rỗng → bỏ hết; nguồn không ghim → `unpinned`;
  đường dẫn `../outside.swift`, `/etc/passwd`, tệp không có, vật thể thiếu
  `path`, `line` không phải số → đều bị từ chối; cuộc gọi không có thư mục dự án
  → `unknown` và bị từ chối ghim.

**Chưa kiểm:** chưa thấy trên màn hình (ghi nhớ vẫn hiện trong Cài đặt như cũ, chỉ
có đường công cụ trả về trạng thái); chưa có lượt chat thật nào của mô hình tự
truyền `sources`; và mục 3 (đo so B0, fixture B01/B07) vẫn chưa có số.

## 2c. Lát cắt C3c — nối lớp trích dẫn vào câu trả lời của agent (đã làm, 14/12/2026)

Lát này là mục 5 của “Còn lại” ở §3: C3a mới chỉ là công cụ dòng lệnh; đây là
đường để agent tự gọi được, và để một câu trả lời "đổi chỗ này ảnh hưởng chỗ
nào" kèm được trích dẫn có dấu nội dung.

### 2c.1 Việc làm

1. **Công cụ mới `code_citations`** (`AgentToolName.codeCitations`), **chỉ-đọc**,
   chạy trên **chính dự án của phiên** (`ToolRunner.root`), hai hành động:
   - **`resolve`** (`symbol`, tuỳ chọn `path` để thu hẹp, `max_citations`): quét
     tệp văn bản của dự án, mỗi **dòng** có tên ký hiệu là một trích dẫn, kèm
     `path`, `line`, `text`, `matches`, và **`contentHash` = sha256 của cả tệp**
     băm từ **đúng những byte đã đọc ra dòng ấy** (một lần đọc, một lần băm).
     `relation` = `declaration` khi có **từ khoá khai báo** đứng ngay trước tên
     trên dòng đó (`evidence: keyword`), ngược lại `reference` (`word`).
     `confidence` luôn **`low`**: kết quả là **ứng viên** ảnh hưởng, không phải
     đồ thị gọi đã phân giải.
   - **`check`** (`citations: [{path, content_hash, line?, symbol?}]`): trả
     **`current` / `stale` / `gone` / `unknown`** cho từng trích dẫn, dùng lại
     đúng `MemorySource.state(inRoot:)` của C3b (một luật, một chỗ).
2. **Nối vào đường công cụ**: `ToolRunner.execute` gọi lớp mới; `ToolCatalog`
   khai báo mô tả + schema; xếp **`readOnly`** nên đi theo **preset đọc** và
   không hỏi thẻ; `ChatTranscript` thêm nhãn hiển thị `Find citations`
   (en+vi trong `Localizable.xcstrings`).
3. **Không nới gì**: ngưỡng, bài kiểm cũ, danh sách tám công cụ đọc của trợ lý
   phụ (`SubAgent.allowedToolNames`) đều để nguyên — công cụ này thuộc agent
   chính, không cấp cho trợ lý phụ.
4. **Quét có biên**: bỏ qua `.git`, `.build`, `.apelin`, `node_modules`, `Pods`,
   `DerivedData`; chỉ đọc đuôi tệp văn bản (tệp được gọi tên thẳng thì đọc bất
   kể đuôi); tệp có byte NUL trong 8 KiB đầu thì **không đọc**; trần 1 MiB/tệp,
   20 000 mục khi dạo, 4 000 tệp, 40 trích dẫn mặc định (nhiều nhất 200); cắt
   thì `truncated` nói ra. Tệp có dấu "generated / DO NOT EDIT" được gắn cờ và
   ghi chú "không phải tệp để sửa".

### 2c.2 Điều kiện xong

- Agent gọi được từ một lượt trả lời; kết quả có dấu nội dung và trạng thái. ✔
- **Không** đường ghi nào được thêm: không hàm nào mở tệp để ghi, và đọc ngữ
  cảnh không cấp quyền sửa. ✔
- Sửa tệp ⇒ `stale`; xoá tệp ⇒ `gone`; hash không khớp ⇒ `stale` (không được
  nâng thành `current`); đường dẫn ra ngoài dự án ⇒ `unknown`. ✔
- Tìm kiếm **không** rời dự án của phiên: `../`, đường dẫn tuyệt đối sang dự án
  khác và `~` đều bị từ chối trước khi đọc. ✔

### 2c.3 Cách chạy (ngoài phiên chat)

Lớp này là mã Swift; phép đo của nó là `swift test` ở job Host tests của CI
(`Packages/ApelinAgent/Tests/ApelinAgentTests/CodeCitationToolTests.swift`).
Trên máy chỉ có `Scripts/quick-check.sh --full` (cổng cú pháp/khoá dịch, **không
kiểm kiểu**), vì máy không có bộ công cụ Swift đầy đủ.

**Nhưng máy CÓ `swiftc 5.9.2`** trong bootstrap, nên trước khi đẩy có thể tự
kiểm nhanh (đã dùng ở lát này):

1. `swiftc -typecheck <tệp mới>` cùng các mô-đun giả (`ApelinCore`, `KWWKAI`,
   `ScopedRoot`) — bắt lỗi kiểu trong vài giây. Đây là chỗ CI đã bắt hai lỗi mà
   cổng trên máy không thấy (`JSONValue` không có `stringValue`; helper `read(_:)`
   che `read(2)`).
2. Một tệp driver gộp cả lớp vào **một mô-đun**, dùng **đúng**
   `Packages/ApelinKit/Sources/ApelinCore/CanonicalPath.swift` và
   `MemorySource` thật, `ldid -S` rồi chạy: kiểm được cả bốn trạng thái, các
   đường dẫn bị từ chối, `truncated`, và hình dạng JSON.
3. **Lưu ý:** swiftc 5.9.2 **không** đọc dấu phẩy cuối dòng trong lời gọi hàm
   (Swift 6.1 mới cho) — bản sao để kiểm phải bỏ dấu phẩy ấy trước, nếu không sẽ
   thấy hàng loạt “unexpected ',' separator” giả.

### 2c.4 Bằng chứng

Ghi ở §9 và ở ghi nhớ `handoff` của lượt này (SHA commit, ba job CI, số bản).

### 2c.5 Chưa kiểm

- Chưa có **lượt chat thật** nào của mô hình tự gọi `code_citations` rồi tự gọi
  lại `check` sau khi sửa tệp.
- Chưa có **số đo** precision/recall so B0 (B01/B07 vẫn `blocked`).
- Nhãn hiển thị `Find citations` chưa nhìn thấy trên màn hình (máy không dựng
  được app; công cụ màn hình bị host chặn với chính Apelin).

## 2d. Lát cắt C3d — Cài đặt ▸ Ghi nhớ hiện trạng thái nguồn (đã làm, 14/12/2026)

Lát này là phần *giao diện* còn lại của K31 (mục 2 ở §3): C3b đã lưu nguồn và
biết trạng thái, nhưng người dùng chưa nhìn thấy gì. Đây là lát nhìn thấy được,
nên chữ phải đúng và có bản dịch tiếng Việt.

### 2d.1 Việc làm

1. **`MemoriesController`** — mỗi dòng ghi nhớ có nguồn thì thêm một phần
   `Nguồn: <đường dẫn> (<trạng thái>) · …` vào dòng phụ (nhiều nhất 3 dòng chữ).
   Trạng thái tính **một lần mỗi lần tải**, ngoài luồng chính (`Task.detached`),
   và đổi trạng thái thì dòng được vẽ lại (`statesChanged` như một thay đổi).
2. **`MemorySourceStates`** (mới, cùng tệp): `projectID` → thư mục dự án đã
   canonical hoá (`ProjectSummary.load()` + `DataFolder.app.project(named:)`),
   rồi hỏi từng nguồn bằng **`MemorySource.state(inRoot:)` của C3b** — một luật,
   một chỗ. Bản ghi toàn cục, và bản ghi của dự án máy này không còn, **không có
   gốc** ⇒ `unknown`, không bao giờ thành "còn đúng".
3. **`MemorySourceState.settingsName`** — năm trạng thái thành chữ, không chỉ
   màu: *còn đúng · đã đổi · đã mất · chưa ghim · không kiểm được*.
4. **`MemoryEditorController`** — thêm mục **Nguồn**: mỗi tệp một dòng (đường dẫn
   kèm `:dòng` khi có) và trạng thái; chân mục giải thích ngắn. **Vuốt một dòng**
   là **bỏ nguồn**, có hộp xác nhận, ghi nhớ vẫn giữ.
5. **Sửa gốc — nguồn bị xoá khi sửa ghi nhớ:** `save()` của màn sửa dựng lại bản
   ghi với `sources: nil`, nên chỉ sửa tiêu đề là **mất sạch nguồn** (và lần lưu
   sau không có gì để hồi sinh). Nay bản ghi mang `sources` hiện có vào lần lưu;
   bỏ một nguồn thì ghi lại **ngay** bằng `store.save(…, replacing: …)` với danh
   sách đã bớt, nên lần đọc sau **không hồi sinh** nguồn đã bỏ.
6. **Chữ mới:** 12 khoá en+vi trong `Apelin/Resources/Localizable.xcstrings`,
   thêm dòng, không sửa mục cũ (`extractionState: manual`, như các khoá ghi nhớ
   sẵn có).

### 2d.2 Điều kiện xong

- Mỗi mục có nguồn đều nói **dựa vào tệp nào** và tệp ấy **còn đúng / đã đổi /
  đã mất**, trong danh sách và trong màn sửa. ✔ (về mã)
- Người dùng bỏ được một nguồn; đọc lại ghi nhớ thì nguồn ấy **không quay lại**;
  ghi nhớ vẫn còn. ✔ (về mã)
- Sửa tiêu đề/nội dung **không** làm mất nguồn. ✔ (về mã)
- Không có đường ghi mới nào vào dự án: chỉ `MemoryStore` ghi `memories.json` như
  trước; đọc nguồn vẫn chỉ `open`+`read` để băm. ✔

### 2d.3 Bằng chứng

- `bash Scripts/quick-check.sh --full` — **11 đạt / 0 lỗi / 1 bỏ qua** (bản dịch
  cần `plutil` của macOS nên chạy ở CI).
- `swiftc -typecheck` (5.9.2 trong bootstrap) với SDK iPhoneOS 17.0 đã đăng ký:
  hai màn mới cùng `MemorySource`/`CanonicalPath`/`TableController`/
  `DiffableFirstFill`/`ListPacing` thật — **0 lỗi**, một cảnh báo `self` sẵn có
  ở dòng cũ. Ghi chú: 5.9.2 không đọc dấu phẩy cuối dòng trong danh sách tham số
  (Swift 6.1 mới cho), nên bản sao để kiểm đã bỏ dấu ấy trước.

### 2d.4 Chưa kiểm

- **Chưa nhìn thấy màn Cài đặt ▸ Ghi nhớ trên máy**: công cụ màn hình bị host chặn
  với chính Apelin. Sếp kiểm bằng: mở app → Cài đặt ▸ Ghi nhớ → chọn một ghi nhớ
  có nguồn → xem mục *Nguồn* và trạng thái từng tệp; vuốt một nguồn → *Bỏ nguồn*
  → thoát ra vào lại, nguồn ấy không quay lại; sửa tiêu đề rồi Lưu, các nguồn
  khác vẫn còn.
- Chưa có bản ghi thật nào do agent tạo kèm `sources` để nhìn trạng thái
  `stale`/`gone` trên máy; B07 vẫn chưa có số.

## 3. Còn lại của C3 (chưa làm — đừng đọc thành đã xong)

1. **Cạnh `call / import / type`:** cần resolver ngữ nghĩa cho ngôn ngữ đầu tiên
   B0 chọn; chưa có, nên chưa dựng. Chỉ thêm sau khi đo được, và phải kèm
   `resolution`/`confidence` tách rời.
2. **Bộ nhớ có nguồn (K31):** lát C3b (mục 2b) đã làm **nguồn + ghim nội dung +
   bốn trạng thái + kiểm hợp lệ + kiểm lưu/đọc**, gồm ca **bản ghi cũ vẫn đọc**
   và ca **xoá thì không hồi sinh** (đã có từ trước, `MemoryStoreTests`).
   **Lát C3d (mục 2d)** đã làm nốt **phía giao diện**: Cài đặt ▸ Ghi nhớ hiện
   nguồn và trạng thái từng tệp, bỏ được một nguồn, và sửa ghi nhớ không còn xoá
   nguồn. **Còn lại:** chưa có số đo cho B07.
3. **Chọn ngữ cảnh trong ngân sách token** và **đo precision/recall/latency** so
   B0 — chưa có số, nên mọi ô số để `chưa đo`, không điền 0.
4. **B01/B07 + holdout:** B0 ghi cả hai `blocked`; cần dựng fixture B01 (trùng tên
   + local shadowing) và B07 (ghi nhớ → đổi/xóa nguồn → phiên mới) rồi mới có số.
5. ~~**Nối trích dẫn vào luồng trả lời của agent**~~ — **đã làm ở C3c** (mục
   2c): công cụ `code_citations` (`resolve` + `check`), chỉ-đọc, chạy trên dự án
   của phiên. Còn lại của mục này: chưa có lượt chat thật nào gọi nó, và chưa
   hiện gì thêm trên giao diện.

## 4. Điều không được tuyên bố

- Không nói "hiểu toàn kho" khi mới một ngôn ngữ, một bộ parser.
- Không nói "ảnh hưởng chắc chắn" cho kết quả tĩnh; chỉ "ứng viên ảnh hưởng" kèm
  mức tin — `textual-reference` luôn là `confidence: low`.
- Không nói "đã xong C3" khi chưa đo B0/holdout; thiếu thì ghi `runtime-pending`.
- Không nói trích dẫn còn đúng khi chưa đối chiếu hash tại revision hiện tại.
- Không nói đọc ngữ cảnh cho phép sửa; quyền sửa vẫn thuộc C1 + approval.