# 13 Việc thường gặp → sửa ở đâu

> Bản đồ theo *việc*, không theo thư mục: mỗi mục là một việc hay làm trong kho
> này, kèm **đúng những tệp phải sửa** và cách kiểm. Đường dẫn ở đây được
> `Scripts/check-guides.py` kiểm lại mỗi lần chạy `Scripts/quick-check.sh` — tệp
> nào không còn thì cổng báo lỗi, nên bản đồ không lặng lẽ sai.
> Đối chiếu lần cuối với mã thật: 07/12/2026.
>
> Đọc kèm: `AGENTS.md` (luật của kho, khối “Khởi động nhanh”), `02-repository-map.md`
> (bản đồ thư mục), `09-agent-tooling.md` (tầng công cụ), `11-development-rules.md`.
> Khi cần *trạng thái đang làm* thì đọc `CA_NHAN_HOA.md` §9 và handoff `active` —
> không chép trạng thái vào tài liệu này.

## 1. Thêm một công cụ cho agent

Bốn chỗ, theo thứ tự:

1. `Packages/ApelinKit/Sources/ApelinProtocol/Operations/AgentToolName.swift` — **đặt
   tên một lần duy nhất** ở đây; app, dịch vụ nền và worker đọc chung tên đó (đổi
   tên một chỗ là tới cả ba).
2. `Packages/ApelinAgent/Sources/ApelinAgent/Tools/ToolCatalog.swift` — mô tả công
   cụ và lược đồ tham số mà model nhìn thấy.
3. `Packages/ApelinAgent/Sources/ApelinAgent/Tools/ToolRunner.swift` (hoặc một tệp
   cùng họ như `ToolRunner+Facts.swift`, `ToolRunner+Browser.swift`) — chỗ **thực
   thi** công cụ.
4. Nếu công cụ phải hỏi người dùng trước khi làm: `Apelind/Session/Agent/AgentApprovals.swift`
   và luật riêng cho việc đó `Apelind/Session/Agent/Agent<Việc>Rules.swift`
   (mẫu sẵn: `AgentPublishRules.swift`, `AgentProjectDeleteRules.swift`).

Công cụ nói với app/dịch vụ nền thì thêm cả đường dây: operation trong
`Packages/ApelinKit/Sources/ApelinProtocol/Operations/` và handler trong
`Apelind/Dispatch/`.

Kiểm: `Scripts/quick-check.sh --full`, bài kiểm mới trong
`Packages/ApelinAgent/Tests/ApelinAgentTests/` (mẫu `BrowserToolTests.swift`), và
`ApprovalMatrixTests.swift` nếu công cụ có mặt trong bảng xin phép.


## 2. Thêm hoặc sửa một màn hình trong app

- Màn hình: `Apelin/Interface/<Nhóm>/` (các nhóm đang có: `Chats`, `Settings`,
  `Files`, `Git`, `Projects`, `Terminal`, `Transfer`, `Computers`, `Onboarding`,
  `Search`, `Feedback`, `TestRunner`, `Root`, `Components`, `DesignTokens`).
- Chữ hiện ra màn hình: `Apelin/Resources/Localizable.xcstrings` — viết khoá bằng
  `String.LocalizationValue` đúng câu tiếng Anh, không dùng `NSLocalizedString`.
  Mỗi câu cần bản tiếng Việt; app chỉ ship Anh + Việt (Sếp chốt 10/12/2026).
  Widget có kho riêng: `Widgets/Extension/Resources/Localizable.xcstrings`.
- Nút chỉ có hình thì phải có `accessibilityLabel` (cổng `check-accessibility.py`).

Kiểm: `Scripts/quick-check.sh --full` (có cổng nhãn, khoá cũ, định dạng chuỗi).
Bản dịch đủ 12 thứ tiếng chỉ kiểm được ở CI (`check-translations.py` cần `plutil`).

## 3. Sửa lời nhắc và luật của agent

- Lời nhắc hệ thống: `Packages/ApelinAgent/Sources/ApelinAgent/Session/SystemPrompt.swift`.
- Luật cho **mọi** dự án của Sếp: skill `sep-working-rules` (không chép vào kho).
- Luật riêng của kho này: `AGENTS.md`.
- Khi sửa hãy theo bảng “một thứ một chỗ” ở đầu `AGENTS.md`.

Kiểm: không có cổng tự động cho lời nhắc; đọc lại phần vừa sửa và, nếu đổi hành vi
của một công cụ, mở một phiên thật để xem nó có làm đúng.

## 4. Thêm một lệnh cho dịch vụ nền

- Kiểu dữ liệu qua dây: `Packages/ApelinKit/Sources/ApelinProtocol/Operations/`.
- Chỗ nhận và chia việc: `Apelind/Dispatch/Dispatcher.swift` cùng
  `Apelind/Dispatch/<Miền>Handler.swift` (`Agent`, `Build`, `Files`, `Git`,
  `Install`, `Logs`, `Project`, `Terminal`, `Toolchain`, `Environment`,
  `Diagnostics`, `Distribution`, `Gateway`, `SDK`, `Transfer`, `ToolHost`).

Kiểm: `Scripts/quick-check.sh --full` (cổng `check-session-host-sources.py` kiểm
danh sách nguồn của dịch vụ nền).

## 5. Thêm hoặc đổi một cổng kiểm

- Cổng trên máy: `Scripts/quick-check.sh` (gọi từng script trong `Scripts/check-*.py`).
- Cổng ở CI: `Makefile` mục `check`, và `.github/workflows/ci.yml`.
- Viết cổng mới thì theo mẫu cũ: nhận `--path`, in ra cái sai, **mã thoát 0/1**.

Kiểm: chạy chính cổng đó hai lần — một lần trên mã sạch (phải đạt), một lần trên
chỗ cố tình làm sai (phải báo lỗi).

## 6. Phát hành một bản

1. Ghi chú phát hành: `Documents/Releases/<x.y.z>.md` (viết **trước** khi tag).
2. Tăng bản: `bash Scripts/apply-version.sh <x.y.z> <build>`.
3. Đẩy, theo CI (`.github/workflows/ci.yml`); xanh thì tag `v<x.y.z>` để
   `.github/workflows/release.yml` phát hành đúng thứ CI đã kiểm.
4. Cài bản rootless trên máy, rồi mở lại app và đọc phiên bản.

Chi tiết và luật đầy đủ: `12-build-process.md`, luật CI trong ghi nhớ dự án.
Trang phát hành: `Documents/Site/depiction.json`.

## 7. Script chạy trên máy

- Bộ công cụ code của agent: `Scripts/code-index.py`, `Scripts/code-edit.py`,
  `Scripts/code-claim.py` — cách dùng ở `AGENTS.md`.
- Chạy kịch bản console trên máy: `Documents/Console/scripts/*.json` (khai báo trong
  `Documents/Console/device-harness.json`), chạy bằng `Scripts/device.py`.
- Đóng gói: `Scripts/package-deb.sh`, `Scripts/install-device.sh`, `Packaging/`.

Kiểm: chạy chính script đó; script nào ghi được thì chạy trên một tệp tạm rồi dọn.

## 8. Chưa khai báo đường build gói

`apelin-project.json` của workspace này **chưa** có `buildScript`, nên nút build
trong Apelin chưa dựng được gói trên máy: đường build thật là CI
(`.github/workflows/ci.yml` → `release.yml`) và lấy gói từ bản phát hành. Muốn
build trên máy thì phải khai một build script trong `apelin-project.json` trước.
