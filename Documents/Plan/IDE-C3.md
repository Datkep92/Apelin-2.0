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

## 3. Còn lại của C3 (chưa làm — đừng đọc thành đã xong)

1. **Cạnh `call / import / type`:** cần resolver ngữ nghĩa cho ngôn ngữ đầu tiên
   B0 chọn; chưa có, nên chưa dựng. Chỉ thêm sau khi đo được, và phải kèm
   `resolution`/`confidence` tách rời.
2. **Bộ nhớ có nguồn (K31 — `blocked`):** mở rộng `MemoryRecord` thêm metadata
   provenance/revision theo hướng tương thích (không đổi định dạng cũ theo cách
   phá đọc), kèm kiểm **deletion** (xóa thì không hồi sinh) và **conflict**
   (`MemoryStore` đã có `revision` + `flock`, dùng lại). Chưa làm.
3. **Chọn ngữ cảnh trong ngân sách token** và **đo precision/recall/latency** so
   B0 — chưa có số, nên mọi ô số để `chưa đo`, không điền 0.
4. **B01/B07 + holdout:** B0 ghi cả hai `blocked`; cần dựng fixture B01 (trùng tên
   + local shadowing) và B07 (ghi nhớ → đổi/xóa nguồn → phiên mới) rồi mới có số.
5. **Nối trích dẫn vào luồng trả lời của agent** (mục 4 của bản nháp): chưa nối;
   hiện chỉ là công cụ dòng lệnh.

## 4. Điều không được tuyên bố

- Không nói "hiểu toàn kho" khi mới một ngôn ngữ, một bộ parser.
- Không nói "ảnh hưởng chắc chắn" cho kết quả tĩnh; chỉ "ứng viên ảnh hưởng" kèm
  mức tin — `textual-reference` luôn là `confidence: low`.
- Không nói "đã xong C3" khi chưa đo B0/holdout; thiếu thì ghi `runtime-pending`.
- Không nói trích dẫn còn đúng khi chưa đối chiếu hash tại revision hiện tại.
- Không nói đọc ngữ cảnh cho phép sửa; quyền sửa vẫn thuộc C1 + approval.