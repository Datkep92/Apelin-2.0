# C1d — Hai lỗ hổng còn lại của FileBackups

Trạng thái: **đã đóng (C1d + C1e)** — commit `cee630e` (0.4.183/367), CI lượt `49079798844` xanh cả ba job.

## Mục tiêu

1. **Lỗ A — thư mục backup bị symlink:** nếu `backups/<project>` (hoặc một
   cấp trên) là symlink sang thư mục backup của dự án khác, `copies(of:)` nhận
   byte lạ và `revert` ghi được byte lạ vào dự án. Phải đóng: đọc/ghi chỉ trong
   đúng thư mục backup của dự án này, đã kiểm từ một mốc neo (anchor).
2. **Lỗ B — `save` và `prune` chạy song song:** chỉ mục (manifest) bị đọc rồi
   ghi lại không nguyên tử; một `save` có thể bị nuốt, hoặc một entry vừa thêm
   bị prune nhầm. Phải tuần tự hoá phần đọc–sửa–ghi chỉ mục.

## Ràng buộc

- `FORK-PERSONALISATION`: hỏng/byte lạ thì **đóng cửa** — chặn mọi thay thế,
  không bao giờ cho phép ghi đè.
- Không đổi: `limit = 60`, `maxBytes = 8 MiB`, `hashLength = 16`, dạng tên 4
  trường, và ngữ nghĩa lỗi fail-closed — các bài kiểm đang khẳng định chúng.
- Oracle là bằng chứng nền, đóng băng: **không bao giờ sửa oracle để một bản
  lỗi chạy qua.**

## Số đo RED (đo trước khi sửa)

- `parent-backup-directory-symlink`: 3/3 đỏ, `accepted_foreign_bytes: true`
  (thư mục `legacy-boundary-1797127645934231000`).

## Việc

1. Dựng lại RED cho cả hai lỗ, ghi số vào `Attachments/IDE-B0/`. [xong]
2. Sửa gốc `FileBackups.swift` (+ `ToolRunner.swift` nếu cần) — thêm mốc neo và
   tuần tự hoá chỉ mục. [xong]
3. Thêm ca hồi quy vào `Tests/IDEBaseline/IntegrationOracle.swift` và test gói. [xong]
4. Chạy lại oracle + `Scripts/quick-check.sh --full`. [xong]
5. Commit + push `main`. [xong]
6. Đọc 3 job CI. [xong]
7. Cập nhật roadmap, `CA_NHAN_HOA.md` §9, handoff kèm số thật. [xong]

## Kiểm lúc chạy (13/12/2026, sau khi cài 0.4.183)

Sửa rồi khôi phục chính tệp này qua app: ghi sinh bản sao mới, khôi phục trả về
đúng bản trước, và sổ bản sao vẫn dừng ở 60 mục mới nhất (61 tệp kể cả chỉ mục).
