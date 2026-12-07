# Apelin Guides

Thư mục này là tài liệu chi tiết để hiểu nhanh dự án Apelin fork (`Datkep92/Apelin`).  
Đọc theo thứ tự:

0. [Trạng thái hiện tại](00-status.md) — nơi tiếp tục.
1. [Tổng quan](01-overview.md)
2. [Bản đồ repo](02-repository-map.md)
3. [Tầng app](03-app-layer.md)
4. [Tầng daemon](04-daemon-layer.md)
5. [Worker processes](05-workers.md)
6. [Packages](06-packages.md)
7. [Build và đóng gói](07-build-and-packaging.md)
8. [Luồng runtime](08-runtime-flows.md)
9. [Agent và công cụ](09-agent-tooling.md)
10. [Cá nhân hoá/fork](10-personalization.md)
11. [Quy tắc phát triển](11-development-rules.md)
12. [Quy trình build (GitHub Actions)](12-build-process.md)
13. [Việc thường gặp → sửa ở đâu](13-where-to-change.md) — vào việc thì mở cái này trước.
14. [Quyết định thiết kế](DECISIONS.md) — nguyên văn phần `## Decisions` vừa tách từ `AGENTS.md`.

Các tài liệu này nhắc rất nhiều đường dẫn tệp. `Scripts/check-guides.py` (chạy trong
`Scripts/quick-check.sh`) kiểm lại từng đường dẫn ấy còn đúng hay không, nên tài
liệu không lặng lẽ trỏ vào chỗ đã mất; tài liệu nào sai thì sửa tài liệu, đừng tắt cổng.

Tài liệu chung thêm:
- [ARCHITECTURE.md](../../ARCHITECTURE.md) — bản đồ tổng quan root-level.
- [CA_NHAN_HOA.md](../../CA_NHAN_HOA.md) — lịch sử cá nhân hoá/fix và cách build.
- `AGENTS.md` — giờ chỉ là tóm tắt + quy tắc; phần quyết định nằm ở [DECISIONS.md](DECISIONS.md).
