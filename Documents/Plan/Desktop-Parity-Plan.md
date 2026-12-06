# Kế hoạch nâng cấp Apelin tiệm cận Claude Code / Codex desktop

Đo ngày 07/12/2026 trên máy đang dùng. Mỗi con số dưới đây lấy từ lệnh thật, ghi
kèm cách đo để phiên sau lặp lại được.

## 0. Nền đo được

| Hạng mục | Số đo | Cách đo |
|---|---|---|
| Máy | iPhone10,6 (iPhone X), A11, 6 nhân, iOS 16.6, rootless (Dopamine) | `uname -a` |
| RAM | ~2,76 GB dùng được; trang trống ~48 MB lúc đo (máy đang chạy 5 phiên agent) | `vm_stat` |
| Đĩa | trống 8,7 GB (dùng 35 GiB/59) | `df -h` |
| Tải | load average 4,06 (6 nhân) | `uptime` |
| Trình biên dịch | clang 16.0 Procursus (arm64-apple-ios16.0), swiftc 5.9.2 | `clang --version` |
| Bộ công cụ khác | python3 3.9.9, node 22.19 (jitless), perl, git, gh, icli, tesseract, jq, curl, ldid, dpkg-deb, make | `command -v` |
| Thiếu | xcodebuild, SwiftPM (`swift package` không có), JIT/WebAssembly, ffmpeg | `swift package dump-package` → "unable to invoke subcommand" |
| Cổng kiểm tại máy | `Scripts/quick-check.sh --full` → 10 đạt, 0 lỗi, 1 bỏ qua, **20,0 s** | `time bash …` |
| CI gần nhất | tổng **24 phút 58 giây**; build gói 16,4 phút; host tests 24,9 phút; static 17 s | `gh api …/runs/<id>/jobs` |
| Kho mã | app ~320 tệp Swift, daemon 74 tệp, 5 worker, Packages ~930 tệp | `file_list` |

## 1. Đối chiếu năng lực

| Năng lực của Claude Code / Codex desktop | Apelin hiện tại | Ghi chú |
|---|---|---|
| Agent hội thoại dùng công cụ | **Có**, 90 công cụ | `Packages/ApelinAgent/Sources/ApelinAgent/Tools/ToolCatalog.swift` |
| Đọc/sửa/tạo tệp, sao lưu, quay lại | **Có** (`file_*`, `file_backups`, `file_revert`) | |
| Chạy lệnh shell, terminal | **Có** (`shell_run`, PTY trong `Apelind/Session/Terminal`) | |
| Biên dịch và kiểm ngay tại máy | **Không** | swiftc 5.9.2 không đọc nổi cú pháp Swift 6 của kho ("unexpected ',' separator"); không có SwiftPM/xcodebuild |
| Nhiều phiên song song | **Có** (conversation tools, tranh chấp tệp được dặn bằng lời) | chung một thư mục dự án |
| Bản sao làm việc riêng (worktree) | **Không** | không có công cụ, không có thư mục tách |
| Trình soạn mã trong app | **Không** | `Apelin/Interface/Files/FileViewerViewController.swift` đặt `isEditable = false`; Runestone đã đóng gói nhưng app không dùng |
| Soát thay đổi, nhận/từ chối từng đoạn | **Không** | chỉ có màn xem diff một chiều |
| Subagent | **Có** | phiên con thật, sâu 2 tầng, trần 6 |
| MCP (cắm công cụ ngoài) | **Mã có, chưa nối** | `Packages/ApelinAgent/Sources/ApelinAgent/MCP/MCPServers.swift` dựng đủ cầu; nơi dựng phiên không bao giờ truyền server nào |
| Hooks vòng đời | **Không** | |
| Lệnh gạch chéo tự định nghĩa | **Một phần** | kỹ năng + `viet-command-menu`, không có tệp lệnh |
| Ghi nhớ, kỹ năng, nén hội thoại, plan mode, rewind | **Có**, mạnh hơn bản desktop | |
| PR: tạo, xem, duyệt, gộp | **Không** | `gh` đã cài sẵn trên máy |
| Issue | **Có** (tạo, sửa) | |
| Web tìm/đọc, trình duyệt, tạo ảnh | **Có** | |
| Điều khiển màn hình máy | **Có** (đặc thù điện thoại) | |
| Ảnh đưa vào | **Có** (camera, thư viện) | |
| Giọng nói | **Không** | |
| Đa cửa sổ, màn hình ngoài | **Không**; app khai `TARGETED_DEVICE_FAMILY = "1,2"` nên chạy được trên iPad | |
| Phiên chạy tiếp khi đóng app | **Có** (worker dưới daemon) | |
| Phiên sống qua khởi động lại | **Một phần** (`Apelind/Session/TaskRegistry.swift` chỉ tiếp việc cài/build, không tiếp phiên agent) | |
| Chọn model theo phiên, thử lại khi bị hạn mức | **Có** (`Accounts/`, `RateLimitRetry.swift`) | |

## 2. Trần cứng — không đưa vào kế hoạch

1. **Biên dịch ngay trên điện thoại.** swiftc 5.9.2 không đọc nổi cú pháp kho này, không có SwiftPM, không có xcodebuild, không cài được bộ công cụ Apple (thiếu `FEAT_LRCPC`). Đường gỡ duy nhất không phải là ép máy này biên dịch, mà là **đẩy việc biên dịch sang một máy tính ghép đôi** — xem P1b. Nếu chưa có máy tính thì vòng xác nhận buộc đi qua CI.
2. **JIT / WebAssembly trong tiến trình** — nhân từ chối, đã đo 4 cách.
3. **Màn hình lớn, nhiều màn hình, GPU rời** — thuộc phần cứng.
4. **Hàng đợi việc dài trên đám mây** — máy này là một thiết bị, không có máy phụ.

## 3. Kế hoạch theo giai đoạn

Thứ tự theo tỉ lệ "gỡ được nhiều việc nhất trên mỗi phiên làm việc". Mỗi việc ghi
tiêu chí nghiệm thu bằng lệnh/số đo được, không bằng cảm giác.

### P0 — Nhịp đo (1 phiên)

- `Scripts/loop-bench.sh`: in bảng số của §0 (quick-check, số tệp, CI gần nhất qua `gh`), chạy < 40 s.
- Gắn vào `quick-check.sh` một dòng in thời gian từng cổng để thấy cổng nào phình.
- Nghiệm thu: chạy script, in đủ 6 dòng số; `quick-check --full` vẫn 0 lỗi.

### P1 — Vòng lặp CI nhanh (3–4 phiên) — gỡ nút cổ chai lớn nhất

1. **Job "build nhanh"**: chỉ build app + daemon (bỏ 4 extension phát triển, extension công cụ agent, kho GPL), đẩy gói dev làm artifact. Mục tiêu ≤ 10 phút, đo bằng `gh api …/jobs`. Việc 90 % lần sửa cần.
2. **Host tests từ 24,9 phút xuống ≤ 12**: `swift test --parallel`, tách theo gói, cache thư mục checkout SwiftPM bằng `actions/cache`, đặt `timeout-minutes` riêng.
3. **Cache build**: cache `DERIVED_DATA` và thư mục checkout giữa các lần chạy; đo lại tổng CI.
- Nghiệm thu: một push có mã đổi → job nhanh xanh/đỏ trong ≤ 10 phút (số thật từ `gh api`); CI đầy đủ ≤ 18 phút; `make check-parallel` vẫn xanh.

### P1b — Máy tính đồng hành: đưa biên dịch ra khỏi điện thoại (4–5 phiên)

Kênh điện thoại ↔ máy tính Windows **đang được làm dở** ở phiên khác: giao thức ghi tại
`Documents/Computers/PROTOCOL.md`, mã app ở `Apelin/Interface/Computers/`. Kênh đó mới có
`exec`, `job`, `list`, `get`, `put` — đủ để chạy lệnh và chuyển tệp, **chưa** có công cụ agent
dùng nó và chưa có phần build. Kế hoạch này **không sửa** các tệp đó khi phiên kia còn làm;
mọi việc dưới đây chờ kênh chốt xong rồi mới nối.

1. **Công cụ agent cho máy tính**: `computer_run` (chạy lệnh, có duyệt, có thời hạn),
   `computer_files` (đọc/ghi trong thư mục chia sẻ), `computer_status`. Mỗi cái đi qua cổng
   duyệt như công cụ hệ thống, và phải nói rõ đang chạy trên máy nào.
2. **Đường build trên máy tính**: script `ApelinCompanion` nhận một lệnh chuẩn hoá —
   "đồng bộ kho từ điện thoại (`put`) → chạy `make check` / `swift build` / `xcodebuild` (nếu máy
   có Xcode) → trả log + tệp kết quả". Thiếu Xcode thì ít nhất chạy được `make check` và
   `swift test` — đúng hai việc CI đang làm và đang tốn 25 phút.
3. **Một lệnh, ba nơi**: `apelin_project_build` chọn nơi chạy — máy này (workspace), máy tính
   ghép đôi, hay CI. Cùng một kết quả trả về: log + gói + lỗi có cấu trúc.
4. **An toàn**: chỉ máy đã ghép đôi; lệnh chạy trên máy tính vẫn cần Sếp duyệt đúng như
   `shell_run`; không cho lệnh tự leo thang qua lại hai chiều.
- Nghiệm thu: sửa một tệp Swift trên điện thoại → gửi sang máy tính → nhận log biên dịch
  trong ≤ 5 phút; một lệnh `make check` chạy trên máy tính trả về đúng như chạy trên CI.

### P2 — Editor thật và soát thay đổi (5–6 phiên) — giá trị cảm nhận lớn nhất

1. **Bật Runestone cho `FileViewerViewController`**: sửa được, tô màu Swift/ObjC/JSON/Markdown bằng grammar đã đóng gói trong `Packages/Runestone`; lưu qua dịch vụ backup sẵn có (giữ `expected_sha256`), có nút hoàn lại.
2. **Mở nhanh và tìm trong dự án**: ô tìm tệp mờ (fuzzy) + tìm chuỗi, mở đúng dòng được chat trích dẫn.
3. **Soát thay đổi hai chiều**: màn diff (hai cột trên iPad, một cột trên iPhone) cho phép nhận/từ chối từng khối; từ chối = khôi phục từ bản sao lưu.
- Nghiệm thu: mở tệp, sửa một dòng, lưu, agent đọc thấy đúng; xem diff của một lượt agent, từ chối một khối thì tệp trở lại đúng như trước (so sha256).

### P3 — Song song an toàn bằng bản sao (4 phiên)

1. Công cụ `git_worktree_add/list/remove` và tuỳ chọn `worktree: true` cho `apelin_conversation_create`.
2. Phiên con nhận thư mục riêng: công cụ tệp, `shell_run`, git đều chạy trong bản sao đó.
3. Nút **gộp lại**: đưa thay đổi từ bản sao về dự án (cherry-pick hoặc vá diff), có bước kiểm `quick-check` trước khi gộp.
4. Trần 2 bản sao cùng lúc (đĩa 8,7 GB, RAM 2,76 GB); tự dọn bản sao khi phiên con xong.
- Nghiệm thu: hai phiên sửa hai tệp khác nhau cùng lúc, gộp cả hai sạch, không xung đột; `git worktree list` đúng.

### P4 — Mở rộng công cụ: MCP, hooks, lệnh riêng (3–4 phiên)

1. **Nối MCP thật**: màn Settings ▸ MCP thêm/sửa/xoá server HTTP; lưu tên, URL, header (không ghi token ra log); truyền vào `AgentSessionConfiguration.mcpServers` để `MCPBridge.connect` chạy. Mọi công cụ MCP vẫn đi qua cổng duyệt như công cụ hệ thống.
2. **Hooks dự án**: tệp `.apelin/hooks.json` (trước/sau mỗi công cụ, trước commit), chạy qua `shell_run` có duyệt, có thời hạn và log.
3. **Lệnh riêng**: tệp markdown trong `~/Documents/wiki.qaq.apelin/commands/`, gõ `/tên` là chèn nội dung; gộp kinh nghiệm `viet-command-menu` thành tệp lệnh thật.
- Nghiệm thu: một server MCP https công khai hiện công cụ của nó trong phiên và gọi được; một hook chặn được một lệnh và ghi log; một lệnh riêng chạy đúng.

### P5 — GitHub sâu hơn (2 phiên) — `gh` đã có trên máy

- Công cụ: `git_pr_create`, `git_pr_list`, `git_pr_view` (kèm review comment), `git_pr_review`, `git_pr_merge`, `git_check_log` (đọc log job CI theo số hiệu).
- Nghiệm thu: từ một bản sao ở P3 tạo PR thật, đọc được review comment, gộp được khi xanh.

### P6 — Bền và tiện (3–4 phiên)

1. **Phiên sống qua khởi động lại**: lưu nhật ký sự kiện phiên agent, tiếp tục sau reboot như `TaskResume` đang làm cho việc cài/build.
2. **Hàng đợi lượt**: xếp nhiều lượt cho một phiên, chạy lần lượt; khi máy nóng (load > 6) thì hoãn và báo bằng thông báo.
3. **Giọng nói**: nhập bằng `SFSpeechRecognizer` chạy tại máy, tiếng Việt.
4. **iPad và bàn phím ngoài**: hai khung (chat | tệp) trên iPad, phím tắt ⌘K mở nhanh, ⌘⇧P bảng lệnh.
- Nghiệm thu: mỗi mục một phép thử riêng, ghi số đo.

## 4. Phụ thuộc và thứ tự

- P0 → P1 chạy được ngay, không đụng mã app.
- **P1b chờ phiên đang làm kênh `Computers` chốt xong** (không sửa tệp của phiên đó); xong kênh thì P1b mở đường cho mọi giai đoạn sau chạy nhanh hơn, nên đặt ngay sau P1.
- P2 và P3 độc lập nhau, chạy song song được (khác vùng tệp: `Apelin/Interface/Files` so với `Apelind/Session` + `Packages/ApelinKit/Operations`).
- P4 phụ thuộc P0 (đo) nhưng không phụ thuộc P2/P3; P5 phụ thuộc P3 (cần bản sao để tạo nhánh).
- P6 sau cùng vì chạm tầng phiên và giao diện nhiều nhất.

## 5. Số đo phải theo dõi sau mỗi giai đoạn

1. **Thời gian từ "sửa một tệp" đến "có log biên dịch"**: hiện ~25 phút (CI); mục tiêu ≤ 10 phút (CI nhanh, P1) và ≤ 5 phút (máy tính ghép đôi, P1b).
2. Job CI nhanh (mục tiêu ≤ 10 phút) và CI đầy đủ (≤ 18 phút).
3. `quick-check.sh --full` (giữ ≤ 25 s).
4. Số thao tác để đi từ "agent sửa xong" đến "Sếp thấy thay đổi": hiện 3 (mở màn xem tệp, cuộn, quay lại); mục tiêu 1 (bấm vào thẻ thay đổi trong chat).
5. Số phiên song song an toàn: hiện 1 người ghi/thư mục; mục tiêu 3 (1 gốc + 2 bản sao).
6. Số công cụ agent: hiện 90; sau P4 và P5 tăng thêm MCP động + 6 công cụ git.

## 6. Tinh chỉnh những gì đã có (đều có số đo kèm)

### 6.1 Ngữ cảnh mỗi lượt đang phình
Mô tả công cụ (`ToolCatalog.swift`) 84 KB mã nguồn, lời nhắc hệ thống (`SystemPrompt.swift`) 30 KB —
phần gửi cho model ước 10–15 nghìn token **trước khi model đọc tin nhắn của Sếp**, trả tiền lại ở
mỗi lượt. Tinh chỉnh: (a) mô tả một dòng, bản đầy đủ tra bằng `apelin_tool_help` mới; (b) nạp công
cụ theo nhóm (tệp / git / hệ thống / màn hình) và bật nhóm khi cần; (c) giữ prompt cache (đã đọc
được số cache trong `ChatContextUsage`). Đo: token đầu vào trung bình mỗi lượt, mục tiêu −40 %.

### 6.2 Trần bộ nhớ 64 bản / 32 KB là trần thật
`MemoryStore.maximumRecords = 64`, `maximumContentBytes = 32768` (`Packages/ApelinKit/Sources/ApelinCore/MemoryStore.swift`).
Sếp đang dùng 19 bản, phần lớn là handoff dài. Tinh chỉnh: thân dài chuyển thành tệp `.md` trong dự
án, ghi nhớ chỉ giữ một dòng trỏ — thêm công cụ `apelin_memory_file_save` để làm việc đó tự động,
kèm cảnh báo khi kho vượt 75 %.

### 6.3 Máy bị sức ép bộ nhớ thật
Ba báo cáo `JetsamEvent` trong 9 giờ (21:55, 22:26, 00:09 hôm nay) — xem bằng `apelin_crash_list`.
Nguyên nhân khớp với số đo: RAM trống 21–48 MB khi 5 phiên agent cùng chạy, load 4,0/6 nhân.
Tinh chỉnh: (a) hàng đợi mở phiên — không mở phiên thứ 5 khi RAM trống dưới 200 MB; (b) ảnh trong
ngữ cảnh phải nén trước khi gửi; (c) tự hạ số tiến trình dịch khi load > 5.

### 6.4 Chọn model theo việc
`ModelHealth`, `RateLimitRetry`, `ModelTuning` đã có nhưng Sếp phải tự chọn. Bổ sung: gợi ý model
theo việc (đọc/tìm → model rẻ; sửa mã → model mạnh), hiện chi phí từng lượt, cảnh báo trước khi
chạm ngưỡng nén.

### 6.5 Nén hội thoại có kiểm soát
Đang nén tự động khi vượt ngưỡng. Thêm: bản tóm tắt có cấu trúc (quyết định / tệp đã đổi / việc còn
lại), cho Sếp xem và sửa trước khi thay lịch sử.

### 6.6 Phê duyệt và tìm kiếm
Thêm luật duyệt theo mẫu (luôn cho `git status`, luôn hỏi `rm`, cấm đẩy thẳng lên main), nhật ký
duyệt tra được; tìm trong toàn bộ lịch sử hội thoại và nhảy tới đúng lượt.

## 7. Bổ sung mới (ngoài P0–P6)

1. `apelin_tool_help` — tra mô tả đầy đủ của một công cụ (đi kèm 6.1).
2. **Bảng chi phí và tốc độ**: token, tiền, giây mỗi lượt, số lần gọi công cụ — theo phiên, theo ngày.
3. **Hàng đợi việc bền**: xếp nhiều yêu cầu, chạy qua đêm, báo khi xong (đã có thông báo và Live Activity).
4. **Nén ảnh trước khi gửi** (cắt cạnh dài, giảm chất lượng) — giảm token và giảm Jetsam.
5. **Thẻ thay đổi trong chat**: mỗi lượt có sửa tệp thì một thẻ tóm tắt, bấm là mở màn soát (nối P2).
6. **Mốc quay lại cả lượt**: khôi phục mọi tệp một lượt đã đổi (bản sao lưu đã có sẵn), không chỉ từng tệp.
7. **Chế độ chỉ đọc** cho phiên phụ đóng vai người soát.
8. **Xuất dự án** kèm lịch sử để mở trên máy khác.
9. **Hẹn giờ**: chạy việc định kỳ (ví dụ mỗi sáng kiểm CI) bằng launchd mà daemon đã có.
10. **Giọng nói** (đã nằm trong P6, nhắc lại vì rẻ).

Thứ tự đáng làm trong nhóm này, theo mức gỡ việc trên mỗi phiên: 6.1 → 7.2 → 6.3 → 7.5 → 6.2.
