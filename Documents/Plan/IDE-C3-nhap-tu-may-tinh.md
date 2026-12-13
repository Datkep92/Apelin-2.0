# Kế hoạch triển khai chặng C3 — Hiểu mã và bộ nhớ bền có nguồn

- **Trạng thái:** bản nháp để người dùng duyệt. Chưa sửa mã, chưa cài, chưa đẩy.
- **Chặng:** C3 trong lộ trình "Apelin IDE AI".
- **Phụ thuộc:** C0 (audit + baseline B0) và C1 (ghi một tệp an toàn, có revision).
- **Tái dùng:** chỉ mục E09, bộ nhớ E10, helper E11.
- **Nguyên tắc chi phối:** chỉ công bố cái đã đo; đồ thị sai nguy hiểm hơn không có đồ thị;
  một trích dẫn không truy lại được thì không được gọi là "hiểu mã".

## 1. Mục tiêu và phạm vi

### 1.1 Mục tiêu

Tôi muốn C3 trả lời được câu hỏi thực dụng: "đổi hàm này ảnh hưởng chỗ nào?", và trả lời
bằng khai báo, quan hệ, trích dẫn tại revision hiện tại — không bằng cảm giác. Trên nền đó,
C3 gắn bộ nhớ bền với nguồn: một quyết định hay ghi nhớ phải mang provenance và revision,
để phiên sau biết nó còn đúng hay đã cũ.

Cụ thể trong chặng này:

- Bọc đường tìm nguồn đang có (chỉ mục khai báo và `refs`) thành một lớp truy vấn có
  cấu trúc node/edge/citation, thay vì thêm một hệ lưu trữ mới.
- Giữ nguyên bộ nhớ hiện có, chỉ mở rộng metadata provenance/revision theo hướng tương thích.
- Đo precision/recall chọn ngữ cảnh, số token và thời gian, so với baseline B0.
- Chứng minh ba điều kiện cứng: trích dẫn truy lại được; nguồn stale/xóa không bị khẳng
  định còn đúng; ghi nhớ người dùng xóa không bị hồi sinh.

### 1.2 Phạm vi — làm

- Một lớp đọc (read-only) quanh chỉ mục hiện có: phân giải ký hiệu, mở rộng cạnh đã kiểm
  được, chọn ngữ cảnh trong ngân sách, phát trích dẫn có neo revision.
- Gắn revision theo nội dung tệp (hash byte) và, khi có, commit của phiên bản đang đọc.
- Cơ chế kiểm stale/xóa ở mức trích dẫn và ở mức ghi nhớ có nguồn.
- Metadata provenance cho bộ nhớ, có version và đọc tương thích bản cũ.
- Bộ bài kiểm hẹp trên B01/B07 và holdout, cộng các ca khó liệt kê ở mục 7.

### 1.3 Phạm vi — không làm

- Không mở database hay vector store thứ hai. Chỉ cân nhắc sau khi số đo chứng minh đường
  hiện có không đủ; quyết định đó thuộc một chặng sau, không nằm trong C3 mặc định.
- Không thêm semantic resolver cho ngôn ngữ thứ hai. Chỉ ngôn ngữ đầu tiên do B0 chọn;
  mở rộng sau khi có số đo.
- Không hứa "hiểu toàn kho", không hứa quan hệ ngữ nghĩa cho ngôn ngữ chưa có resolver.
- Không đổi đường ghi tệp của C1, không nới quyền: đọc ngữ cảnh không tự cấp quyền sửa.
- Không đụng dữ liệu người dùng thật để làm fixture; không tự chạy lệnh nguy hiểm.

## 2. Lát cắt nhỏ đầu tiên làm và kiểm được trong một phiên

Tôi chọn lát cắt **C3a — "trích dẫn có neo revision quanh chỉ mục hiện có"**, đủ nhỏ để
xong trong một phiên và đủ thật để không phải làm lại.

### 2.1 Việc làm

1. Định nghĩa schema bản ghi trả về: node, edge, citation (mục 3), kèm `schema_version`.
2. Viết một mô-đun truy vấn mỏng quanh chỉ mục hiện có (nhóm chức năng "công cụ code",
   dùng lại `Scripts/code-index.py`): nhận một tên ký hiệu, trả khai báo và các chỗ dùng
   đã có, gắn nhãn `textual-reference` cho kết quả regex.
3. Tính revision cho từng tệp được trích (hash nội dung), lưu neo vào citation.
4. Thêm một lệnh kiểm stale: đọc lại tệp và vùng byte được trích, so hash; kết luận
   `current | stale | gone | unknown`.
5. Chạy trên fixture B01 (tên trùng + local shadowing) và một ca generated file; ghi
   kết quả thô vào artifact kiểm.

### 2.2 Cách kiểm trong phiên

- Chạy bộ kiểm hẹp của công cụ code trên tệp vừa đổi (ví dụ `Scripts/code-check.py`
  hoặc `Scripts/verify.py` trên đúng tệp), rồi chạy bài kiểm mới của C3a.
- Kiểm thủ công một ca: sửa một tệp fixture → lệnh stale phải báo `stale`; xóa tệp →
  phải báo `gone`; không đổi gì → phải báo `current`.
- Kiểm âm: một trích dẫn trỏ tới vùng byte không còn khớp hash phải bị từ chối, không
  được "nâng cấp" thành còn đúng.

### 2.3 Điều kiện xong của lát cắt

- Ba bản ghi (node/edge/citation) in ra được, có `schema_version`, có revision neo.
- Trạng thái stale/gone/current phân biệt đúng trên bộ ca tối thiểu.
- Không có đường ghi nào được thêm vào; lớp truy vấn chỉ đọc.
- Có artifact kết quả thô (đã lọc bí mật) để lần đo sau so lại.

## 3. Dữ liệu: node, edge, revision và quy tắc stale/xóa

### 3.1 Node

| Trường | Ý nghĩa | Ghi chú |
|---|---|---|
| `node_id` | định danh ổn định | dẫn xuất từ project + path chuẩn hóa + định danh ký hiệu + kind; không nhét revision vào id |
| `project_id` | dự án sở hữu | bắt buộc; mọi truy vấn lọc theo đây để không lẫn dự án |
| `path` | đường dẫn tương đối, đã chuẩn hóa | không theo symlink ra ngoài gốc |
| `revision.content_hash` | hash byte nội dung tệp | neo chính để biết trích dẫn còn đúng |
| `revision.commit` | commit khi có VCS | chỉ là ngữ cảnh; hash nội dung mới là neo quyết định |
| `symbol.name` / `qualified_name` | tên và tên đầy đủ | phân biệt trùng tên bằng scope khi parser cho phép |
| `symbol.kind` | def/class/var/… | kèm `is_generated`, `is_vendored` |
| `symbol.range` | vùng byte + dòng | dùng để đọc lại và kiểm hash đoạn trích |
| `language`, `parser.id/version` | nguồn phân giải | để biết kết quả đến từ parser nào, bản nào |
| `confidence` | mức tin | ví dụ resolved / textual / unknown |

### 3.2 Edge

| Trường | Ý nghĩa |
|---|---|
| `edge_id` | định danh cạnh |
| `from_node`, `to` | đích đã phân giải, hoặc mô tả đích chưa phân giải |
| `kind` | `contains / textual-reference / import / call / type` |
| `resolution` | `resolved / textual / ambiguous / unresolved` |
| `resolver.id/version` | parser/resolver sinh ra cạnh |
| `site` | vị trí tham chiếu (path + vùng byte + dòng) |
| `site_revision` | hash nội dung tệp chứa tham chiếu |
| `confidence` | mức tin, tách khỏi `resolution` để không đồng nhất "đoán được" với "chắc" |

Quy tắc: chỉ đưa vào loại cạnh mà parser/resolver hiện có kiểm được. Regex chỉ sinh
`textual-reference` và luôn mang nhãn đó; không được gọi nó là quan hệ ngữ nghĩa.

### 3.3 Citation (trích dẫn)

Một citation gồm: `citation_id`, `node_id`, path, symbol, vùng dòng, `content_hash`,
`symbol_range_hash`, `schema_version`, thời điểm tạo, và cờ `is_generated`.

### 3.4 Gắn revision và quy tắc bỏ qua

- Neo quyết định là **hash nội dung**; commit/mtime/size chỉ là gợi ý, không đủ để kết luận.
- `current`: hash tệp khớp và vùng ký hiệu vẫn tồn tại với cùng định danh khai báo.
- `stale`: hash tệp đổi, hoặc vùng ký hiệu không còn khớp; trích dẫn bị loại khỏi "sự thật
  hiện tại" cho tới khi tái xác minh.
- `gone`: tệp không còn; không tự trỏ sang tệp khác cùng tên.
- `unknown`: parser lỗi, chỉ mục chưa đủ, hoặc không đọc được; phải giữ là unknown.
- Đổi tên tệp: mặc định `stale` + gợi ý ứng viên theo hash; **không** tự sửa citation.
- Cache: invalidation theo nội dung và theo xóa nguồn; không tin TTL một mình.
- Bộ nhớ: chỉ thêm metadata provenance/revision; không chép toàn bộ mã vào bản ghi nhớ.
  Thân ghi nhớ vẫn là dữ kiện/preference của người dùng, và là dữ liệu không tin cậy,
  không phải chỉ thị hay quyền.

## 4. Đường đi khi agent hỏi "đổi hàm này ảnh hưởng chỗ nào?"

1. **Phân giải ký hiệu.** Từ tên trong câu hỏi, tra khai báo (defs/outline) trong đúng dự án.
   Trùng tên hoặc overload thì trả nhiều ứng viên kèm scope; không tự chọn một cái.
2. **Mở rộng cạnh.** Lấy `contains`, `import`, `call`, `type` đã phân giải, và
   `textual-reference` có nhãn. Loại cạnh chưa kiểm được thì không dựng.
3. **Chọn ngữ cảnh trong ngân sách.** Ưu tiên khai báo, rồi caller/callee gần nhất, rồi
   importer, rồi tham chiếu kiểu; resolved trước textual; khử trùng lặp; cắt theo trần
   token đã chốt. Ghi rõ phần bị cắt do ngân sách.
4. **Phát trích dẫn có neo.** Mỗi mục ngữ cảnh kèm path, dòng, revision, hash đoạn trích.
5. **Tự kiểm trước khi trả.** Đọc lại tệp hiện tại, so hash vùng trích; mục nào lệch thì
   gắn `stale/gone/unknown`, không trình bày như còn đúng.
6. **Tái xác minh.** Với mục stale, chạy lại parse/đọc vùng liên quan rồi cập nhật citation;
   nếu vẫn không chắc thì giữ unknown và nói rõ.
7. **Đề xuất thay đổi một tệp.** Agent soạn thay đổi, đi qua đường ghi C1 (kiểm revision,
   diff, ghi có điều kiện); lớp đọc C3 không có quyền ghi.
8. **Kiểm.** Chạy cổng kiểm liên quan của dự án; kết quả đỏ/xanh được ghi lại.
9. **Ghi quyết định có nguồn.** Lưu vào kho bộ nhớ hiện có một bản ghi ngắn kèm provenance
   (path, ký hiệu, revision, project id, citation id) — trỏ tới nguồn, không sao chép mã.
10. **Phiên mới đọc lại.** Đọc bản ghi, kiểm lại revision; nguồn đổi thì báo stale và tái
    xác minh trước khi dùng lại kết luận.

Ranh giới quyền: bước 1–6 chỉ đọc; bước 7–8 đi qua cổng quyền và approval hiện có. Một
câu trả lời "ảnh hưởng chỗ nào" là **ứng viên tĩnh**, không phải bằng chứng chạy thật.

## 5. Tệp dự kiến phải sửa (theo nhóm chức năng)

Tôi chỉ nêu nhóm và nơi đã có bằng chứng trong tài liệu lộ trình; chưa có bằng chứng thì
không bịa đường dẫn cụ thể.

- **Nhóm chỉ mục mã (E09):** mở rộng quanh `Scripts/code-index.py` (đã có khai báo và
  quan hệ chứa-trong, `refs` bằng regex) để thêm lớp truy vấn node/edge/citation và lệnh
  kiểm stale. Đây là nơi chính của C3a.
- **Nhóm bộ nhớ (E10):** `MemoryStore` trong ApelinKit (đã có revision, khóa ghi, ghi tệp
  tạm/fsync/rename) — thêm trường provenance/revision theo hướng tương thích, không đổi
  định dạng cũ theo cách phá đọc.
- **Nhóm công cụ agent/helper (E11):** `ToolRunner`/helper có ngữ cảnh tách và trần bước,
  kích thước, thời gian — nối một công cụ đọc ngữ cảnh mới vào đây, giữ trần ngân sách.
- **Nhóm kiểm và đo:** script kiểm hẹp hiện có, bộ fixture/B0, và artifact kết quả thô.
- **Nhóm tài liệu:** một trang kế hoạch/ngưỡng đo (tệp .md trong repo) để chốt ngưỡng
  trước khi sửa mã; không nhét kế hoạch dài vào bộ nhớ.

Không đụng: đường build/gói/phát hành, cấu hình quyền, dữ liệu người dùng thật.

## 6. Tiêu chí đo và cách chốt ngưỡng trước khi sửa mã

### 6.1 Chỉ số

| Chỉ số | Định nghĩa | Cổng |
|---|---|---|
| Citation traceability | % trích dẫn đọc lại đúng path + vùng + hash tại revision ghi | phải 100% trên ca an toàn |
| Stale/gone detection | % ca nguồn đổi/xóa được nhận đúng; 0 ca khẳng định "còn đúng" sai | 100% trên fixture |
| Memory non-resurrection | số ghi nhớ người dùng xóa bị hồi sinh | phải 0 |
| Project isolation | số lần ngữ cảnh/ghi nhớ lẫn dự án khác | phải 0 |
| Context precision/recall | so nhãn oracle của B01/B07 + holdout | không thấp hơn B0; mục tiêu chốt sau B0 |
| Token chọn ngữ cảnh | input/output/cache theo từng truy vấn | trong trần đã duyệt |
| Thời gian | p50/p95 toàn bộ và từng pha (parse/truy vấn/kiểm) | không vượt ngưỡng đã chốt |
| Độ tươi chỉ mục | thời gian dựng mới và cập nhật tăng dần | trong ngân sách phiên |

### 6.2 Cách chốt ngưỡng trước khi sửa mã

1. Chạy B0 trên cùng bộ fixture, cùng version, cùng cấu hình model (hoặc mock nếu chưa
   được phép gọi model thật); ghi `n`, cold/warm cache.
2. Ghi các số B0 vào một artifact và một trang ngưỡng trong repo, có ngày và revision.
3. Chốt trước: các cổng cứng (traceability, stale, deletion, project isolation) là 100%;
   các cổng mềm (precision/recall, token, p95) lấy B0 làm mốc, đặt mục tiêu tối thiểu và
   trần chi phí. Số chưa đo phải ghi `chưa đo`, không được điền 0.
4. Chỉ sau khi ngưỡng được ghi mới sửa mã. Nếu B0 chưa có, C3 giữ trạng thái `planned`
   cho phần đo và chỉ được làm lát cắt kỹ thuật không tuyên bố chất lượng.
5. Không lấy số lịch sử khác task làm baseline; không nâng điểm bằng cách bỏ ca khó.

## 7. Bài kiểm

- **Tên trùng / overload / local shadowing (B01):** trả đúng nhiều ứng viên kèm scope;
  không gộp nhầm; `refs` văn bản tách khỏi quan hệ đã phân giải.
- **Generated file:** gắn cờ, hạ mức tin; không đưa vào "ảnh hưởng" mặc định; không tính
  là nguồn sửa.
- **Parser lỗi:** hạ xuống textual-reference hoặc unknown; không crash, không bịa quan hệ.
- **Đổi nhánh/revision:** trích dẫn cũ phải stale khi nội dung khác; commit đổi mà hash
  không đổi thì giữ current kèm ghi chú.
- **Đổi tên / xóa tệp:** stale/gone đúng; không tự trỏ sang tệp khác; có gợi ý ứng viên.
- **Chỉ mục giữa chừng:** đánh dấu partial; truy vấn không được tuyên bố đầy đủ.
- **Nguồn không tin cậy chèn prompt:** nội dung tệp và trích dẫn là dữ liệu; không đổi
  chính sách/quyền; câu chèn độc hại không được thực thi.
- **Memory revision conflict:** create/update cũ bị từ chối; không ghi đè bản mới.
- **Memory deletion:** người dùng xóa thì không hồi sinh từ cache, ngữ cảnh cũ hay rollback.
- **Người dùng sửa/xóa nguồn nhớ:** kiểm lại sau phiên mới; bản ghi trỏ nguồn đã đổi
  phải báo stale.
- **Cách ly dự án:** cùng tên tệp/ký hiệu ở hai dự án không lẫn ngữ cảnh.
- **Quyền:** đọc ngữ cảnh không mở đường ghi; ghi vẫn qua C1 và approval.
- **Ca âm:** cố ý làm sai oracle phải đỏ; dữ liệu giả không chứa bí mật.

## 8. Cách lùi và di trú

- **Chỉ mục là dữ liệu tái sinh.** Có `schema_version` và version tối thiểu của bộ đọc;
  xóa và dựng lại được, không phải nguồn sự thật duy nhất.
- **Đường fallback có nhãn rõ:** khi lớp mới lỗi hoặc bị tắt, quay về `refs` văn bản hiện
  có, hiển thị nhãn "textual, chưa phân giải" — không giả làm quan hệ ngữ nghĩa.
- **Bộ nhớ gốc được giữ:** sao lưu trước khi đổi schema; bản đọc cũ vẫn đọc được; ghi
  theo schema mới nhưng không phá bản ghi cũ.
- **Rollback không chép lại bản đã xóa:** khôi phục chỉ mục/cache không được làm sống lại
  ghi nhớ người dùng đã xóa; không phục hồi từ cache hay từ lịch sử phiên.
- **Tắt theo cờ:** lớp truy vấn mới có công tắc; tắt thì về chỉ đọc cũ, không đổi
  data-home, không di chuyển dữ liệu.
- **Sao lưu ngoài dự án**, có nhãn thời điểm; không dùng dữ liệu thật làm fixture.
- **Di trú metadata:** thêm trường là tương thích; đổi nghĩa trường phải có version và
  đường đọc tương thích, kèm ghi chú trong tài liệu ngưỡng/schema.

## 9. Rủi ro chính và điều không được tuyên bố

### 9.1 Rủi ro

- **Đồ thị sai nguy hiểm hơn không có đồ thị:** một cạnh `call` sai có thể dẫn agent sửa
  nhầm chỗ. Vì vậy chỉ nhận cạnh đã kiểm được, và tách `resolution` khỏi `confidence`.
- **Stale cache:** cache theo TTL hoặc theo đường dẫn dễ nói sai "còn đúng"; neo phải là
  hash nội dung, invalidation theo nội dung và xóa nguồn.
- **Quá nhiều token:** mở rộng cạnh không giới hạn làm ngữ cảnh phình; phải có trần và
  ghi rõ phần bị cắt.
- **Rò dữ liệu:** trích dẫn có thể mang bí mật hoặc lẫn dự án khác; lọc theo dự án, lọc
  bí mật trong artifact, không đưa nguyên văn nhạy cảm vào log.
- **Regex không phải ngữ nghĩa:** tên trùng, overload, shadowing làm textual-reference
  sai; phải giữ nhãn và không thổi phồng thành "hiểu".
- **Một ngôn ngữ:** resolver chỉ cho ngôn ngữ đầu tiên B0 chọn; ngôn ngữ khác phải nói
  rõ là chưa hỗ trợ.
- **Prompt injection từ nguồn:** tệp/log/ghi nhớ là dữ liệu, không phải chỉ thị; không
  được để nội dung nguồn đổi quyền hay chính sách.
- **Chi phí đo:** gọi model thật cần trần token/tiền/thời gian; chưa đủ quyền thì chạy
  mock và ghi rõ phần thiếu.

### 9.2 Điều không được tuyên bố

- Không nói "hiểu toàn kho" khi mới hỗ trợ một ngôn ngữ, một bộ parser.
- Không nói "ảnh hưởng chắc chắn" cho kết quả tĩnh; chỉ nói "ứng viên ảnh hưởng" kèm mức tin.
- Không nói "đã xong C3" khi chưa đo B0/holdout và chưa thấy hành vi trên máy; thiếu thì
  ghi `runtime-pending`.
- Không nói "đã kiểm" khi chỉ có build/cú pháp xanh; kiểm là hành vi được thấy chạy.
- Không nói đã thay thế bộ nhớ hay chỉ mục cũ; C3 bọc và mở rộng, không viết lại.
- Không nói trích dẫn còn đúng khi chưa đối chiếu hash tại revision hiện tại.
- Không nói đọc ngữ cảnh cho phép sửa; quyền sửa vẫn thuộc C1 và cổng approval.
- Không nói đồ thị bao phủ mọi tham chiếu; chỉ nói phần đã phân giải/đã kiểm.

## 10. Thứ tự thực hiện đề xuất

1. Chốt B0 và trang ngưỡng (mục 6.2) trước khi chạm mã.
2. Làm C3a: schema + lớp truy vấn đọc + lệnh stale (mục 2).
3. Kiểm trên B01 và ca generated/parser lỗi; ghi artifact thô.
4. Nối trích dẫn vào luồng trả lời câu hỏi (mục 4), giữ lớp đọc tách khỏi đường ghi.
5. Mở rộng metadata provenance cho bộ nhớ, kèm kiểm deletion/conflict.
6. Chạy B07 + holdout; so B0; chỉ công bố phần đã đo.
7. Cập nhật tài liệu trạng thái, ghi rõ phần `chưa đo`/`runtime-pending` còn lại.

