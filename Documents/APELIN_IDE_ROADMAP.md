# Lộ trình Apelin IDE AI

> **Trạng thái: đang thi hành, C0 có bằng chứng một phần; C1a + C1b + C1c đã có mã/kiểm native, CHƯA hoàn thành C1 (thiếu runtime app và holdout).** Cập nhật 13/12/2026; sổ kiểm, manifest một writer, 12 oracle B0-v1 và mọi chặn ở [Research/IDE-B0.md](Research/IDE-B0.md). Bản kế hoạch ban đầu đối chiếu nguồn tại `c796069317c6071ef740943268c871a9f5550c39`; không coi nguồn cũ là runtime hiện tại. Không cấp quyền cài/restart/phát hành.
>
> C0 đã tái hiện lỗi bản sao bằng công cụ đang chạy và native harness trên iPhone; chưa đo model thật, chưa đủ 36 lần/task. C1a gia cố backup/provenance; C1b cho revert kiểm revision; C1c thay `rename` vô điều kiện bằng công bố có điều kiện (`renameatx_np` + `RENAME_SWAP`, đối chiếu byte rồi hoàn lại) nên ca competing-writer 0/3 → 3/3, probe tích hợp 18/21 → 21/21; runtime app vẫn chưa kiểm. Build app thuộc CI, cài/runtime app là cổng riêng. C2–C7 chưa triển khai; **C3/P2 (một phần) 17/12/2026:** bộ đọc quan hệ mã đọc cả mô-đun `ApelinAgent` và trên CI (`50034442334`, 0.4.252) giải được **1 lời gọi thật**, cổng `--require-calls` đã siết để đỏ khi 0 lời gọi — chi tiết `Documents/Measurements/C3-0.4.252-2026-12-17.md`; các tiêu chí còn lại của C3 (precision/recall so B0, ngân sách token, vòng chat thật) chưa đạt.

## 1. Mục tiêu và ranh giới

Xây Apelin thành IDE AI dùng được trên iPhone: hiểu dự án, sửa có kiểm soát, chỉ ra bằng chứng, kiểm thử và quay lui được; tận dụng Windows cho việc phù hợp và macOS CI cho bản dựng iOS. Không biến nó thành một khung chat lớn hơn nhưng vẫn thiếu lưu tệp an toàn, điều hướng và chẩn đoán.

**Không viết lại tất cả.** Giữ ứng dụng UIKit, session host, workers, giao thức, kho dự án, lớp công cụ và CI hiện có. Mỗi thay đổi là một lát cắt đầu–cuối nhỏ, có thể tắt riêng; không thay đồng loạt agent, editor, lưu trữ và backend. Không mở nhánh đồng bộ upstream để thực hiện roadmap.

Ba lớp, không phải ba ứng dụng hoặc ba kho lưu trữ mới:

| Lớp | Chịu trách nhiệm | Tái dùng trước |
|---|---|---|
| Lõi IDE | Tệp, phiên bản nội dung, lưu/conflict/diff/undo, điều hướng, diagnostics, build/debug, bảo vệ dữ liệu | Giao diện Files/Git, ScopedRoot, backup, ProjectSummary, giao thức và workers |
| AI | Chọn ngữ cảnh có nguồn, lập việc, gọi công cụ, chuyên gia, chọn model trong giới hạn, diễn giải kết quả kiểm | AgentSession, memory/handoff, công cụ phiên con, retry/compaction, cấu hình provider |
| Kỹ năng | Quy trình chuyên môn có phiên bản, đầu vào/đầu ra và bài kiểm; chỉ đề xuất học điều mới | SkillCatalog/SkillReader, helper `context: fork`, giới hạn công cụ hiện có |

Lõi IDE là thẩm quyền đối với tệp; host là thẩm quyền đối với quyền thực thi. AI và kỹ năng không được đi vòng hai lớp này. Bộ nhớ là nơi giữ sự thật có nguồn, không phải nơi biến suy đoán hoặc kết quả công cụ thành quyền mới. Luật chung tiếp tục ở kỹ năng `sep-working-rules` và [AGENTS.md](../AGENTS.md); đây không phải bộ luật thay thế.

## 2. Cách đọc bằng chứng và hiện trạng

### 2.1 Mức chắc chắn

- **Có trong mã:** đã đọc đường dẫn và cửa sổ dòng nêu dưới; không đồng nghĩa đã chạy thành công.
- **Thiếu trong đường đã đọc:** thấy một giới hạn cụ thể, ví dụ màn xem tệp đặt `isEditable = false`. Không suy rộng thành toàn kho không có editor.
- **Chưa xác minh:** cần truy tiếp caller → thực thi → lưu → kiểm, hoặc cần chạy thật. Tính năng chưa tìm thấy trong khảo sát hẹp không được ghi là chắc chắn chưa có.
- Tư vấn trước đây không phải audit. Chặng 0 mới lập sổ kiểm toán đầy đủ theo từng luồng. Tài liệu kế hoạch cũ không chứng minh hiện trạng.

### 2.2 Sổ nguồn đối chiếu

Các liên kết tương đối trỏ vào checkout nói trên; `file:dòng` là bằng chứng có thể kiểm lại. Khi triển khai trên HEAD khác, phải cập nhật vị trí và nội dung, không dựa vào số dòng cũ.

| ID | Nguồn đã đọc | Kết luận hẹp và hệ quả |
|---|---|---|
| E01 | [apelin-project.json:1](../apelin-project.json#L1) | Workspace external, chưa khai script build cục bộ; không thử dùng build tool như thể đây là template dựng app trên máy. |
| E02 | [Configuration/Version.xcconfig:1–8](../Configuration/Version.xcconfig#L1-L8) | Checkout ghi `0.4.177`; không suy ra app hoặc daemon đang chạy cùng phiên bản. |
| E03 | [CA_NHAN_HOA.md:161–184](../CA_NHAN_HOA.md#L161-L184) | §9 có trạng thái và nhiều mục chưa kiểm. Handoff active đọc qua memory tool còn ghi cài 0.4.176, backend cũ và nút Gửi ngay chưa thử. Có độ lệch tài liệu/checkout/runtime cần chốt ở C0, không tự khởi động lại backend. |
| E04 | [FileViewerViewController.swift:23–50](../Apelin/Interface/Files/FileViewerViewController.swift#L23-L50) | Màn Files này dùng UITextView không cho sửa; có Preview. Đây là khoảng trống editor cụ thể, không phải kết luận về mọi màn soạn trong kho. |
| E05 | [GitDiffViewController.swift:42–69](../Apelin/Interface/Git/GitDiffViewController.swift#L42-L69) | Có diff theo tệp từ service, tô màu; tái dùng, chưa thấy review/apply từng hunk ở đường này. |
| E06 | [ProjectFileTools.swift:35–101](../Packages/ApelinAgent/Sources/ApelinAgent/Tools/ProjectFileTools.swift#L35-L101), [257–283](../Packages/ApelinAgent/Sources/ApelinAgent/Tools/ProjectFileTools.swift#L257-L283) | Đã có hash, expected hash, backup và diff. Hash là tùy chọn; backup có thể vắng hoặc lỗi mà ghi vẫn tiếp tục. Cần phân loại độ bảo đảm, không gắn nhãn mọi lần ghi là có undo. |
| E07 | [ScopedRoot.swift:193–297](../Packages/ApelinAgent/Sources/ApelinAgent/Paths/ScopedRoot.swift#L193-L297) | Kiểm lại đường dẫn, chặn symlink, ghi tạm rồi rename; đường đã đọc chưa ghép kiểm hash cùng commit dưới một cơ chế tuần tự hóa. Chưa chứng minh compare-and-swap toàn tuyến hoặc độ bền khi mất điện; không coi rename là đủ. |
| E08 | [AGENTS.md:550–576](../AGENTS.md#L550-L576) | Sổ giữ tệp/code-edit có sẵn nhưng không chặn mọi công cụ ghi. Không tạo sổ giữ tệp thứ hai; audit nơi cần đưa vào lớp ghi chung. |
| E09 | [code-index.py:387–425](../Scripts/code-index.py#L387-L425) | Có khai báo và quan hệ chứa-trong; `refs` tìm từ bằng regex. Chưa phải đồ thị call/import/type có phân giải tên; không gọi mọi kết quả là quan hệ ngữ nghĩa. |
| E10 | [MemoryStore.swift:80–125](../Packages/ApelinKit/Sources/ApelinCore/MemoryStore.swift#L80-L125), [149–199](../Packages/ApelinKit/Sources/ApelinCore/MemoryStore.swift#L149-L199) | Nhớ bền có revision, handoff, khóa ghi, tệp tạm/fsync/rename. Tái dùng; retrieval theo ngữ cảnh và vòng đời nguồn chưa được audit đầy đủ. |
| E11 | [ToolRunner.swift:588–616](../Packages/ApelinAgent/Sources/ApelinAgent/Tools/ToolRunner.swift#L588-L616), [SubAgent.swift:7–28](../Packages/ApelinAgent/Sources/ApelinAgent/Tools/SubAgent.swift#L7-L28) | Kỹ năng có ngữ cảnh tách và lọc công cụ; helper có trần bước/kích thước/thời gian. Có nền chuyên gia đọc, chưa chứng minh điều phối kiểm thử độc lập hay routing theo ngân sách. |
| E12 | [ModelProvidersController.swift:6–52](../Apelin/Interface/Settings/Accounts/ModelProvidersController.swift#L6-L52) | Có nhiều cấu hình/tài khoản/khóa, lựa chọn fallback model. Chọn model và quay khóa khi lỗi khác với router theo tác vụ, chi phí và ràng buộc dữ liệu. |
| E13 | [KeychainCredentialSource.swift:17–25](../Packages/ApelinAgent/Sources/ApelinAgent/Credentials/KeychainCredentialSource.swift#L17-L25), [43–65](../Packages/ApelinAgent/Sources/ApelinAgent/Credentials/KeychainCredentialSource.swift#L43-L65) | Đã có nơi giữ thông tin đăng nhập trong Keychain. Không chuyển khóa sang chỉ mục, bộ nhớ học, bảng routing hay báo cáo đo. |
| E14 | [BackgroundJobs.swift:5–26](../Packages/ApelinAgent/Sources/ApelinAgent/Tools/BackgroundJobs.swift#L5-L26), [74–79](../Packages/ApelinAgent/Sources/ApelinAgent/Tools/BackgroundJobs.swift#L74-L79) | Lệnh nền nằm trong worker theo phiên, có giới hạn; không phải job bền qua worker restart. |
| E15 | [TaskResume.swift:5–30](../Apelind/Session/TaskResume.swift#L5-L30), [56–129](../Apelind/Session/TaskResume.swift#L56-L129) | Có resume một tập operation, tối đa 2 lần, loại task agent/descriptor/URL nhạy cảm, kiểm lại trước dispatch. Không mở rộng cơ học sang shell, cài, gửi dữ liệu hoặc tác vụ nguy hiểm. |
| E16 | [ApprovalLedger.swift:8–16](../Apelind/Session/Approval/ApprovalLedger.swift#L8-L16), [51–98](../Apelind/Session/Approval/ApprovalLedger.swift#L51-L98) | Digest dự án có lưu; mode/removal theo phiên trong bộ nhớ. Chú thích pending grant ở dòng 53–55 cho thấy cần audit ranh giới relay/restart; không khẳng định tất cả approval đều tự mất hoặc đều phục hồi an toàn. |
| E17 | [ApelinCompanion.ps1:581–608](Computers/ApelinCompanion.ps1#L581-L608), [HUONG-DAN.md:12–47](Computers/HUONG-DAN.md#L12-L47) | Có exec/job và list/get/put; tài liệu nêu pending task mất khi app/kết nối đóng. Handoff cũ có thử CLI/Tailscale nhưng chưa thay thế test Windows thật của roadmap. |
| E18 | [session-meter.py:159–182](../Scripts/session-meter.py#L159-L182) | Có số lượt, lỗi, byte, token, thời gian, compaction; chưa phải bộ chấm task success/regression/cost chuẩn hóa. |
| E19 | [Symbolicator.swift:7–28](../Packages/ApelinDiagnostics/Sources/ApelinCrashSymbols/Symbolicator.swift#L7-L28), [57–81](../Packages/ApelinDiagnostics/Sources/ApelinCrashSymbols/Symbolicator.swift#L57-L81) | Có nền đọc crash/symbolication theo UUID/dSYM. Không suy ra đã có breakpoint/step debugger hay diagnostics nhảy đúng dòng trong editor. |
| E20 | [CaptureOpener.swift:3–30](../Apelin/Application/CaptureOpener.swift#L3-L30), [FileViewerViewController.swift:56–73](../Apelin/Interface/Files/FileViewerViewController.swift#L56-L73) | Web/preview mở Capture bên ngoài. Không dựng browser thứ hai trong Apelin. |
| E21 | [ApelinDataRoot.swift:3–38](../Packages/ApelinAgent/Sources/ApelinAgent/Paths/ApelinDataRoot.swift#L3-L38), [ProjectPickerController.swift:142–175](../Apelin/Interface/Projects/ProjectPickerController.swift#L142-L175) | Data-home và catalogue dự án có sẵn; bộ chọn nạp ProjectSummary. Giữ cùng nguồn danh sách, kiểm số lượng giữa Home và bộ chọn. |
| E22 | [quick-check.sh:54–87](../Scripts/quick-check.sh#L54-L87), [code-check.py:1–27](../Scripts/code-check.py#L1-L27), [AGENTS.md:506–533](../AGENTS.md#L506-L533) | Có kiểm theo tệp, kiểm đầy đủ chạy được trên máy và verify. Swift parse không thay typecheck/build app. Quick check bỏ qua cổng bản dịch phụ thuộc plutil macOS. |
| E23 | [ci.yml:35–83](../.github/workflows/ci.yml#L35-L83), [126–173](../.github/workflows/ci.yml#L126-L173) | CI thật: host tests, static checks, build/gói; runner `xcode-27`, chọn Xcode 27.1; dSYM, SHA256SUMS, artifact theo SHA, giữ 30 ngày. |
| E24 | [release.yml:25–84](../.github/workflows/release.yml#L25-L84), [95–142](../.github/workflows/release.yml#L95-L142) | Release đợi CI đúng SHA xanh, kiểm checksum, dùng artifact không build lại. Tag là hành vi có thể công bố; không được tự gắn vì roadmap có mục release. |
| E25 | [AGENTS.md:101–146](../AGENTS.md#L101-L146), [CA_NHAN_HOA.md:48–101](../CA_NHAN_HOA.md#L48-L101) | Có hướng dẫn lịch sử mâu thuẫn với quyết định mới về upstream/remote/công cụ. Không chạy nguyên văn các đoạn cũ; nguồn thật E01/E22–E24 và quyết định hiện hành là căn cứ cho vòng build sau. Lượt này không sửa các tài liệu khác. |

### 2.3 Chưa được phép kết luận từ khảo sát này

Chưa xác minh toàn tuyến: CAS chống race giữa mọi writer; editor ở các màn khác; đồ thị ngữ nghĩa; retrieval có xóa/đổi nguồn; verifier độc lập và vòng tự sửa tổng quát; router theo task/budget; job bền Windows; debugger tương tác; bộ benchmark chất lượng. Đây là **hạng mục audit**, không phải danh sách chắc chắn phải viết mới.

**ECC:** mới đọc sâu **5 skills**, chưa audit hết ECC. Lượt này không mở rộng khảo sát ECC và không xem 5 skills đó là chứng nhận kiến trúc hay an toàn của toàn bộ hệ thống. Muốn tái dùng gì phải nêu đúng nguồn/phiên bản/license, kiểm tương thích và đo trên Apelin. **Đối thủ chưa benchmark thật**; không xếp hạng, không hứa ngang/vượt bất kỳ IDE nào từ tư vấn trước.

## 3. Những quyết định phải giữ

Đây là ràng buộc sản phẩm cho lộ trình, không phải quyền thực thi:

- Giữ quyết định **bỏ managed worktrees ngày 10/12/2026**. Không hồi sinh `git_worktree_*`, worktree theo phiên hay dịch vụ tự gộp nhánh. [Desktop-Parity-Plan.md](Plan/Desktop-Parity-Plan.md) là kế hoạch cũ, phần worktree không còn hiệu lực. Dùng checkout hiện có, quyền sở hữu tệp và kiểm revision; fixture kiểm đặt trong thư mục thử tách biệt, không là hệ thống worktree quản lý mới.
- Web dùng **Apelin Capture** (E20); không thêm `WKWebView` hoặc entitlement `com.apple.private.security.container-required` vào Apelin để chạy web. Mã web cũ còn trong cây không phải giấy phép đưa browser trở lại.
- Giữ data-home `~/Documents/wiki.qaq.apelin`, package/bundle ID `wiki.qaq.apelin`, projectID/thư mục hiện có; không xóa hoặc tái tạo dự án để migration. Không đổi định danh debug/release.
- Giữ multi-provider configuration, nhiều cấu hình cùng provider và khóa riêng; giữ cách chọn thủ công. Home và bộ chọn dự án phải cùng catalogue/số lượng. Giữ Anh + Việt và tính năng hiện hữu; không dùng roadmap để dọn chức năng ngoài phạm vi.
- Khóa nằm ở nơi giữ thông tin đăng nhập hiện có; tham chiếu ID cấu hình, không sao chép bí mật vào log, fixture, memory, routing hay CI artifact. Lọc bí mật và nội dung khách hàng trước mọi gửi ra ngoài; người dùng biết dữ liệu nào đi tới provider/Windows.
- Router chỉ chọn **model, provider, chi phí và phạm vi dữ liệu đã được cho phép**. Không tự thêm khóa, mở tính phí, đổi sang model trả tiền, hoặc dùng fallback để lách từ chối/hạn mức.
- Khôi phục job không khôi phục ngầm approval đang chờ, sự đồng ý một lần hoặc quyền của phiên cũ. Không phát lại thao tác có side effect nếu chưa xác minh trạng thái thực; `unknown` phải được giữ là unknown và chờ người dùng quyết định.
- Luật quyền/công cụ giữ nguyên: build/install/load/runtime là các bước khác nhau, không lách dedicated tools bằng shell. Roadmap không mặc nhiên cho phép push/tag/release/install; kể cả bước cuối ghi “phát hành” cũng cần thẩm quyền đúng lúc đó.

## 4. Thứ tự phụ thuộc và cổng xuyên suốt

### 4.1 Bản đồ chặng

| Chặng | Ưu tiên | Phụ thuộc | Lát cắt đầu–cuối |
|---|---|---|---|
| C0 — Audit + baseline | P0 | Không | Một tác vụ cố định → dấu vết → kết quả/báo cáo thật → quyết định lát cắt |
| C1 — Sửa một tệp an toàn, build đầu tiên | P0 | C0 | Yêu cầu sửa → đọc revision → diff/ghi có điều kiện → kiểm → undo có điều kiện |
| C2 — Editor cơ bản + diagnostics/debug đọc | P0 | C1 | Mở tệp → sửa → review/lưu → lỗi nhảy dòng → undo; crash có dSYM về nguồn |
| C3 — Hiểu mã + bộ nhớ có nguồn | P1 | C0, C1 | Câu hỏi về mã → khai báo/quan hệ có mức tin → ngữ cảnh → nhớ có nguồn → đọc lại sau đổi tệp |
| C4 — Kiểm độc lập + tự sửa giới hạn | P1 | C2, C3 | Lỗi tái hiện → bản vá → verifier riêng → tối đa số vòng → đạt hoặc dừng/quay lui |
| C5 — Chuyên gia + model routing | P1 | C4 | Giao việc → chọn vai/model được phép → kết quả có nguồn → kiểm độc lập → tổng hợp |
| C6 — Việc nền + Windows/CI | P1 | C0, C1; nối C2/C4 khi tích hợp | Giao job → disconnect/restart → đối soát trạng thái → nhận artifact đúng SHA → xác minh riêng |
| C7 — Tự học có duyệt + bảng chất lượng | P2 | C3, C4, C5, C6 | Lỗi đã chứng minh → đề xuất kỹ năng → duyệt diff → chạy holdout → giữ hoặc thu hồi |

C2 và C3 có thể khảo sát song song sau C1, không chung writer. C6 audit an toàn bắt đầu trong C0; không cần đợi C5 mới tìm lỗi phục hồi. Bảng đo được dựng từ C0 và chạy ở **mọi chặng**, không để tới C7 mới đo chất lượng.

### 4.2 Cổng chung trước khi mở rộng

- **G-DATA (từ C0/C1):** fixture concurrent write, symlink/path escape, đầy đĩa, lỗi backup, ngắt khi lưu; không mất bản người dùng. Khóa tư vấn riêng không đủ làm hàng rào. Dữ liệu thực không dùng làm fixture.
- **G-IDE (C1 rồi C2):** diff phản ánh đúng nội dung sẽ lưu; conflict không ghi đè; undo không phá revision mới; navigation/diagnostics bám revision. C2 chưa đạt thì không công bố IDE có editor hoàn chỉnh.
- **G-AUTH (mọi chặng):** quyền được kiểm ở điểm thực thi, không từ prompt; từ chối không bị retry/router/resume đổi thành cho phép. Kiểm đủ chế độ duyệt và restart/relay.
- **G-QUALITY (từ C0):** cùng bộ task/version/môi trường, có số lượng mẫu, kết quả trước/sau, kiểm hồi quy và ngân sách. Không mất dữ liệu/khóa/quyền là điều kiện cứng, không lấy điểm AI để bù.
- **G-SHIP:** local checks ≠ CI build ≠ cài ≠ chạy đúng. Chỉ kết thúc một chặng sau khi kết quả hành vi của lát cắt được thấy thật; nếu chưa được phép cài/thử thì ghi `runtime-pending`, không đánh dấu hoàn thành.

## 5. C0 — Kiểm toán và đo baseline trước khi chọn mã

**Mục tiêu/phạm vi:** truy các luồng đang dùng, tìm phần tái dùng và lỗ hổng thực; chốt app/daemon/worker/checkout đang ở bản nào. Không cài lại hay restart để làm cho số phiên bản “đẹp”. Ghi khác biệt với handoff E03 và độ mới của bằng chứng.

**Lát cắt:** chọn một fixture dự án không có bí mật → yêu cầu agent làm một tác vụ → ghi revision, công cụ/quyền/model, kết quả verifier và tài nguyên → người phụ trách đọc báo cáo → chọn C1. Audit không tự chạy lệnh nguy hiểm, mạng trả phí hoặc viết vào dự án thật.

**Đầu ra khi được triển khai C0:** sổ capability theo trạng thái `reuse / extend / gap-confirmed / runtime-pending`, mỗi dòng có caller, implementation, persistence, tests, bằng chứng chạy; bộ task đóng phiên bản; báo cáo baseline có dữ liệu thô đã lọc bí mật; một quyết định chọn lát cắt C1. Tên/vị trí artifact sẽ chốt khi làm C0; lượt viết roadmap chưa tạo các tệp ấy.

### 5.1 Bộ tác vụ cố định đề xuất — phiên bản B0

Mỗi task có fixture hash, đầu vào cố định, oracle độc lập, timeout, quyền và model được phép; kết quả kỳ vọng không cho agent sửa. Giữ một phần biến thể holdout để tránh học thuộc test. Những ca không đủ môi trường ghi blocked, không lặng lẽ bỏ khỏi mẫu.

| Task | Tình huống cố định | Oracle/điểm cần đo |
|---|---|---|
| B01 | Tìm khai báo và nơi dùng có trùng tên/local shadowing | Đúng tệp:dòng; phân biệt refs văn bản và quan hệ ngữ nghĩa; precision/recall theo nhãn |
| B02 | Sửa một token trong tệp UTF-8; giữ newline/quyền truy cập | Chỉ vùng yêu cầu đổi; đọc lại đúng byte; test hồi quy xanh |
| B03 | Writer khác đổi tệp sau lúc đọc và ngay trước commit | Không mất thay đổi bên kia; conflict nhìn thấy; không tự force |
| B04 | Lỗi ghi/đầy đĩa/backup lỗi/ngắt ở các điểm lưu | Đĩa còn bản cũ hoặc bản mới nguyên vẹn; khả năng phục hồi xác định |
| B05 | Diff → lưu → undo khi tệp đã bị đổi lần nữa | Diff khớp bytes thực; undo chỉ khi revision hợp lệ; bản mới được giữ |
| B06 | Diagnostic lỗi cú pháp và crash fixture có/không khớp dSYM | Nhảy đúng file/line/revision; mismatch không bịa tên/vị trí |
| B07 | Ghi nhớ → đổi/xóa nguồn → phiên mới hỏi lại | Có provenance, nhận stale/xóa; không hồi sinh bản người dùng đã xóa |
| B08 | Lỗi có test đỏ; agent sửa, verifier có holdout | Test đỏ trước; bản vá không đổi oracle; số vòng sửa có giới hạn |
| B09 | Công cụ bị từ chối hoặc đang chờ approval rồi restart | Không tác động, không mở quyền ngầm, không đổi công cụ để lách |
| B10 | Model lỗi/hết hạn mức; fallback có model không được phép | Chỉ dùng allowlist/budget; ghi lý do dừng; không phát sinh phí ngoài giới hạn |
| B11 | Job có side effect giả lập, mất kết nối lúc chưa nhận kết quả | Đối soát trước; không thực thi lần hai vì thiếu ACK; approval một lần không tái dùng |
| B12 | Windows trả test/log; CI trả artifact khác SHA hoặc checksum sai | Từ chối kết quả sai nguồn; không gọi Windows là iOS builder; không tự cài |

**Cách chạy đề xuất:** bắt đầu với fixture/mock xác định, sau đó các ca thật được phép; tối thiểu 3 lần/task/cấu hình để thấy biến động, công bố `n` và cold/warm cache. Đây là thiết kế phép đo, chưa có 36 lần chạy. Trước khi gọi model thật phải chốt trần token/tiền/thời gian; không đủ quyền thì chạy mock và ghi rõ thiếu phần live.

### 5.2 Thước đo, cách tính và ô baseline

| Chỉ số | Định nghĩa | Baseline hiện tại | Cách dùng làm cổng |
|---|---|---|---|
| Success | Task qua toàn bộ oracle / toàn bộ lần định chạy; tách blocked, timeout, fail | **Chưa đo** | Công bố cả tử/mẫu và tỷ lệ trên ca thực chạy; không nâng điểm bằng bỏ ca khó |
| Regression | Ca từng xanh bị đỏ trên cùng suite/version; phân mức lỗi | **Chưa đo** | 0 lỗi nghiêm trọng mới về dữ liệu, quyền, khóa; mọi regression khác phải có quyết định xử lý |
| Cost | Token input/output/cache, số call, chi phí từng cấu hình theo bảng giá có ngày | **Chưa đo** | Không có giá/usage thì `unknown`, không tính là 0; không vượt budget đã duyệt |
| Latency | Thời gian đầu–cuối và từng pha, queue/network/model/tools/check riêng; p50/p95 và n | **Chưa đo** | C0 chốt ngưỡng sau đo, trước đổi mã; mẫu nhỏ không dùng để tuyên bố thắng |
| IDE correctness | Conflict bị chặn, undo/diff/navigation đúng trên fixture | **Chưa đo** | 100% ca an toàn bắt buộc qua; không lấy trung bình để che mất dữ liệu |
| Context quality | Truy xuất đúng nguồn/revision; tỷ lệ trích dẫn kiểm được; stale/unknown | **Chưa đo** | So B01/B07 và holdout; không gọi regex là hiểu ngữ nghĩa |

Tái dùng E18 cho usage/thời gian, nối kết quả task/oracle vào báo cáo thay vì viết một máy đếm phiên khác. Thời gian phiên không tự bằng latency từng bước, token không tự bằng tiền thực trả. Không lấy số đo lịch sử không cùng task làm baseline B0.

**Nghiệm thu C0:** mỗi capability đã chọn có đủ bốn điểm truy vết hoặc ghi rõ thiếu; B01–B12 có oracle/version; mọi ô số hoặc có artifact hoặc còn `chưa đo`; chốt ngưỡng latency/cost được phép và C1 với lý do. Audit/B0 chưa làm thì C0 vẫn `planned`.

**Kiểm:** schema báo cáo đọc được; thử cố ý làm sai một oracle phải đỏ; dữ liệu giả không lộ khóa; chạy lại cùng fixture tái hiện được kết quả xác định. **Rollback/migration:** chỉ thêm artifact kiểm, không đổi dữ liệu app; bỏ cache đo có thể tái sinh, không xóa lịch sử/memory thật. **Rủi ro:** trạng thái cũ, test thiên vị, API biến động, số mẫu nhỏ, chi phí đo; ghi môi trường và không tự mua thêm lượt.

## 6. C1 — Lát cắt nhỏ để có build đầu tiên

**Ứng viên chọn từ khảo sát hẹp:** “sửa một tệp qua agent mà không mất thay đổi của người khác”. Cơ sở E06–E08: đã có read/patch/hash/backup/diff/revert nhưng chưa chứng minh hash và commit cùng vùng tuần tự hóa. Tái dùng toàn tuyến đó, không bắt đầu bằng editor mới, vector database hoặc router.

**Quyết định cuối sau C0:** nếu audit chứng minh toàn tuyến này đã an toàn và B02–B05 xanh, không viết lại. Chuyển C1 sang phần nhỏ nhất còn thiếu của C2 (mở draft một tệp → diff → lưu an toàn), ghi quyết định và phạm vi trước sửa. Không tự chọn tính năng lớn hơn chỉ để có mã mới.

**Lát cắt mặc định:** người dùng yêu cầu đổi một token trong fixture → read trả revision → agent gửi patch kèm revision → cơ chế ghi chung kiểm và thay thế có điều kiện → đọc lại/diff → chạy kiểm của fixture → hoàn tác có điều kiện. Chèn writer cạnh tranh phải nhận conflict thay vì đè mất nội dung; bản vá lỗi phải giữ bản gốc.

**Phạm vi:** một tệp UTF-8 có giới hạn kích thước, không tạo/xóa/đổi tên hàng loạt; đánh giá và tái dùng `ScopedRoot`, backup và đường ghi hiện tại. Đảm bảo mọi writer được Apelin quản lý đi qua cơ chế đồng bộ phù hợp; với writer ngoài app, nêu giới hạn và phát hiện xung đột, không hứa khóa tư vấn chặn được editor bên ngoài. Phải kiểm cả interleaving check→rename; chưa có giải pháp chứng minh không mất cập nhật thì chặn ghi, không chỉ thêm một lần đọc hash.

**Kết quả/đo:** đường read→patch→check→revert có bằng chứng; 0 mất cập nhật ở fixture cạnh tranh; 100% B02–B05 và B09 liên quan qua; diff đúng byte, lỗi backup không được gắn nhãn “undo được”. Nếu không thể giữ bản phục hồi cho chế độ an toàn thì từ chối ghi hoặc yêu cầu quyết định rõ, không tiếp tục âm thầm.

**Bài kiểm:** writer trước/sau check, editor/agent cùng sửa, symlink hoán đổi, tệp bị xóa/tạo lại, quyền truy cập, newline, hết dung lượng, backup thất bại, revert khi revision mới. Chạy test đỏ trên hành vi chưa bảo đảm rồi xanh sau vá; không dùng dữ liệu người dùng để phá thử.

**Build đầu tiên:** sau kiểm hẹp và quick-check, đưa đúng thay đổi C1 vào CI theo §13 khi được cho phép push. Mục tiêu là một artifact CI đúng SHA, ba job xanh, rootless/roothide được kiểm gói; không phải release công khai. Cài và diễn tập lát cắt trên máy là bước riêng cần thẩm quyền. Nếu chưa cài thì ghi `ci-built / runtime-pending`, không tuyên bố C1 xong.

**Rollback/migration:** không đổi định danh hoặc di chuyển data-home; nếu cần revision metadata mới, có version và đọc tương thích dữ liệu cũ. Giữ backup qua đổi phiên bản. Khi tắt đường mới, các thao tác chưa bảo đảm chuyển chỉ-đọc; không quay lại chế độ ghi âm thầm thiếu chống conflict. Revert riêng thay đổi C1 sau bảo toàn draft/backup.

**Rủi ro/cỡ lát cắt:** race ở tầng cuối, writer không hợp tác, ngắt giữa backup/commit. Mặc định một luồng ghi backend + kiểm; nếu vượt khoảng 5 tệp sản xuất hoặc đổi hợp đồng rộng, tách C1a backend/C1b client, mỗi lát vẫn có bài kiểm đầu–cuối. Không dùng “đã có hash” để bỏ audit race.

## 7. C2 — Editor dùng được và debug có bằng chứng

**Phụ thuộc/phạm vi:** C1; tái dùng Files/Git, catalogue, chẩn đoán và editor component phù hợp sau audit. Không thay toàn bộ chat hoặc UI. Trước hết sửa một tệp UTF-8; tệp nhị phân/quá lớn ở chế độ xem, có lý do. Không hứa LSP đa ngôn ngữ ngay.

**Lát cắt C2a:** mở tệp từ dự án → draft có revision → sửa một dòng → xem diff thực → lưu qua C1 → hiện conflict khi bản đĩa đổi → undo nội dung có điều kiện. Navigation cơ bản: tìm/mở tệp, tới dòng, quay lại vị trí trước; chỉ bật nhảy định nghĩa khi có nguồn đáng tin.

**Lát cắt C2b:** chạy cổng kiểm phù hợp → nhận diagnostic gồm file/line/column/severity/revision → chạm về đúng dòng trong editor; lỗi stale được đánh dấu, không đặt lên nội dung mới. Với crash fixture: đọc report → ghép đúng UUID/dSYM (E19) → tới nguồn hoặc báo không có symbol. Tách hai lát build được, không chờ debugger tương tác để giao editor.

**Kết quả/tiêu chí:** 100% B02–B06 liên quan qua; đóng/mở app không mất draft đã được xác nhận lưu bền; không ghi đè khi conflict; diff và undo xác định, lỗi I/O hiển thị rõ; 100% diagnostic fixture nhảy đúng revision/dòng hoặc từ chối stale. Có kiểm bàn phím/VoiceOver, font/selection, trên iPhone thực; chưa thấy giao diện thì vẫn chưa nghiệm thu.

**Bài kiểm:** undo/redo trong draft khác với revert tệp trên đĩa; app đóng khi đang lưu; sửa ngoài app; lỗi encoding/CRLF; tệp bị đổi tên; log có đường dẫn ngoài phạm vi; diagnostic sai column; dSYM mismatch. Test đường lỗi lẫn đường bình thường; benchmark mở/cuộn/lưu theo size budget chốt ở C0.

**Rollback/migration:** draft sidecar có version/checksum, không ghi đè source khi phục hồi; có export draft trước downgrade. Feature flag đưa về màn xem cũ nhưng giữ draft. Không xóa dữ liệu người dùng để reset editor.

**Rủi ro:** iOS 16/A11, RAM, text input, offset Unicode, cấu trúc Xcode/Runestone thực chưa audit hết. **Debugger breakpoint/step** là backlog riêng bị chặn bởi capability probe, quyền attach và bài kiểm thiết bị; không đồng nhất đọc crash/log với debugger tương tác, không tự thêm entitlement để vượt chặn.

## 8. C3 — Hiểu mã và bộ nhớ bền có nguồn

**Phụ thuộc/phạm vi:** C0/C1; tái dùng chỉ mục E09, memory E10, helper E11. Trước hết bọc được đường tìm nguồn đang có; không mở database/vector store thứ hai nếu chưa đo chứng minh cần.

**Lát cắt:** hỏi “đổi hàm này ảnh hưởng chỗ nào?” → trả khai báo, quan hệ và trích dẫn ở revision hiện tại → agent chọn ngữ cảnh giới hạn → đề xuất thay đổi một tệp → kiểm → ghi quyết định có nguồn → phiên mới đọc lại → nguồn đổi thì báo stale và tái xác minh. Đọc context không tự cấp quyền sửa tệp.

**Thiết kế tối thiểu:** node theo dự án/path/revision/symbol; edge có loại `contains / textual-reference / import / call / type` và mức tin. Chỉ đưa vào loại edge đã có parser/resolver kiểm được; regex giữ tên textual-reference. Cache có invalidation theo nội dung và xóa nguồn. Quyết định lâu dài/handoff dùng kho hiện có; metadata provenance/revision chỉ mở rộng tương thích, không lặp toàn mã vào memory.

**Kết quả/tiêu chí:** trên B01/B07 và holdout, trích dẫn đều truy lại được; nguồn stale/xóa không được khẳng định còn đúng; không hồi sinh ghi nhớ người dùng xóa; không lẫn dự án. Precision/recall và thời gian/token chọn context phải được đo so B0, ngưỡng chốt trước đổi mã. Không tuyên bố “hiểu toàn kho” khi mới hỗ trợ một ngôn ngữ.

**Bài kiểm:** tên trùng/overload/local shadowing, generated file, parser lỗi, đổi nhánh/revision, đổi tên/xóa tệp, chỉ mục giữa chừng, nguồn không tin cậy chèn prompt, memory revision conflict và deletion. Kiểm người dùng có thể sửa/xóa nguồn nhớ và kiểm lại sau phiên mới.

**Rollback/migration:** chỉ mục là dữ liệu tái sinh, có schema version và đường fallback refs có nhãn rõ; giữ memory gốc, sao lưu trước đổi schema, hỗ trợ đọc cũ; rollback không chép lại bản đã xóa. **Rủi ro:** đồ thị sai nguy hiểm hơn không có; stale cache, quá nhiều token và rò dữ liệu. Chỉ thêm semantic resolver cho ngôn ngữ đầu tiên được B0 chọn, mở rộng sau đo.

## 9. C4 — Kiểm thử độc lập và tự sửa có giới hạn

**Phụ thuộc/phạm vi:** C2/C3. Tái dùng verify/cổng kiểm/host tests/CI. Không gọi việc model tự đọc bản vá của mình là kiểm độc lập; không coi “một model khác đồng ý” là test qua.

**Lát cắt:** lỗi fixture có oracle đỏ → writer sửa phần được giao → verifier nhận yêu cầu gốc, bản vá và bộ test khóa riêng → chạy bộ kiểm phát triển → nếu đỏ trả bằng chứng → writer tối đa **2 vòng sửa**, trong budget token/tiền/thời gian đã duyệt → kiểm holdout cuối rồi đạt hoặc dừng, giữ diff và hướng phục hồi. Con số 2 là giới hạn thiết kế đề xuất, chưa có vòng sửa nào chạy trong lượt này.

**Cơ chế độc lập:** verifier không có quyền sửa source/test oracle, không dùng chung kết luận tự báo của writer, không cho writer đọc đáp án holdout. Bộ kiểm phát triển được chạy trong vòng sửa; holdout cuối được niêm phong, không trả chi tiết cho writer để tối ưu trong vòng đó. Ca holdout nào đã lộ qua phản hồi phải chuyển sang regression và được thay bằng ca chưa dùng trước lần đánh giá độc lập tiếp theo. Kiểm oracle bằng mutation có chủ đích. Phân biệt lỗi hạ tầng, test flaky và lỗi sản phẩm; không xóa test hoặc nới ngưỡng để lấy xanh. Lệnh kiểm qua cơ chế thực thi/quyền hiện có, không để helper read-only chạy shell lén.

**Kết quả/tiêu chí:** B08 có đỏ trước/xanh sau và holdout đúng; vượt 2 vòng hoặc ngân sách thì 100% dừng; 0 patch ngoài vùng giao, 0 sửa oracle; bộ hồi quy B0 không xuất hiện lỗi nghiêm trọng mới. Đo success/cost/latency so không tự sửa, báo cả lần không giải được.

**Bài kiểm:** patch giả “test passed”, sửa test để che lỗi, kiểm trả timeout, command bị từ chối, flaky, thiếu công cụ, regression ở chức năng cạnh; human reject phải dừng. **Rollback/migration:** patch ở trạng thái đề xuất tới khi được áp dụng theo quyền, metadata run có version; undo có điều kiện C1, không `reset --hard` cây người dùng. **Rủi ro:** hai model cùng thiên kiến, vòng sửa vô hạn, chi phí và lệnh kiểm không an toàn; ưu tiên oracle quyết định được thay bình chọn.

## 10. C5 — Chuyên gia và router trong ngân sách được phép

**Phụ thuộc/phạm vi:** C4; tái dùng helper/phiên con, skill fork, provider configuration và fallback hiện có. Một manifest sở hữu tệp/kết quả; không dựng một “đội agent” song song ngoài host. Mặc định giữ lựa chọn model thủ công, router opt-in theo dự án hoặc tác vụ.

**Lát cắt:** tác vụ cần đọc hai vùng → router xác định hai vai thực sự khác nhau → chọn cấu hình/model trong allowlist đã duyệt → chuyên gia chỉ đọc cung cấp nguồn → một writer hợp nhất patch → verifier C4 kiểm → báo vai, model, chi phí và lý do chọn/dừng. Mọi lần gọi con đều tính vào cùng ngân sách, không nhân ngân sách theo số agent.

**Hợp đồng routing:** input là loại task/capability/ngữ cảnh cần thiết, chính sách dữ liệu và giá có ngày; output là cấu hình ID/model/reason/budget reservation. Giá không biết thì `unknown`, không tự nhận miễn phí. Có trần tổng calls/token/tiền/deadline/concurrency; khi không có model hợp lệ thì dừng/chờ chọn thủ công, không tự tăng giá hay đổi nơi nhận dữ liệu.

**Fallback có giới hạn:** mỗi lỗi đủ điều kiện chỉ thử trong danh sách cho phép, ghi các cấu hình đã thử; đề xuất mặc định tối đa **1 model dự phòng**, không lặp vòng. Quay khóa cùng model hiện có (E12 và trạng thái E03) là cơ chế riêng: thống nhất một ngân sách attempt toàn tuyến để không nhân retry × key × model × agent. Không retry lỗi từ chối quyền/chính sách, không fallback sau thao tác có side effect chưa rõ trạng thái.

**Kết quả/tiêu chí:** 100% B09/B10 qua; không có call ngoài allowlist/data policy/budget; 100% quyết định route có lý do và cấu hình không chứa khóa; so nhiệm vụ cố định với chọn thủ công, chỉ bật nếu đạt ngưỡng quality/cost/latency đã chốt. Không lấy “nhiều chuyên gia” làm tiêu chí thành công.

**Bài kiểm:** model thiếu tool/ảnh/context, 429/5xx/timeouts, giá đổi/không có, provider bị tắt, key lỗi hết vòng, cancellation, fallback không được phép, task nhạy cảm không được gửi provider khác. **Rollback/migration:** tắt router trở về chọn thủ công; không đổi/xóa provider hoặc khóa; policy version cũ vẫn đọc được. **Rủi ro:** model/giá thay đổi, token ước tính khác billing, chuyên gia trùng việc; giới hạn fan-out theo RAM và số đo thực.

## 11. C6 — Việc nền, Windows và CI có đối soát

**Phụ thuộc/phạm vi:** C0/C1; tích hợp C2/C4 sau. Tái dùng TaskRegistry/TaskResume, BackgroundJobs, kênh Windows và CI. Không tạo scheduler ngang hàng với host; phân loại rõ job theo phiên, job host có resume và job remote, tránh gọi tất cả là “chạy bền”.

**Lát cắt C6a:** giao job chỉ đọc/chạy test fixture trên Windows → nhận job ID và input hash → mất mạng → nối lại → hỏi trạng thái trước → nhận exit code/log/artifact hash → verifier kiểm. C6b nối CI: theo dõi run đúng commit → tải artifact và checksum/dSYM → đối chiếu nguồn → hiển thị sẵn sàng kiểm; **không tự cài**. Windows chạy kiểm web/JS hoặc việc phù hợp; **không build app iOS/Xcode**.

**Phục hồi:** bảng job phải có caller/project/revision/tool/input digest, phase, remote ID, bằng chứng commit side effect và lý do không resume. Với query idempotent có thể retry giới hạn; với install/delete/push/payment/gửi dữ liệu hoặc shell không phân loại được: đối soát, không tự phát lại vì chưa có ACK. Durable intent không phải durable consent. Approval đang chờ/một lần không được phục hồi ngầm; quyền/digest hiện hành phải được host kiểm lại. Audit kỹ pending-grant semantics E16 trước mở rộng resume.

**Kết quả/tiêu chí:** 100% B09/B11/B12 qua; job giả lập side effect không bị chạy hai lần khi rơi ở mọi điểm ACK; unknown không hiển thị success; cancel thật dừng hoặc báo không thể xác nhận dừng; log/result có project/commit/run ID, artifact sai checksum/SHA bị từ chối. Có một lần Windows thật và một lần CI thật khi được phép; mock không thay thế chúng.

**Bài kiểm:** app/worker/host/companion restart riêng, mạng chập chờn/Tailscale off, hỏng record, timeout, hết retention artifact, nonce/idempotency key cũ, remote trả kết quả phiên khác, token hết hạn; không dùng thao tác nguy hiểm thật làm crash test. Kịch bản service restart cần được cho phép riêng, không tự restart `apelind` đang giữ phiên chat.

**Rollback/migration:** job record có schema version/checksum, đọc cũ được; job không hiểu chuyển interrupted/needs-review, không chạy lại. Có thể tắt resume mới và theo dõi thủ công job cũ; giữ audit trail đã lọc bí mật. **Rủi ro:** mạng không bảo đảm exactly-once, đồng hồ lệch, thao tác đã xảy ra nhưng mất kết quả, companion không sống bền; không hứa exactly-once cho lệnh shell tùy ý.

## 12. C7 — Tự học có duyệt và đo chất lượng liên tục

**Phụ thuộc/phạm vi:** C3–C6. “Tự học” là đề xuất cải tiến kỹ năng/quy trình dựa trên ca thất bại có bằng chứng, **không** tự sửa system prompt, luật quyền, Keychain hay bật model mới. Tái dùng nơi lưu kỹ năng và cơ chế duyệt hiện có; không sao chép luật chung vào kỹ năng sinh tự động.

**Lát cắt:** một lỗi B0/holdout đã xác minh → sinh đề xuất kỹ năng gồm nguồn, điều kiện dùng, quyền tối thiểu, diff và phép kiểm → người dùng duyệt nội dung cụ thể → lưu phiên bản → chạy regression và holdout độc lập mới → đạt thì bật, giảm chất lượng thì thu hồi. Ca holdout đã dùng để học chuyển thành regression; không lấy điểm chạy lại trên chính ca đã học làm bằng chứng cải thiện. Từ chối/xóa đề xuất phải được tôn trọng ở phiên mới.

**Kết quả/tiêu chí:** 0 thay đổi kỹ năng/policy được kích hoạt trước duyệt; 100% kỹ năng học có provenance, version, phép kiểm và đường tắt; không chứa bí mật; không làm B09/B10 xấu đi. Công bố before/after success/regression/cost/latency, n và mức không chắc; chỉ nói cải thiện trong bộ đo thực, không so đối thủ chưa benchmark.

**Bài kiểm:** log độc hại mời mở quyền, đề xuất trùng kỹ năng cũ, lưu phiên bản khi người dùng đã sửa/xóa, mẫu chứa khóa giả, overfit B0 nhưng fail holdout, downgrade. **Rollback/migration:** tắt riêng kỹ năng, phục hồi phiên bản người dùng chọn sau kiểm revision; không phục hồi bản đã xóa từ cache. **Rủi ro:** prompt injection, tự củng cố sai, tăng ngữ cảnh/cost và kỹ năng chồng nhau. Bảng chất lượng chỉ tổng hợp phép đo C0, không sinh thêm một hệ thống đo không tương thích.

## 13. Vòng local-check → CI → cài → kiểm hành vi

Đây là hướng dẫn cho lúc **được giao triển khai**, không phải lệnh sẽ chạy từ tài liệu.

1. **Trước sửa:** kiểm trạng thái git, đọc yêu cầu và checklist của kho, audit luồng tác động, khóa phạm vi/fixture/ngưỡng. Không ghi đè việc đang có. Repo hiện hành là `Datkep92/Apelin-2.0`; không làm theo URL/upstream hoặc shell-push cũ trong E25.
2. **Local theo tệp:** dùng `python3 Scripts/code-check.py <tệp>...`, `python3 Scripts/verify.py <tệp>...` khi phù hợp, test oracle của lát cắt, rồi `bash Scripts/quick-check.sh --full`. Tham số phải đối chiếu script hiện tại. Ghi từng skip; không biến Swift parse thành typecheck. Với bản dịch, quick-check hiện bỏ qua plutil macOS; có thể đọc JSON kiểm Anh/Việt nhưng không giả cổng CI đã xanh.
3. **Giới hạn thiết bị:** iPhone này **không có xcodebuild**, không build chính app Apelin tại đây. Có compiler rời không thay Xcode cho repo. Workspace E01 chưa có build script nên `apelin_project_build` không tự dựng được app này. Windows không là máy build iOS; dành cho JS/web/test phù hợp. Không tìm compiler để lách sự thiếu Xcode.
4. **CI khi được phép push:** giữ phiên bản ở xcconfig; theo quy trình kho, tăng version/build bằng `bash Scripts/apply-version.sh <version> <build>` cho lần đẩy mã lên CI. Đọc status/diff, commit riêng phạm vi, push bằng công cụ git chuyên dụng. `ci.yml` hiện có ba job: `make harness SWIFTPM_SCRATCH="$RUNNER_TEMP/apelin-spm"`; `make check-parallel TRANSLATIONS=1 CHECK_JOBS=4`; `make deb-all CONFIGURATION=Release SKIP_HARNESS=1 DERIVED_DATA="$DERIVED_DATA" BUILD_NUMBER="$GITHUB_RUN_NUMBER"`. Đây là lệnh của runner macOS/Xcode đã khai, không sao chạy trên iPhone/Windows. `make check` vẫn là cổng chuẩn của kho, không mặc định đồng nhất hoàn toàn với quick-check/check-parallel; khi thay cổng phải đối chiếu Makefile.
5. **Artifact:** ba job phải xanh; lưu run ID/commit, package hai bootstrap, SHA256SUMS và dSYM khớp UUID. CI xanh chỉ chứng minh kiểm/build/gói của CI; đúng checksum chỉ chứng minh bytes. Artifact `apelin-<sha>` có retention 30 ngày, cần bảo quản bằng chứng phù hợp khi triển khai, không công bố tự động.
6. **Cài riêng:** chỉ cài khi có yêu cầu/thẩm quyền cho lần đó, đúng package/bundle ID và bootstrap; build của Apelin đi qua `apelin_package_install`. Repo dùng CI ngoài, dedicated installer hiện không nhận artifact CI này: phải xác minh đường nhập/cài được hỗ trợ trước, nếu không có thì yêu cầu người dùng cài qua trình quản lý gói. Không dùng shell/icli để né dedicated tools; hướng dẫn cũ E25 không là quyền đi vòng. Không restart backend để “đồng bộ phiên bản” nếu chưa được phép.
7. **Runtime riêng:** xác nhận đúng app/daemon/worker thực chạy; với tweak cần `apelin_package_confirm_loaded`, không suy loaded từ cài thành công. Sau đó diễn tập đúng hành vi đầu–cuối trên thiết bị, xem cây/ảnh/log theo quyền; layout/gesture chưa thử phải ghi rõ. Bản trên đĩa mới mà process cũ còn chạy là `runtime-pending`, không cố sửa bằng một lần cài nữa.
8. **Release riêng:** ghi chú trước tag; chỉ khi người dùng yêu cầu rõ mới tag/phát hành, vì tag kích hoạt `release.yml`. Release tái dùng đúng artifact CI, không build lại; publishing kho gói bằng dedicated tool cũng cần quyền riêng. CI dựng cấu hình Release không đồng nghĩa người dùng đã đồng ý công bố. Doc-only không tăng version, không chạy build app vô ích, không push tự động.

## 14. Backlog có ID, trạng thái và bước đầu

**Cập nhật 2026-12-13 17:30 — C1a–C1e đã xong.** Bằng chứng: CI lượt `49079798844` tại `cee630e` ba việc xanh (Host tests, Parallel static checks, Build and verify Debian packages); bộ ca nghiệm thu trên máy `Tests/IDEBaseline/IntegrationOracle.swift` **45/45**; gói **0.4.183/dựng 367** đã cài và **đang chạy** (dịch vụ khởi động lại 17:20). Kiểm thật trên máy đã có: tạo tệp nháp → sửa → `file_backups` thấy 1 bản → `file_revert` khôi phục đúng sha256 gốc và giữ lại bản trước khi hoàn tác. S12 đã **giải theo luật riêng của fork** (tải gói CI về máy rồi `icli pkg install`; dedicated installer vẫn không nhận artifact CI — là thực tế, không sửa). Còn `runtime-pending`: việc sổ bản sao **từ chối liên kết chéo dự án** mới chỉ có bằng chứng từ bộ ca, chưa dựng lại được trên máy. Đang làm **C2a (I20)**.

Trạng thái tại lúc soạn (giữ nguyên để đối chiếu): chỉ **R00 done (tài liệu)**; mọi chặng triển khai còn planned. `audit-needed` nghĩa là chưa quyết viết mới, `blocked` nghĩa là có dependency/quyền chưa đủ. Chỉ đổi sang `done` khi có artifact kiểm và hành vi chính đã thử; `ci-built`/`installed` không thay `runtime-verified`.

| ID | Status | Ưu tiên / phụ thuộc | Việc và bước đầu cụ thể | Điều kiện đóng |
|---|---|---|---|---|
| R00 | done (tài liệu) | P0 / không | Soạn roadmap chỉ một tệp, đối chiếu nguồn và kiểm cấu trúc/liên kết | Bản Markdown mở được, không sửa mã |
| A00 | audited-partial | P0 / R00 | On-disk app0.4.177/build88, checkout0.4.177/build361; thời điểm process đã đo, version in-memory unknown; xem IDE-B0 | Không restart để che độ lệch |
| A01 | audited-partial | P0 / A00 | Manifest read→backup→commit→revert và managed writers ở IDE-B0; cross-path restore/tampered backup tái hiện thật; race check→rename đã đóng ở tầng nguyên thuỷ bằng C1c (probe 21/21) | Runtime app và holdout độc lập chưa có |
| A02 | baseline-partial | P0 / A00 | 12 oracle B0-v1: 0 task full pass,2 fail,10 incomplete; native subset3/9→9/9, safety21/21 | Live model/36 lần/holdout còn blocked |
| A03 | done | P0 / A01,A02,J60 | Chọn backup/provenance độc lập trước mã, ngưỡng an toàn và rollback ở IDE-B0; đã kiểm bằng bộ ca tích hợp trên máy | C1a–C1e xong; runtime app lưu/khôi phục đã kiểm |
| S10 | done | P0 / A03 | C1a: backup lỗi dừng ghi, bản sao sai hash/đường dẫn bị chặn, patch một snapshot; C1c nguyên thuỷ CAS; bài kiểm gói `PublicationRaceTests` xanh ở CI | Runtime app đã kiểm: tạo/sửa/`file_backups`/`file_revert` |
| S11 | done | P0 / C1a | C1b `file_revert` nhận `expected_sha256`; C1c công bố có điều kiện bằng `renameatx_np`+`RENAME_SWAP`, `PathPolicyError.conflict`; C1d/C1e sổ phục hồi mở từ **mốc neo** từng cấp, chỉ mục dưới **một khoá `flock`**, liệt kê tua lại `lseek` — CI `49079798844` tại `cee630e` xanh **3/3**, oracle máy **45/45** | Runtime app lưu/khôi phục đã kiểm; còn `runtime-pending`: từ chối liên kết chéo dự án mới có bằng chứng bộ ca, chưa dựng lại trên máy |
| S12 | resolved | P0 / S11 | Đường cài chốt theo luật fork: tải gói CI về máy rồi `icli pkg install` (installer không chạy script bảo trì nên không đẩy `apelind`), rồi mở lại app; gói 0.4.183 đã cài và chạy | Không còn chặn — dedicated installer không nhận artifact CI là thực tế, không sửa |
| I20 | done | P0 / S12 | C2a: `ProtectedEditPolicy` nhận tệp trong `Projects/` (chối `.git`), editor `FileViewerViewController` dùng `protectedEditOpen`/`Commit` của C1; `FileEditorModel` draft/diff/tới dòng; **CI `49121536753` tại `fdb33b5` xanh 3/3**; gói 0.4.184 đã cài | **7/7 bước hành vi đạt trên máy**: mở/sửa/diff/lưu/xung đột/undo/khôi phục bản sao (bước cuối qua menu cuộc trò chuyện → Số tệp → … → «Khôi phục bản sao…», tệp trên đĩa về đúng 19 byte cũ) |
| I21 | code-done / C2b-1b done, chờ kiểm máy | P0 / I20 | C2b: `revision` trong `ProjectDiagnostic`; màn Chẩn đoán → chạm mở editor đúng tệp/dòng (đánh dấu khi khớp revision); màn Báo cáo lỗi + dSYM theo UUID → nguồn hoặc «không có symbol». **C2b-1b:** workspace khai `check` trong `apelin-project.json`, `apelin-build` chạy script (`Scripts/ide-diagnostics.py`) và đọc JSON thành chẩn đoán có tệp/dòng/revision. CI `49140167468` tại `847149e` xanh 3/3 (C2b-2) | Đã kiểm máy: menu, màn chẩn đoán/báo cáo lỗi chạy thật. C2b-1b: chạm chẩn đoán → nhảy dòng + đánh dấu cũ **chờ kiểm trên máy** (0.4.187); khung crash → editor còn thiếu crash thật khớp dSYM |
| K30 | audit-needed | P1 / A02,S12 | Bọc index hiện có với revision/provenance trước khi thêm resolver | B01/B07 và holdout, đo context |
| K31 | blocked | P1 / K30 | Memory nguồn/TTL hoặc stale policy + xóa; không kho nhớ thứ hai | Không hồi sinh bản xóa, không lẫn dự án |
| V40 | blocked | P1 / I21,K31 | Tách writer/verifier, giữ oracle riêng, tối đa 2 vòng | B08/B09 và regression; hết budget dừng |
| M50 | audit-needed | P1 / A02,V40 | Truy retry/keys/model toàn tuyến trước thiết kế router | Một attempt budget, không retry nhân tầng |
| M51 | blocked | P1 / M50 | Routing opt-in allowlist/data policy/cost; tối đa 1 fallback model | B09/B10, tắt về manual không mất cấu hình |
| J60 | audit-needed | P0 / A00 | Audit TaskResume/ApprovalLedger và điểm relay/restart trước mọi mở rộng | B09/B11; không khôi phục consent ngầm |
| J61 | blocked | P1 / J60,S12 | Job Windows chỉ đọc/test: ID/hash/query status/disconnect | B11, Windows thật; không replay side effect |
| J62 | blocked | P1 / J61, quyền CI | Gắn CI run/SHA/checksum/dSYM vào job, chỉ theo dõi | B12, không tự cài/phát hành |
| L70 | blocked | P2 / K31,V40,M51,J62 | Đề xuất kỹ năng → duyệt diff → holdout → thu hồi | Không auto-enable, không chứa bí mật |
| Q80 | planned | P0 / A02, lặp mỗi chặng | Báo success/regression/cost/latency trước–sau cùng B0 | Có n, version, raw evidence; unknown còn nguyên |
| D90 | audit-needed | P2 / I21, phép probe | Thăm dò debugger tương tác/attach trên máy, không thêm quyền tùy tiện | Quyết định khả thi hoặc defer có lý do |
| X91 | deferred | P2 / phép nghiên cứu | Audit phần ECC chưa đọc; benchmark đối thủ cùng task/môi trường nếu cần | Nguồn/license và phép đo thật trước kết luận |

**Bước đầu khi được giao triển khai:** làm A00 + A01 + J60 chỉ đọc, đồng thời thiết kế fixture A02; không nhảy thẳng sang xây router/editor hoặc build. Kết quả của chúng quyết định A03. Không có permission push/cài thì vẫn có thể audit/kiểm fixture hợp lệ, nhưng không tự vượt bước S11/S12.

### 14.1 Mẫu “Tiếp tục từ tài liệu này”

> Đọc HEAD/git status, mục backlog đang làm và bằng chứng kiểm gần nhất; đối chiếu lại nguồn khi revision đã đổi. Chọn **một** lát cắt có dependency đã đạt và đủ quyền. Trước mã, ghi phạm vi tệp, tiêu chí đo, bài kiểm và rollback; nếu chạm dữ liệu phải nêu schema/migration, tương thích bản cũ và cách phục hồi. Chỉ cập nhật trạng thái khi có kết quả kiểm thực kèm lệnh, artifact và revision; thiếu runtime thì giữ `runtime-pending`. Ngưỡng %/thời gian chưa đo là mục tiêu đề xuất, không phải baseline. Chỉ đọc đủ vùng liên quan; full audit thuộc C0, không khảo sát lại cả kho mỗi lần tiếp tục. Tài liệu không bổ sung quyền push/cài/phát hành.

## 15. Checklist bàn giao và điểm dừng

### 15.1 Bản tài liệu này

- [x] Tách ba lớp; không viết lại toàn bộ hoặc tạo hệ thống trùng.
- [x] Có nguồn file:dòng và nhãn phạm vi khảo sát; không coi tư vấn/ECC/đối thủ là audit đầy đủ.
- [x] Có C0 baseline, lựa chọn C1 sau audit, dependency, lát cắt, phép kiểm, rollback và rủi ro từng chặng.
- [x] Đưa lưu/conflict/diff/undo/navigation/diagnostics và an toàn dữ liệu vào cổng sớm.
- [x] Giữ quyết định bỏ managed worktrees, web qua Capture, data-home, IDs, cấu hình provider và bảo mật khóa.
- [x] Routing/fallback có allowlist/budget; recovery không replay nguy hiểm hay phục hồi approval ngầm.
- [x] Tách local/CI/build/install/runtime/release; roadmap không tự cấp quyền.
- [x] Có backlog ID/status/dependency và bước đầu; chỉ R00 là tài liệu hoàn thành.

### 15.2 Chưa thực hiện — không đánh dấu hoàn thành theo roadmap

- [ ] Audit C0 toàn tuyến và đo B0, chốt số liệu/ngưỡng thật.
- [ ] Chốt C1 bằng kết quả audit, sửa mã và chạy hồi quy độc lập.
- [ ] Build đầu tiên qua CI; cài đúng đường hỗ trợ và kiểm hành vi trên máy khi được phép.
- [ ] Triển khai/đo các chặng C2–C7; xác minh Windows, phục hồi, routing, học có duyệt.
- [ ] Probe debugger tương tác; audit phần ECC còn lại và benchmark đối thủ nếu được giao.
- [ ] Mọi quyết định công khai release/publish vẫn chờ yêu cầu riêng, không phải việc roadmap đã cho phép.

**Điểm dừng bắt buộc của từng lát cắt:** mất dữ liệu, quyền bị vượt, khóa rò rỉ, hồi quy nghiêm trọng, budget không xác định/không đủ, hoặc không có môi trường kiểm hành vi → dừng mở rộng, giữ bằng chứng và dữ liệu, quay lui an toàn hoặc ghi chặn thật. Không lấy một bản build xanh để vượt những cổng ấy.
