# C2b — Chẩn đoán và báo cáo lỗi về đúng tệp/dòng (I21)

Trạng thái: **C2b-1 và C2b-2 đã viết mã (14/12).**
Lát cắt gồm hai phần tách build được, đã viết đủ. C2b-1 (revision → item → màn
chẩn đoán → editor mở tại dòng, đánh dấu cũ theo revision) và C2b-2 (màn «Báo cáo
lỗi» + dSYM → nguồn, thiếu/lệch thì nói rõ) đều có mã, `Scripts/quick-check.sh
--full` xanh, mô hình `DiagnosticItem` chạy thật trên máy 13/13
(`Scripts/ide-diagnostics-model.py`). Đang chờ CI và kiểm thật trên máy. Nối tiếp
C2a (`Documents/Plan/IDE-C2a.md`), nay **7/7 bước đạt trên máy**.

**C2b-1b (14/12) đã có mã:** workspace khai một script kiểm dưới khoá `check`
trong `apelin-project.json`; `apelin-build` chạy nó khi `projectCheck` được gọi
và đọc đầu ra JSON (`{"errors":[{path,line,column,message}]}`) thành chẩn đoán có
tệp/dòng/revision — qua đó màn Chẩn đoán của một **workspace** mới có mục để
chạm và nhảy. Script dùng: `Scripts/ide-diagnostics.py` (mở rộng thư mục thành
tệp `.swift` rồi gọi `check-swift-parse.py --json`). Phạm vi khai hiện tại:
`Apelin/Interface/Diagnostics`, `Apelin/Interface/Files`,
`Packages/ApelinKit/Sources/ApelinBuild` (15 tệp, ~10 giây).

## Mục tiêu

1. Chạy cổng kiểm phù hợp → nhận **diagnostic** có tệp/dòng/cột/mức độ/**revision**
   → **chạm về đúng dòng** trong editor.
2. Diagnostic thuộc **revision cũ** (nội dung tệp đã đổi) được **đánh dấu cũ**,
   **không đặt lên nội dung mới**.
3. Với báo cáo lỗi (crash): đọc report → **ghép đúng UUID/dSYM** → **tới nguồn**
   hoặc **báo không có symbol**; không bịa tên/vị trí.

## Phát hiện audit (dùng lại, không dựng mới)

- **Mô hình chẩn đoán đã có**: `ProjectDiagnostic` (`Packages/ApelinKit/Sources/
  ApelinProtocol/Operations/Project.swift`) mang `code`, `severity`
  (error/warning/note), `message`, `file`, `line`, `column`, `field`. Cổng kiểm
  của dự án (apelin-build) trả danh sách này qua `ProjectCheckResponse`
  (`AppOperation.projectCheck`). **Thiếu một trường: `revision`** — sẽ bổ sung
  tuỳ chọn (tương thích ngược).
- **Bộ phân tích chẩn đoán đã có**: `ToolDiagnostics.parse` (`Packages/ApelinKit/
  Sources/ApelinBuild/Diagnostics/ToolDiagnostics.swift`) đọc đầu ra clang/swiftc/
  ld dạng `file:line:column: severity: message` và trả về `ProjectDiagnostic`;
  đây là chỗ điền `revision` (băm tệp được nhắc tới, tính theo gốc dự án).
- **Cổng kiểm trên máy đã có đầu ra máy đọc được**: `Scripts/check-swift-parse.py
  --json` in `{"mode":…,"errors":[{"path","line","column","message"}…]}`; các cổng
  khác (accessibility, stale-strings…) in văn bản riêng theo định dạng của chúng.
- **Nền symbolicator đã có (E19)**: `Symbolicator` + `ProjectDSYMs` (`Packages/
  ApelinDiagnostics/Sources/ApelinCrashSymbols/`) ghép dSYM **theo UUID ảnh**
  (khớp thì khớp, không có thì để nguyên tên Apple ghi). Dịch vụ trả
  `CrashSymbolicateResponse` với `matchedImageUUIDs` và các khung
  `SymbolicatedFrame` **đã có `file` và `line`** (`Operations/Logs.swift`).
- **Editor đã có chỗ nhảy dòng**: `FileViewerViewController` (`Apelin/Interface/
  Files/`) đã có `goToLine()` dùng `FileEditorModel.offset(ofLine:)` (C2a thêm) và
  `moveCaret(to:)`; chỉ cần **một tham số `initialLine`** để mở thẳng tại dòng.
- Dự án Apelin là **workspace** (build ngoài): `projectCheck` gần như không có
  chẩn đoán cho nó (xem "Giới hạn").

## C2b-1 — Diagnostic → editor (tách build được, làm trước)

### Dữ liệu chẩn đoán

- Tái dùng `ProjectDiagnostic`; thêm **`revision: String?`** — **sha256 nội dung
  tệp tại thời điểm cổng kiểm chạy** (không phải revision của cả dự án).
- Nơi điền: `ToolDiagnostics.parse` (tệp nằm trong gốc dự án → băm, điền
  `revision`; không đọc được tệp → để `nil`), và các phát hiện của chính
  `ProjectCheck` (`ProjectCheck.swift`, ví dụ lỗi trên `apelin-project.json`).
- Trường tuỳ chọn ⇒ giao thức tương thích ngược: bản cũ vẫn đọc được, bản mới
  coi `nil` là **"revision không rõ"**.

### Đánh dấu chẩn đoán cũ (stale)

- **Nguồn revision thứ hai ở editor**: `FileVersion.sha256` mà `protectedEditOpen`
  đã trả (C1/C2a) — chính là revision của nội dung đang mở.
- Một item chẩn đoán giữ `(file, line, column, revision)`. Khi người dùng mở panel
  và chạm một item:
  - Băm lại tệp (qua `protectedEditOpen` hoặc đọc nhỏ) → **so với `revision` của
    item**.
  - **Khớp** → nhảy dòng, đặt đánh dấu (ví dụ nền dòng).
  - **Khác** → **đánh dấu item là "cũ"** (khác màu/biểu tượng + câu nói rõ), nhảy
    dòng vẫn cho phép nhưng **không** vẽ đánh dấu lên nội dung mới; nói rõ "vị trí
    có thể đã lệch".
  - **`revision` = nil** → coi là không rõ: hiện item, nhảy có cảnh báo, **không**
    đặt đánh dấu.
- Bất biến: **một đánh dấu gắn với đúng revision sinh ra nó**; revision đổi thì
  đánh dấu bị gỡ. Không lưu đánh dấu qua lần mở khác.

### "Cổng kiểm phù hợp"

- **Dự án apelin-build dựng từ mô tả**: chạy `AppOperation.projectCheck` (đã có),
  lấy `diagnostics`.
- **Giới hạn (ghi rõ, không hứa)**: workspace (như chính dự án Apelin) **không** có
  chẩn đoán từ `projectCheck`. Đường "chạy script kiểm của workspace rồi đọc
  `code-check.py --json`" cần **một thao tác chạy script mới trên host** — tách
  thành hạng mục riêng **C2b-1b**, không nằm trong lát này. Lát này vẫn có ích cho
  mọi dự án có mô tả dựng, và đặt sẵn adapter để C2b-1b chỉ việc đổ vào.

## C2b-2 — Báo cáo lỗi + dSYM → nguồn (tách build được, làm sau C2b-1)

- Gọi `crashSymbolicate(id:projectID:)` (đã có) cho một báo cáo; nhận
  `matchedImageUUIDs` và các khung `SymbolicatedFrame`.
- **Có symbol**: với mỗi khung có `file`/`line` **nằm trong gốc dự án** → quy về
  **đường dẫn tương đối** → mở editor tại dòng. Khung không nằm trong dự án (thư
  viện hệ thống) → hiện tên ảnh + symbol, **không** cố mở tệp.
- **Thiếu/sai symbol**: nếu `matchedImageUUIDs` rỗng, hoặc khung gãy không có
  `file`/`line`, hoặc dSYM lệch UUID → hiện **"Không có symbol cho ảnh này (không
  khớp dSYM/UUID)"**; **không bịa** tên tệp hay dòng.
- Bề mặt giao diện: một màn "Báo cáo lỗi" trong nhóm chẩn đoán (danh sách report
  qua `crashList`, tượng trưng hoá, các khung chạm được). **Chỉ đọc**, không ghi.

## Tệp sẽ sửa (danh sách cụ thể)

| Tệp | Việc | Phần |
|---|---|---|
| `Packages/ApelinKit/Sources/ApelinProtocol/Operations/Project.swift` | thêm `revision: String?` (tuỳ chọn) vào `ProjectDiagnostic` + `init` | C2b-1 |
| `Packages/ApelinKit/Sources/ApelinBuild/Diagnostics/ToolDiagnostics.swift` | điền `revision` = sha256 tệp cho chẩn đoán có vị trí | C2b-1 |
| `Packages/ApelinKit/Sources/ApelinProject/Project/ProjectCheck.swift` | điền `revision` cho phát hiện của chính check | C2b-1 |
| `Apelin/Interface/Diagnostics/DiagnosticItem.swift` | **mới** — model thuần `Foundation`: map `ProjectDiagnostic` → item; tính "cũ" theo revision; không phụ thuộc UIKit để chạy được bằng `swiftc` | C2b-1 |
| `Apelin/Interface/Diagnostics/DiagnosticsViewController.swift` | **mới** — chạy `projectCheck`, liệt kê item, chạm → mở editor tại dòng | C2b-1 |
| `Apelin/Interface/Diagnostics/CrashDiagnosticsViewController.swift` | **mới** — liệt kê report, tượng trưng hoá, khung → editor hoặc "không có symbol" | C2b-2 |
| `Apelin/Interface/Files/FileViewerViewController.swift` | thêm `initialLine: Int?` vào `init`; sau `beginEditing` gọi `moveCaret(to: draft.offset(ofLine:))` | cả hai |
| `Apelin/Interface/…` (điểm vào) | lối mở màn chẩn đoán từ màn dự án/root (một mục menu) | cả hai |
| `Apelin/Resources/Localizable.xcstrings` | khoá mới + bản dịch tiếng Việt | cả hai |
| `Documents/APELIN_IDE_ROADMAP.md` §14, `CA_NHAN_HOA.md` §9 | cập nhật mốc khi xong | — |

Mọi tệp thêm dấu `FORK-PERSONALISATION: IDE C2b …` trong chính tệp chứa nó.

## Tiêu chí đo (đóng khi có)

1. Fixture lỗi cú pháp → item chẩn đoán có `file/line/column/severity/revision`;
   chạm → editor mở **đúng tệp/dòng**.
2. Revision khớp → đánh dấu được đặt; đổi tệp (revision khác) → item bị đánh **cũ**,
   **không** đặt đánh dấu lên nội dung mới.
3. **100% diagnostic fixture nhảy đúng revision/dòng hoặc từ chối stale.**
4. Fixture crash **khớp dSYM** → chạm khung → editor **đúng tệp/dòng**.
5. Fixture crash **lệch UUID / thiếu dSYM** → báo **"không có symbol"**, không bịa
   tên/vị trí.
6. Không hồi quy C2a: mở/sửa/diff/lưu/xung đột/undo vẫn đúng.

## Bài kiểm

- **Model thuần trên máy** (bằng chứng máy, mẫu như `Scripts/ide-integration.py`):
  biên dịch `DiagnosticItem.swift` + ca kiểm bằng `swiftc`, chạy thật — kiểm map
  `ProjectDiagnostic` → item và phép tính "cũ" trên các cặp revision khớp/khác/nil.
- **Fixture chẩn đoán**: một tệp `.swift` cố ý sai cú pháp trong thư mục thử tách
  biệt (không phải một hệ worktree); chạy `Scripts/check-swift-parse.py --json`
  → JSON thật → nạp vào adapter → item đúng `path/line/column`. Thêm ca **sai cột**
  và **đường dẫn ngoài phạm vi dự án** (phải từ chối mở).
- **Fixture báo cáo lỗi**: tái dùng fixture có sẵn
  `Packages/ApelinDiagnostics/Tests/ApelinCrashSymbolsTests/Fixtures/`
  (`SpringBoard-2026-10-17-101500.ips`, `fixture.dylib` + `fixture.dylib.dSYM` khớp)
  cho ca **khớp**, và một bản **lệch UUID** cho ca **mismatch**; `ProjectSymbolicationTests`
  đã có nền — thêm ca adapter map `file/line` → mở editor / báo không symbol.
- **Cổng tĩnh**: `bash Scripts/quick-check.sh --full` xanh.
- **CI**: ba job (harness; check-parallel TRANSLATIONS=1; deb-all).
- **Lúc chạy trên app**: mở panel, chạm một item (khớp và cũ), và một khung crash —
  đọc bằng cây giao diện thật (Full mode cho phép đọc/điều khiển màn chính Apelin).

## Cách lùi

- **Giao thức**: `revision` là trường tuỳ chọn; bỏ nhánh điền là về hành vi cũ; bản
  đọc cũ vẫn đọc được bản mới.
- **App**: màn chẩn đoán là đường mới; `FileViewerViewController` chỉ thêm tham số
  `initialLine` **mặc định nil** ⇒ hành vi cũ nguyên vẹn. Không xoá dữ liệu người
  dùng, không đổi định danh.
- **Crash**: chỉ đọc; lùi bằng cách gỡ màn, không đụng gì trên đĩa.

## Rủi ro

- **Đường dẫn ngoài dự án**: report/báo cáo có thể chỉ tới tệp ngoài gốc dự án — map
  chỉ khi nằm trong gốc; ngoài thì từ chối mở, chỉ hiện tên.
- **Lệch UUID/dSYM**: không được suy đoán vị trí; `matchedImageUUIDs` là căn cứ.
- **Cột/dòng với Unicode**: `offset(ofLine:)` theo `utf16`; chẩn đoán đếm theo điểm
  mã có thể lệch trên tệp nhiều ký tự ngoài BMP — ghi nhận, kiểm bằng fixture.
- **Workspace không có chẩn đoán `projectCheck`** — đã tách C2b-1b, không hứa trong
  lát này.
- **Chạm tệp ngoài phạm vi/đường dẫn tuyệt đối lạ** trong report — cùng hàng rào
  "trong gốc dự án mới mở".

## Ràng buộc giữ

Dấu `FORK-PERSONALISATION` trong tệp chứa nó; không đổi package/bundle/project ID;
không force push; không tag/phát hành; không xoá dữ liệu người dùng; không nới
test; không tự khởi động lại dịch vụ nền.

## Kiểm thật trên máy (14/12, 0.4.186)

- **Đã kiểm, đạt**: menu dự án có «Chẩn đoán» và «Báo cáo lỗi» (tiếng Việt); màn
  Chẩn đoán mở, chạy `projectCheck` thật, hiện đúng một chẩn đoán của dự án này
  (`external.build` — workspace chưa khai `external`); màn Báo cáo lỗi liệt kê
  báo cáo thật trên máy và mở được; mở một `.ips` không phải crash thì hiện đúng
  câu «… is not a crash report.», không bịa khung.
- **Chưa kiểm**: chạm một chẩn đoán có **tệp + dòng** để nhảy vào editor và đánh
  dấu; đánh dấu chẩn đoán **cũ**; chạm một **khung crash** để mở editor; câu «không
  có ký hiệu». Lý do: máy này **không có dự án nào có mô tả dựng** (mọi dự án là
  workspace), nên `projectCheck` không sinh chẩn đoán kèm tệp/dòng; và không có
  báo cáo crash thật kèm dSYM khớp trên máy. Việc này thuộc **C2b-1b** (đường chạy
  script kiểm của workspace) hoặc cần một dự án dev có mô tả dựng.

