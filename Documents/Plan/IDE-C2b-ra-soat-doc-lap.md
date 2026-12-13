# Rà soát độc lập C2b — chẩn đoán theo dấu nội dung, mở tệp đúng dòng, báo cáo lỗi ghép dSYM

- **Order**: `reviewc2b2`
- **Bản được rà**: `c2b.diff` — 14 tệp, +937/−17, 1.163 dòng (thư mục chia sẻ `~/Documents/Apelin`).
- **Mốc đối chiếu**: repo `Apelin-2.0` tại `fdb33b5` (`origin/main`), cây sạch.
- **Ngày rà**: 2026-12-14.

## 0. Cách rà và giới hạn

- Đọc toàn bộ bản khác biệt, rồi đọc mã hiện có mà nó dựa vào: `Apelin/Interface/Files/FileViewerViewController.swift`, `FileEditorModel.swift`, `Packages/ApelinKit/Sources/ApelinProtocol/Operations/{Project,Files,Logs}.swift`, `ApelinProject/Project/ProjectCheck.swift`, `ApelinBuild/.../ToolDiagnostics.swift`, `Apelind/Session/Files/ProtectedEditPolicy.swift`, `ApelinProtocol` fixtures.
- Đã chạy: `git apply --check` toàn bộ (hỏng **chỉ** hai tệp tài liệu, xem §4), `git apply --check --include=` cho mã/cấu hình/script (sạch), và `python compile()` cho `Scripts/ide-diagnostics-model.py` (cú pháp Python hợp lệ).
- **Không** có macOS/`swiftc`/thiết bị trong phiên này: không tự build, không chạy CI, không kiểm trên máy. Mọi kết luận về hành vi lúc chạy là suy ra từ mã và dữ liệu mẫu, không phải quan sát máy. Không sửa mã; chỉ đọc.
- Các số dòng dưới đây ghi theo **dòng của `c2b.diff`**; với tệp mới, ghi thêm dòng trong tệp mới (dòng mới = dòng diff − phần đầu hunk).

## 1. Tóm tắt thay đổi

- **Giao thức/dữ liệu**: `ProjectDiagnostic` thêm `revision: String?` (`sha256:<hex>` của tệp lúc chạy kiểm), mặc định `nil`; không đổi `protocolVersion`, không phá kiểu mã hoá cũ.
- **Dịch vụ nền/build**: `ToolDiagnostics.parse` điền `revision` cho từng tệp nó nêu (đọc tệp, băm bằng `CanonicalJSON.sha256Tag`; thêm `import ApelinProject`); `ProjectCheck` điền `revision` cho chẩn đoán có `file` tương đối.
- **Giao diện mới — Chẩn đoán**: màn `DiagnosticsViewController` trong menu dự án, chạy `projectCheck(projectID:)`, liệt kê chẩn đoán, chạm để mở editor; so hash tệp hiện tại với `revision` để đánh dấu “đã cũ”; mở tại dòng nếu có.
- **Giao diện mới — Báo cáo lỗi**: màn danh sách + chi tiết `CrashDiagnosticsViewController`/`CrashReportViewController` trong menu dự án; dùng `crashList()` và `crashSymbolicate(id:projectID:)` sẵn có; hiện backtrace, nói rõ khi không khớp dSYM/UUID; chạm một khung để mở tệp tại dòng.
- **Editor**: thêm `EditorJump` (`.diagnostic(line:revision:)` / `.location(line:)`), nhảy tới dòng khi mở; chỉ tô sáng dòng chẩn đoán khi revision khớp; ngược lại hiện cảnh báo “vị trí có thể đã lệch”; xoá tô sáng ở lần sửa đầu.
- **Menu, chuỗi, phiên bản, tài liệu**: hai mục menu mới; 16 khoá dịch en/vi; `0.4.186`/`370`; roadmap I20 `done`, I21 `in-progress`; sửa `IDE-C2a.md`, `IDE-C2b.md`.
- **Kiểm thử**: chỉ thêm `Scripts/ide-diagnostics-model.py` (13 ca cho `DiagnosticItem`, chạy trên thiết bị); không thêm test Swift nào.
- **Ảnh hưởng ai**: người dùng trên máy (hai màn mới, cảnh báo khi mở tệp), worker build (băm thêm mỗi tệp có chẩn đoán, mỗi bước), và việc đọc crash. Không thêm đường **ghi** mới; đường ghi vẫn là `protectedEditOpen/Commit` của C1.

## 2. Lỗi tiềm ẩn (giảm dần theo mức nghiêm trọng)

### 2.1. [Cao — chặn CI] Thiếu khoá dịch `Checking…` trong catalogue

- **Chỗ**: `Apelin/Interface/Diagnostics/DiagnosticsViewController.swift` (mới) dòng 79; `CrashDiagnosticsViewController.swift` (mới) dòng 74 và 205; `c2b.diff:80, 211, 505`. Catalogue: `Apelin/Resources/Localizable.xcstrings:3434` chỉ có `Checking.` (dấu chấm), bản khác biệt thêm 16 khoá khác (`c2b.diff:818–846`) nhưng **không** thêm `Checking…` (dấu ba chấm).
- **Vì sao sai**: `Makefile:583` chạy `check-catalog-keys.py` sau build, so `.stringsdata` của compiler với catalogue; `String(localized: "Checking…")` là literal được trích xuất, không có trong catalogue ⇒ khoá thiếu ⇒ **job build của CI đỏ** (`ci.yml` chạy `make deb-all` → `build`). `check-translations.py` không bắt được vì nó chỉ đọc các khoá đã có trong catalogue. Trên máy, người dùng tiếng Việt cũng thấy chữ Anh “Checking…”.
- **Sửa tối thiểu**: thêm khoá `Checking…` (en + vi, ví dụ “Đang kiểm tra…”) hoặc thay ba chỗ bằng khoá đã có `Checking.`.

### 2.2. [Cao] Khung crash nhảy tới dòng mà không kiểm nguồn đã đổi — dữ liệu cũ bị coi là mới

- **Chỗ**: `CrashReportViewController` (mới) dòng 226–250 (`apply`, dựng `Row`), 276–293 (`open`, `jump: row.line.map { .location(line: $0) }`); `FileViewerViewController.swift` `jumpTo` (`c2b.diff:720–739`, nhánh `.location: break`).
- **Vì sao sai**: `.location` không mang `revision`; `jumpTo` luôn `moveCaret` tới dòng, không so gì với nội dung hiện tại. Dòng trong dSYM thuộc **bản build đã crash**; nếu tệp nguồn đã sửa sau build (rất thường), editor mở **tệp mới tại dòng cũ**, im lặng, không cảnh báo. Việc dSYM khớp UUID chỉ chứng minh khớp *nhị phân*, không chứng minh nguồn hiện tại trùng nguồn lúc build. Đây đúng loại “dữ liệu cũ bị coi là mới” mà order ưu tiên, và trái với ý “không bịa nguồn/vị trí” ghi ở đầu tệp.
- **Sửa tối thiểu**: trước khi `moveCaret` cho `.location`, kiểm độ mới: ghi digest nguồn vào bản ghi build (hoặc ít nhất so `mtime` tệp với thời điểm build/dSYM); nếu tệp đổi sau build thì **không nhảy**, hiện “dòng này thuộc bản build cũ”, cho người dùng tự chọn “mở tại dòng”. Hoặc bỏ hẳn nhảy tự động cho khung crash.

### 2.3. [Cao] Màn Chẩn đoán không có nguồn chẩn đoán mang dòng — mục tiêu C2b-1 không chạy với dữ liệu thật

- **Chỗ**: `DiagnosticsViewController.load` (mới) dòng 74–101 gọi duy nhất `ApelinService.app.projectCheck(projectID:)`. `ProjectCheck.add` (`Packages/ApelinKit/Sources/ApelinProject/Project/ProjectCheck.swift:76–92`) **không có tham số `line`/`column`**; mọi chẩn đoán của nó đều không dòng. Fixture thật `Packages/ApelinKit/Sources/ApelinReplay/Fixtures/replies.json` (các `projectCheck`) chỉ có `{"code":"install.service", …, "severity":"note"}`, không `file`, không `line`.
- **Vì sao sai**: với dữ liệu thật, `DiagnosticItem.line == nil` ⇒ `jump = nil` ⇒ không bao giờ “mở đúng dòng”; chạm mục thường gặp nhất (`install.service`, không `file`) lại hiện hộp “chẩn đoán chỉ tới vị trí ngoài dự án” (sai, xem 2.4). Phần “đánh dấu cũ” cũng chỉ chạy cho `apelin-project.json` (mục duy nhất có `file`) và chỉ **sau khi chạm** (`staleRows.insert` ở `open`, mới dòng 143–144; cell đọc `staleRows` ở dòng 195), không đánh dấu lúc tải danh sách. Như vậy tiêu chí “fixture nhảy đúng revision/dòng hoặc từ chối stale” không thể đạt bằng màn này.
- **Sửa tối thiểu**: nối thêm nguồn chẩn đoán **có dòng** — kết quả build gần nhất (`ToolDiagnostics` đã có `line`/`column`/`revision`) — vào cùng danh sách/một mục riêng; hoặc, nếu màn chỉ để kiểm mô tả dự án, đổi tên thành “Project Check”, bỏ mũi tên mở khi `line == nil` và bỏ lời hứa “mở tại dòng”. Đánh dấu stale ngay khi tải cho mục có `file`.

### 2.4. [Trung bình–cao] `file == nil` bị báo là “ngoài dự án” (cả hai màn)

- **Chỗ**: `DiagnosticsViewController.open` (mới) dòng 134–140: `guard let relative = item.projectRelativePath` rồi `presentNotice(... "vị trí ngoài dự án" …)`. `CrashReportViewController.open` (mới) dòng 276–281: cùng lỗi với tiêu đề “Frame Outside the Project”.
- **Vì sao sai**: `projectRelativePath` trả `nil` cho **ba** trường hợp: không có `file`, đường dẫn tuyệt đối, hoặc có `..`. Khung crash không có `file` thường vì **không khớp dSYM**, không phải vì “ngoài dự án”. Người dùng bị chỉ sai nguyên nhân; với chẩn đoán `install.service`, thông báo hoàn toàn sai.
- **Sửa tối thiểu**: rẽ nhánh theo `item.file == nil` / `frame.file == nil` trước: “mục này không nêu tệp” (chẩn đoán) và “khung này không có thông tin nguồn (không khớp dSYM)” (crash); chỉ dùng thông báo “ngoài dự án” khi **có** đường dẫn mà không ánh xạ được vào dự án.

### 2.5. [Trung bình–cao] Ánh xạ đường dẫn khung bằng “đuôi khớp”: mở nhầm tệp/thư mục, không kiểm quyền

- **Chỗ**: `CrashReportViewController.projectRelativePath` (mới) dòng 263–274; dùng ở `apply` (dòng 246) và `open` (dòng 276–293).
- **Vì sao sai**:
  - Vòng `for start in components.indices` nhận **bất kỳ** đuôi nào `fileExists` dưới gốc dự án. Một đường dẫn build không nằm trong dự án (máy CI, dự án khác, hoặc báo cáo do tiến trình khác tạo) có thể khớp nhầm tệp cùng tên/đuôi trong dự án này; người dùng thấy **nguồn khác** ở dòng của khung. Đây là “bịa nguồn” bằng heuristic, trái với chú thích đầu tệp (“a path that matches no existing project file is left alone” — nhưng khớp đuôi không chứng minh cùng tệp).
  - `fileExists` trả `true` cho **thư mục**, nên một khung có thể “mở” một thư mục và editor báo “Unable to read file.”
  - Không canonical hoá: nếu trong dự án có symlink trỏ ra ngoài (hoặc vào install root), `open` chuyển `root + "/" + relative` cho `FileViewerViewController`; `protectedEditOpen` canonical hoá rồi **cho phép** đường dẫn nằm trong install root (`ProtectedEditPolicy.swift:75–79`), tức là tệp hệ thống có thể được mở để sửa qua đường dẫn do báo cáo lỗi chỉ ra. `showReadOnly` lại đọc thẳng `path` khi host từ chối (`FileViewerViewController.swift:127`), nên nội dung ngoài dự án vẫn có thể bị hiển thị.
  - Danh sách crash là toàn máy (xem 2.11), nên khả năng khung của app khác rơi vào nhánh này là thật.
- **Sửa tối thiểu**: canonical hoá ứng viên bằng `CanonicalPath.resolve`, yêu cầu tiền tố canonical **bằng** canonical gốc dự án và là tệp thường (không phải thư mục, không phải symlink); nếu đuôi khớp mơ hồ (nhiều ứng viên) thì trả `nil`. Tốt hơn: chỉ nhận đường dẫn bắt đầu bằng gốc dự án (sau canonical) hoặc một tiền tố build đã biết; bỏ hẳn quét đuôi.

### 2.6. [Trung bình] `revision == nil` bị biến thành cảnh báo “vị trí có thể đã lệch”; danh sách không có trạng thái “không rõ”

- **Chỗ**: `DiagnosticItem.staleness` (mới) dòng 63–67 trả `.unknown` khi `revision == nil`; `FileViewerViewController.jumpTo` (`c2b.diff:728–737`) lại xử lý “không phải khớp” bằng `presentNotice("Position May Have Shifted")`. `DiagnosticsViewController` chỉ đánh dấu `.stale` (dòng 143–144), không hiển thị `.unknown`.
- **Vì sao sai**: app mới nói chuyện với host cũ (hoặc phiên `apelind` chưa khởi động lại sau khi cài) sẽ nhận `revision = nil` cho **mọi** chẩn đoán ⇒ mỗi lần chạm đều bị cảnh báo “tệp đã đổi” dù không đổi; trạng thái trong danh sách (không đánh dấu) và trong editor (cảnh báo) mâu thuẫn. Đây cũng là đường của fixture replay (payload cũ không có `revision`).
- **Sửa tối thiểu**: `nil` ⇒ mở bình thường, **không** tô sáng, **không** cảnh báo (hoặc một câu trung tính “không có dấu nội dung để đối chiếu”); nếu muốn, hiện nhãn “không rõ” trong danh sách.

### 2.7. [Trung bình] Băm cả tệp trên luồng chính khi chạm

- **Chỗ**: `DiagnosticsViewController.currentRevision` (mới) dòng 127–132, gọi từ `open` (dòng 134–155), mà `open` chạy trong `didSelectRowAt` (mới dòng 209–212) trên main actor.
- **Vì sao sai**: `Data(contentsOf:)` + SHA-256 đồng bộ, không giới hạn kích thước; dự án có tệp lớn (log, asset, tệp sinh) sẽ treo giao diện ở lần chạm. `ProtectedEditPolicy` có `maximumBytes` cho editor, nhưng đường băm này không dùng.
- **Sửa tối thiểu**: băm trong `Task.detached` (hoặc task async), cập nhật hàng trên main actor; bỏ qua/không kết luận khi tệp lớn hơn ngưỡng của editor.

### 2.8. [Trung bình] Mục “đã cũ” vẫn bị ghim con trỏ vào dòng cũ

- **Chỗ**: `DiagnosticsViewController.open` (mới) dòng 134–155: đánh dấu `staleRows` rồi **vẫn** đẩy `FileViewerViewController` với `.diagnostic(line: …)`; `jumpTo` (`c2b.diff:720–739`) `moveCaret` trước khi kiểm revision.
- **Vì sao sai**: danh sách nói “đã cũ — tệp đã đổi”, nhưng editor vẫn đặt con trỏ ở dòng cũ (chỉ thêm cảnh báo). Trái với ý “không ghim lên nội dung mới” và với tiêu chí “từ chối stale”; người dùng dễ tưởng dòng đó đúng.
- **Sửa tối thiểu**: khi `.stale`, mở với `jump: nil` (về vị trí đã nhớ/đầu tệp) và giữ nhãn + cảnh báo; chỉ nhảy khi người dùng chọn “vẫn mở tại dòng”.

### 2.9. [Thấp–vừa] `jump` là “một lần” nhưng bị lặp sau “Tải lại từ đĩa”

- **Chỗ**: `FileViewerViewController` khai báo `private let jump` (`c2b.diff:674–675`); nhánh áp dụng trong `beginEditing` (`c2b.diff:697–707`); `reloadFromDisk` (`FileViewerViewController.swift:378–383`) gọi `openForEditing()` → `beginEditing` lần nữa.
- **Vì sao sai**: sau khi người dùng chọn “Reload from Disk”, editor nhảy lại tới dòng chẩn đoán/khung (và với chẩn đoán, có thể cảnh báo “vị trí có thể đã lệch” lần nữa), đè lựa chọn của người dùng.
- **Sửa tối thiểu**: đổi thành `private var jump`, đặt `nil` sau lần `jumpTo` đầu tiên.

### 2.10. [Thấp] Xoá tô sáng sai dải sau khi sửa; thuộc tính gõ có thể giữ nền vàng; cảnh báo trình bày giữa lúc push

- **Chỗ**: `FileViewerViewController.highlight` (`c2b.diff:741–753`), `clearHighlight` (`c2b.diff:755–764`), `textViewDidChange` (`c2b.diff:772–774`).
- **Vì sao sai**: `highlightRange` là `NSRange` cố định; mọi lần gõ trước dải làm dải dịch, nên `removeAttribute` có thể xoá nền ở **đoạn khác** hoặc để lại nền vàng. Con trỏ đặt ở đầu dòng đã tô, nên thuộc tính gõ (`typingAttributes`) có thể thừa hưởng nền vàng cho ký tự mới. Ngoài ra `jumpTo` gọi `presentNotice` ngay trong `beginEditing`, tức trong lúc push đang chạy (host trả lời nhanh) — alert có thể bị bỏ/warning “not in the window hierarchy”.
- **Sửa tối thiểu**: ở lần sửa đầu, xoá `.backgroundColor` trên **toàn bộ** `textStorage` (hoặc tô lại sau khi sửa), đặt lại `typingAttributes`; hoãn `presentNotice` tới `viewDidAppear`/vòng lặp kế tiếp.

### 2.11. [Thấp] Danh sách crash là toàn máy, không lọc dự án; dòng trạng thái hiển thị `suspects`; một thông điệp sai

- **Chỗ**: `CrashDiagnosticsViewController.load` (mới) dòng 70–90 gọi `crashList()` không tham số; `CrashListRequest` chỉ có `process`/`since` (`Logs.swift:91–101`), mặc định `nil` = mọi tiến trình. `CrashReportViewController.apply` (mới) dòng 226–240 đặt `status = response.suspects.joined(...)` khi khớp UUID, và dùng “No symbols were matched for this report.” khi `matchedImageUUIDs` khác rỗng nhưng `crashedThread` rỗng.
- **Vì sao sai**: màn nằm trong menu một dự án nhưng liệt kê crash của **mọi** app trên máy; dễ hiểu nhầm là crash của dự án, và làm tăng khả năng ánh xạ nhầm ở 2.5. `suspects` là danh sách image nghi ngờ, không phải trạng thái; khi đã khớp image mà không có frame thì câu “No symbols were matched” sai.
- **Sửa tối thiểu**: lọc `crashList(process:)` theo tên tiến trình/sản phẩm của dự án (lấy từ mô tả build/package), hoặc ghi rõ “crash toàn máy” và tắt ánh xạ tệp cho tiến trình không khớp. Tách dòng “đã khớp N image / không có frame” khỏi danh sách `suspects`.

## 3. Thiếu kiểm thử

Bản khác biệt chỉ có **một** kiểm thử mới (`Scripts/ide-diagnostics-model.py`, 13 ca cho `DiagnosticItem`), và nó chỉ kiểm ánh xạ thuần với item tự tạo — không chạm màn hình, không chạm hashing thật, không chạm đường dẫn. Những ca nên có:

1. **`ToolDiagnostics` + revision**: gốc tạm có `Sources/Tweak.m` thật → `revision != nil` và bằng `CanonicalJSON.sha256Tag`; tệp tuyệt đối/không tồn tại → `nil`; cùng tệp xuất hiện nhiều dòng → chỉ đọc một lần. Lưu ý: `BuildUnitTests.swift:66` hiện **chỉ qua** vì `projectRoot = "/p/Hello"` không tồn tại (revision `nil`); nếu ai đổi sang gốc thật, test sẽ đỏ — cần khẳng định rõ `nil`/khác `nil`.
2. **`ProjectCheck` + revision**: chẩn đoán có `file` = `apelin-project.json` → `revision != nil`; chẩn đoán `file == nil` → `nil`; đường dẫn tuyệt đối → `nil`.
3. **Tương thích mã hoá**: decode `ProjectDiagnostic`/`ProjectCheckResponse` JSON **không** có `revision` → `nil`; encode với `nil` không làm hỏng; fixture replay cũ vẫn decode.
4. **Hash liên tiến trình**: một test khẳng định chuỗi app tính (`CryptoKit` + `"sha256:"`) **bằng** `CanonicalJSON.sha256Tag` của host cho cùng bytes — đây là bất biến then chốt của cả C2b, hiện không được kiểm ở đâu.
5. **`DiagnosticItem`**: `.unknown` vs `.stale`; `projectRelativePath` với `/abs`, `../x`, `a/../b`, `./a`, `a//b`, rỗng; `canOpen` khi tệp không có trên đĩa.
6. **`EditorJump`/`jumpTo`**: dòng 0/âm/quá cuối; `revision nil` (không cảnh báo); `revision` lệch (không tô, có cảnh báo); dòng có emoji (UTF-16); **một lần** sau “Reload from Disk”; tô sáng bị xoá đúng sau khi sửa làm dải dịch.
7. **Ánh xạ khung crash**: đường dẫn tuyệt đối trong gốc (cả `/var` và `/private/var`), đường dẫn máy build khớp đuôi, **hai** tệp cùng đuôi (mơ hồ → `nil`), đuôi là thư mục, symlink trong dự án trỏ ra ngoài, `file == nil` (phải nói “không có thông tin nguồn”), `matchedImageUUIDs` khác rỗng nhưng không có frame.
8. **Màn Chẩn đoán**: một mục “cũ” phải được đánh dấu **ngay khi tải**; một chẩn đoán **có dòng** (từ build) phải mở đúng dòng — hiện dữ liệu `projectCheck` không có, nên test này sẽ đỏ ngay, đúng là điều cần thấy.
9. **Phạm vi crash**: quyết định và kiểm rằng crash của app khác **không** hiện (hoặc hiện nhưng không ánh xạ), thay vì im lặng.
10. **Trên máy**: dự án có lỗi biên dịch → sửa tệp → chạm chẩn đoán cũ (không ghim/tô); crash từ build cũ (không nhảy hoặc cảnh báo); crash không có dSYM (khung chỉ có địa chỉ, không bịa file/dòng); dự án chưa có `projectID` (thông báo đúng); và chạy `make check`/`check-catalog-keys` để bắt lỗi 2.1.

## 4. Tương thích

- **Giao thức**: thêm trường **tuỳ chọn** vào struct `Codable`; Swift tổng hợp dùng `decodeIfPresent` cho optional nên payload cũ (không có `revision`) decode thành `nil`, payload mới tới app cũ bị bỏ qua khoá lạ. Không cần tăng `protocolVersion`. App mới + host cũ chạy được, nhưng rơi vào hành vi 2.6 (cảnh báo mọi mục) — đây là điểm tương thích **hành vi**, không phải lỗi decode.
- **Bằng nhau/dedup**: `ProjectDiagnostic` là `Equatable` và đang được dùng để chống lặp (`BuildWorker.swift:437–441`, `seen.contains(diagnostic)`). `revision` vào phép bằng nghĩa là cùng một chẩn đoán ở hai bước build chỉ bị coi là trùng khi nội dung tệp y hệt; nếu bước build ghi lại tệp nguồn giữa chừng, chống lặp có thể hụt (hiếm). Cân nhắc so khớp không gồm `revision` cho mục đích dedup.
- **Fixture/replay**: các payload `projectCheck`/build cũ thiếu `revision` vẫn decode (`nil`), không có test nào khẳng định điều đó; app replay sẽ đi vào nhánh 2.6 nếu màn Chẩn đoán được chạy trên replay.
- **Áp bản vá**: `git apply --check` toàn bộ **chỉ hỏng** `Documents/Plan/IDE-C2a.md` (nội dung khác) và `Documents/Plan/IDE-C2b.md` (**không có trong cây này**); mọi hunk mã/cấu hình/script áp sạch (`--include=` trả 0). Nghĩa là phần mã tái lập được, phần tài liệu thì không: bản gửi trước (chứa `IDE-C2b.md` và bản sửa `IDE-C2a.md`) không có trong repo này. Người viết nên rebase hai hunk tài liệu lên cây hiện tại.
- **Tài liệu mâu thuẫn**: trong chính bản khác biệt, triệu chứng lỗi `fdb33b5` bị đảo: dòng cũ «Khôi phục bản sao luôn báo «Không khôi phục được»» (`c2b.diff:882`) → dòng mới «… luôn báo «Khôi phục được»» (`c2b.diff:885–886`). Bản ghi trong cây này (`Documents/Plan/IDE-C2a.md:3`) lại nói kiểm hành vi lúc chạy **còn pending**, trong khi roadmap đổi I20 thành `done` (`c2b.diff:869`). Một trong ba nguồn sai; sửa lại theo đúng bằng chứng máy/CI trước khi tuyên bố xong.
- **Phiên bản**: `0.4.184/368` → `0.4.186/370` nhảy cóc 185/369 (có lẽ là bản gửi trước). Không phải lỗi, nhưng cho thấy mốc so sánh không đầy đủ; nhớ tạo `Documents/Releases/0.4.186.md` trước khi gắn tag nếu phát hành.
- **Cổng biểu tượng**: `ladybug`/`stethoscope` phải qua `Scripts/check-symbol-availability.py` với floor 16.0; phiên này không chạy được cổng (Windows), nên cần CI/máy Mac xác nhận `ladybug` không mới hơn 16.0.
- **Quy ước fork**: tệp `FileViewerViewController.swift` đã có dấu `FORK-PERSONALISATION` của C2a (dòng 11), nhưng phần C2b thêm vào (`c2b.diff:648–775`) không có dấu riêng. Nếu quy ước là mỗi lát cắt một dấu, thêm `FORK-PERSONALISATION: ide-c2b` cùng commit; nếu không, ít nhất ghi rõ C2b trong dấu sẵn có.

## 5. Kết luận

**`sửa rồi mới đi tiếp`**

Không thấy đường ghi mới hay rò rỉ bí mật; phần lớn thay đổi là đọc và hiển thị, và mô hình `DiagnosticItem`/`revision` là hướng đúng. Nhưng ba việc dưới đây phải xong trước khi coi C2b là “đi tiếp được”: một lỗi làm **CI đỏ**, một đường **coi dòng của bản build cũ là dòng hiện tại** (đúng loại dữ liệu cũ bị coi là mới), và màn Chẩn đoán **không có nguồn chẩn đoán mang dòng** nên mục tiêu C2b-1 chưa chạy với dữ liệu thật.

**Ba việc quan trọng nhất nên làm ngay:**

1. Thêm khoá `Checking…` (hoặc dùng `Checking.`) và chạy `check-catalog-keys`/`make check` trước lần đẩy kế tiếp — nếu không, job build của CI sẽ đỏ.
2. Vá đường crash: canonical hoá + chỉ nhận tệp thật nằm trong dự án (bỏ/giới hạn quét đuôi), và **không nhảy dòng** khi nguồn đã đổi so với build (hoặc cảnh báo rõ); đồng thời tách thông báo “không có tệp/không có thông tin nguồn” khỏi “ngoài dự án”.
3. Quyết định nguồn cho màn Chẩn đoán: nối chẩn đoán build có `line`/`revision` vào danh sách (và đánh dấu cũ lúc tải), hoặc thu hẹp màn thành “Project Check” và bỏ lời hứa mở-tại-dòng; kèm các test ở §3 (đặc biệt hash liên tiến trình, ánh xạ đường dẫn, và `revision` thiếu).

---

*Giới hạn của bản rà: không build, không chạy CI, không thử trên thiết bị trong phiên này; các kết luận “sẽ đỏ/sẽ sai” là suy ra từ mã, Makefile/CI và fixture trong repo, không phải quan sát máy.*