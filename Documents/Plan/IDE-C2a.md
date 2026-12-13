# C2a — Editor một tệp (I20)

Trạng thái: **XONG — 7/7 bước đạt trên máy (13/12 đêm).**
Mã xong, CI xanh, đã cài 0.4.184; kiểm hành vi lúc chạy đã làm đủ bảy bước. Một lỗi thật —
*Khôi phục bản sao* luôn báo «Không khôi phục được» — đã sửa gốc ở `fdb33b5` (CI `49121536753`),
và **bước 7 (Khôi phục bản sao) đã đạt trên máy**: đường menu cuộc trò chuyện → «Số tệp» →
mở tệp nháp ở gốc dự án → chạm nội dung để sửa → gõ thêm dòng → Lưu (tệp trên đĩa đổi) →
«Thao tác tệp» → «Khôi phục bản sao…» → danh sách bản sao hiện ra, chọn một bản → tệp trên đĩa
trở về đúng nội dung cũ (19 byte). Mã cũ: CI lượt `49111820868` tại `34d4e56`.

## Mục tiêu

Một tệp UTF-8 của dự án: mở để xem → **draft có revision** → sửa một dòng →
**diff thật** → **lưu qua đường ghi an toàn của C1** → **báo xung đột khi bản
trên đĩa đã đổi, không ghi đè** → **undo nội dung trong draft** khác với
**hoàn tác tệp trên đĩa**. Điều hướng cơ bản: tìm/mở tệp, tới dòng, quay lại vị
trí trước. Tệp nhị phân / quá lớn: chỉ xem, kèm lý do rõ.

## Phát hiện audit (dùng lại, không dựng mới)

- **Đường ghi an toàn C1 cho app đã có sẵn ở daemon**: `protectedEditOpen` →
  `grant`+`descriptor`+`FileVersion`+`backups`, rồi `protectedEditCommit` →
  kiểm đúng version/inode/size/sha256, **sao lưu trước**, thay **nguyên tử**
  (`AtomicReplace`, giữ chủ/nhóm/mode/ACL/xattr), một grant một lần lưu. Đây
  chính là "đường ghi an toàn" cần tái dùng — **không dựng hệ thống mới**.
- **Nhưng** `ProtectedEditPolicy` hiện **chỉ cho tệp trong install root**; tệp
  dự án nằm ngoài ⇒ phải **nới đúng một chỗ** (thêm gốc dự án), giữ nguyên mọi
  từ chối (symlink, hard-link, có bit thực thi, Mach-O, quá lớn, cây bị cấm).
- **App**: `FileViewerViewController` (chỉ đọc, `UITextView`), mở từ
  `FileExplorerViewController` (đã có tìm tệp). Nhóm `Apelin` là
  `PBXFileSystemSynchronizedRootGroup` ⇒ thêm tệp `.swift` **không** phải sửa
  `project.pbxproj`.
- Không dùng Runestone (chỉ nằm trong package, không link vào app); `UITextView`
  là đủ cho một tệp. Không hứa LSP đa ngôn ngữ, không đổi router/khung chat.

## Tệp sẽ sửa

| Tệp | Việc |
|---|---|
| `Apelind/Session/Files/ProtectedEditPolicy.swift` | thêm `projectsRoot`; cho tệp trong dự án; từ chối `.git` |
| `Apelind/Session/Files/ProtectedEditor.swift` | nhận + truyền `projectsRoot` |
| `Apelind/Session/SessionHost.swift` | truyền `dataFolder.projects.path` vào editor |
| `Apelin/Interface/Files/FileEditorModel.swift` | **mới** — logic thuần: draft/revision, dirty, diff; chỉ `Foundation` để chạy được bằng swiftc |
| `Apelin/Interface/Files/FileViewerViewController.swift` | thành editor: mở-grant, sửa, diff, lưu, xung đột, undo, tới dòng |
| `Apelin/Resources/Localizable.xcstrings` | khoá mới + bản dịch tiếng Việt |
| `Documents/APELIN_IDE_ROADMAP.md` §14 + §9 `CA_NHAN_HOA.md` | cập nhật mốc |

## Tiêu chí đo (đóng khi có)

1. Mở một tệp dự án UTF-8 → sửa một dòng → Save ghi được, `file_backups`/
   `protectedEditOpen.backups` thấy đúng bản cũ.
2. Đổi tệp trên đĩa bằng đường khác rồi Save trong app → **báo xung đột**, tệp
   trên đĩa **không đổi**.
3. Diff hiện đúng hunk đã đổi.
4. "Bỏ thay đổi" (undo draft) trả text về bản trên đĩa mà **không ghi**; "hoàn
   tác tệp trên đĩa" đi qua **sao lưu**, có điều kiện.
5. Tới dòng đúng; quay lại vị trí con trỏ trước đó.
6. Tệp nhị phân / > 8 MiB → chỉ xem, có câu lý do.

## Bài kiểm

- **Trên máy (bằng chứng máy)**: chương trình `swiftc` nhỏ biên dịch `FileEditorModel.swift`
  + ca kiểm (draft/dirty/diff), chạy thật — mẫu như `Scripts/ide-integration.py`.
- **Cổng tĩnh**: `bash Scripts/quick-check.sh --full` xanh.
- **CI**: ba job (harness; check-parallel TRANSLATIONS=1; deb-all).
- **Lúc chạy trên app**: mở tệp, sửa, diff, lưu, dựng xung đột, undo — đọc bằng
  cây giao diện thật (Full mode cho phép đọc/điều khiển màn chính Apelin).

## Cách lùi

- Daemon: chỉ nới thêm một gốc; bỏ nhánh `projectsRoot` là về hành vi cũ.
- App: editor là đường mới trong `FileViewerViewController`; tệp không mở-grant
  được thì rơi về màn chỉ-đọc cũ (feature flag ngầm: không có thay đổi hành vi
  nào ngoài màn tệp). Không xoá dữ liệu người dùng, không đổi định danh.

## Ràng buộc giữ

`FORK-PERSONALISATION` trong tệp chứa nó; không đổi package/bundle/project ID;
không force push; không tag/phát hành; draft có version/checksum; hoàn tác
không ghi đè tệp nguồn khi phục hồi.
