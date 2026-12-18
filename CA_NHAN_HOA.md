# Cá nhân hoá Apelin — quy tắc, quy trình build, trạng thái

Tài liệu này dành cho **bất kỳ ai** build lại bản Apelin cá nhân hoá của kho
`Datkep92/Apelin`. Đọc hết file là hiểu cấu trúc repo, biết cách build đúng,
và biết mình không được phá cái gì.

> **Quy tắc sống:** mục 6 — *Nhật ký cá nhân hoá & bản vá* — là sổ ghi chép
> sống. Mỗi lần thêm một cá nhân hoá mới hoặc một bản vá (fix), **bắt buộc**
> thêm một dòng vào đó (mục 6.3 ghi cách ghi), không xoá dòng cũ, không ghi đè.
> Ai build sau chỉ cần đối chiếu mục 6 để biết cái gì phải còn nguyên vẹn.

---

## 1. Bản build này là gì

- **Upstream** (gốc, nguồn mở): `owngoal-dev/Apelin`
- **Origin** (fork cá nhân, bản build thật): `Datkep92/Apelin`
- Base luôn là **upstream mới nhất**; cá nhân hoá luôn nằm ở commit riêng của
  fork, ở trên đỉnh base.
- Build bằng **GitHub Actions** (CI) trên kho fork — không cần Mac.
  - `.github/workflows/ci.yml` — chạy mỗi lần push vào `main`: test + đóng gói `.deb`.
  - `.github/workflows/release.yml` — chạy khi tạo tag `v...`, phát hành release.
  - `.github/workflows/sync-upstream.yml` — đồng bộ upstream (chạy thủ công).
- Máy đích hiện tại: iPhone10,6 · iOS 16.6 · bootstrap **rootless**
  → dùng gói **`iphoneos-arm64`** (arm64, **không** phải arm64e).

## 2. Cấu trúc repo

| Đường nơi | Vai trò |
| --- | --- |
| `Apelin/` | App chính (giao diện UIKit): sidebar dự án, chat, ô soạn thảo, cài đặt. `Application/LegacyHome.swift` là màn hình chính. |
| `Apelind/` | Daemon chạy nền với quyền cao: quản lý phiên hội thoại, gọi công cụ, chính sách cho phép (Ai được làm gì). |
| `Packages/ApelinAgent/` | "Bộ não" agent: prompt hệ thống, những gì đưa vào ngữ cảnh, danh sách công cụ, quy tắc hội thoại. |
| `Packages/...` | Các thư viện Swift dùng chung (giao thức app ↔ daemon, tính năng lõi). |
| `Extensions/` | Các công cụ mở rộng của agent (assembler, disassembler…) cài riêng. |
| `Workers/` | Tiến trình phụ chạy nền (agent worker, channel host…). |
| `Shared/`, `Widgets/` | Mã dùng chung; tiện ích màn hình chính. |
| `Configuration/` | Phiên bản (`Version.xcconfig`), cấu hình build. |
| `Scripts/` | Kiểm tra và đóng gói: `check-*.py`, `check-checklist.sh`, `package-deb.sh`… |
| `Packaging/` | Kế hoạch cài đặt gói `.deb`. |
| `Documents/` | Tài liệu: `Compatibility.md`, `Distribution.md`, trang web… |
| `Tests/` | Test của app/daemon. |
| `Makefile` | Lệnh build: `deb`, `check`, `set-version`, `harness`… (xem `make help`). |
| `CHECKLIST.md` | Danh mục kiểm tra bản phát hành; `make check` chạy mục này **đầu tiên**. |
| `AGENTS.md` | Quy tắc dành cho agent đọc repo này. |
| `apelin-project.json` | Mô tả để Apelin nhận biết và build được dự án (kiểu workspace). |

## 3. Quy tắc cá nhân hoá

1. **Base = upstream mới nhất.** Trước khi làm việc lâu, `git fetch upstream main`
   và merge vào `main`. **Không** fetch/push **tag** của upstream
   (tag `v...` sẽ làm `release.yml` của fork phát hành nhầm).
2. **Cá nhân hoá = commit riêng, dễ tách.** Một ý một commit, tiêu đề nêu đúng
   hành động (kiểu "Keep several configurations of one provider…"). Không trộn
   việc cá nhân hoá vào commit merge.
3. **Không đổi định danh:** package id `wiki.qaq.apelin`, bundle id, `projectID`
   của folder — đổi một lần là thành gói/du án khác.
4. **Không tự làm `.deb` bằng tay** (dpkg-deb/ar/tar ngoài CI): gói phải đi ra
   từ CI để qua được mọi bước kiểm tra.
5. **Không force push**, không đổi URL remote để lách từ chối.
6. **Mọi thay đổi đều ghi vào mục 6.** Không có dòng tại mục 6 = chưa được coi
   là cá nhân hoá chính thức, có thể bị bản merge sau đẩy mất.
7. Khi resolve conflict lúc merge upstream: **giữ phần cá nhân hoá của fork**
   (đặc biệt `ModelProvidersController.swift`, `Localizable.xcstrings` —
   xem dòng "Conflicts resolved" trong commit `0428636` làm mẫu).

## 4. Quy trình build lại từ đầu

### 4.1 Đồng bộ base với upstream
```sh
cd <repo>                       # /var/mobile/Documents/wiki.qaq.apelin/Projects/Apelin
export TMPDIR=/tmp              # mọi lệnh gh trên máy này cần thế
git fetch upstream main
git merge upstream/main          # giữ nguyên commit ở mục 6; xem lại mục 3.7 khi có conflict
```

### 4.2 Build bằng CI
```sh
gh run list -R Datkep92/Apelin                 # 2 run song song, mỗi run ~20–27 phút
gh run watch <run id> -R Datkep92/Apelin       # có thể thoát sớm, poll bằng:
gh api "repos/Datkep92/Apelin/actions/runs/<run id>" --jq .status
```
Artifact có tên **`apelin-<full sha>`**.

### 4.3 Tải bản dựng về máy
```sh
TMPDIR=/tmp gh run download <run id> -R Datkep92/Apelin -n apelin-<sha> -D /tmp/apelin-art
sha256sum -c SHA256SUMS        # trong /tmp/apelin-art, nếu file này có
```
Chỉ giữ `.deb` **`iphoneos-arm64`**, copy vào `Downloads` làm lưu trữ.

### 4.4 Cài lên máy
```sh
# chạy bằng root (shell_run root:true) — nhà cài KHÔNG chạy maintainer script của gói
icli pkg install <đường dẫn .deb>
# sau khi cài xong, để app đọc binary mới:
icli app kill wiki.qaq.apelin --force
icli app launch wiki.qaq.apelin
```
- **Không bao giờ** để `postinst` chạy: nó sẽ `bootout apelind` và giết luôn phiên
  agent đang nói chuyện. Không restart `apelind` khi chưa có đồng ý của người dùng.

### 4.5 Kiểm tra sau build
```sh
python3 Scripts/check-accessibility.py Apelin
sh Scripts/check-checklist.sh CHECKLIST.md
python3 Scripts/check-stale-strings.py "Apelin Widgets"
python3 Scripts/check-format-strings.py "Apelin Widgets"
```
- `check-translations.py` **không bao giờ pass** trên máy này (thiếu `plutil` của
  macOS) — không coi là lỗi.
- Kiểm tra giao diện bằng accessibility tree (`icli ui tree|at|tap`) hoặc công cụ
  màn hình của Apelin. **`icli screen ocr` và `icli screen describe` hỏng** trên máy này.
- Xác nhận daemon đã đúng bản: trong app, so sánh phiên bản với bản vừa cài.

### 4.6 Phát hành (chỉ khi được yêu cầu)
```sh
make set-version VERSION=x.y.z-fork1    # nếu cần tách version với bản chính tắc
gh release create "v<version>-<sha>" <deb> --title "Apelin x.y.z fork1" --notes "..."
```
- Tag của **riêng fork**, không lấy tag của official.
- `release.yml` thấy tag `v...` sẽ tự phát hành.

## 5. Bẫy thường gặp trên máy này

**Push bằng lệnh** (công cụ push của Apelin không với được repo ngoài dự án):
```sh
TOK=$(gh auth token); B64=$(printf "x-access-token:%s" "$TOK" | base64 | tr -d "\n")
git -c "http.extraHeader=Authorization: Basic $B64" push origin main
```
- Mọi lệnh `gh` đều cần `TMPDIR=/tmp`, không thì gh hỏng.
- Shell mặc định là `dash`, không có `/bin/sh` cho git helper của gh → bọc `bash -c`.
- Không có `xcodebuild`/`xcrun`/`cmake`/`ninja` trên máy → CI là con đường build
  Swift duy nhất. Lệnh trong `Makefile` là lệnh macOS, thiếu `xcrun` thì dùng CI.
- Kho repo nằm ngoài root dự án hiện tại → công cụ file/git của Apelin không với
  tới; thao tác qua lệnh `shell_run`.

> **Nhật ký đã chuyển sang git.** Hai mục nhật ký cũ (bản vá và quá trình
> làm việc) đã bỏ khỏi tệp này ngày 09/12/2026: lịch sử commit giữ đủ, và
> việc đang mở nằm ở ghi nhớ `handoff` của dự án. Tệp này chỉ còn luật,
> quy trình, bẫy và trạng thái hiện tại.

## 7. Bài học: mất bản repo trên máy (sự kiện 2026-10-31 06:16)

Sáng 31/10 06:16, folder `Projects/Apelin` cùng ~25 dự án khác và phần lớn file
chat biến mất khỏi máy (không vào thùng rác). Mã nguồn **không mất** vì đã push
lên GitHub. Khôi phục:
```sh
git clone https://github.com/Datkep92/Apelin.git \
  /var/mobile/Documents/wiki.qaq.apelin/Projects/Apelin
git remote add upstream https://github.com/owngoal-dev/Apelin.git
```
Nguồn sao lưu phụ trên máy (bản cũ hơn 30/10 22:51–22:53):
- `/var/mobile/Library/Filza/.Trash/wiki.qaq.apelin/Projects/Apelin`
- `/var/mobile/Library/Filza/.Trash/wiki.qaq.30-thg 10-2026-22-53-45.apelin/Projects/Apelin`
- container iOS cũ `.../Containers/Data/Application/EA842577-.../Documents/wiki.qaq.apelin/`

**Quy tắc rút ra:** commit + push ngay sau mỗi thay đổi; bản `.deb` quan trọng
lưu vào `Downloads`; đừng để repo chỉ tồn tại một nơi.

## 9. Trạng thái hiện tại — đọc mục này là đủ để làm tiếp

> **Đây là mục phải đọc đầu tiên khi vào việc.** Nó nằm ở **cuối** file nên đọc
> được mà không phải đọc cả file dài: `file_grep` với mẫu `^## 9\.` trong
> `CA_NHAN_HOA.md` để biết số dòng, rồi `file_read` từ dòng đó tới hết file.
> **Cập nhật mục này ở mỗi mốc**, cùng lượt với ghi nhớ handoff. Mục nào đã
> đóng thì bỏ hẳn khỏi đây — lịch sử commit giữ đủ;
> mục nào cũ hơn một tuần mà không ai đụng thì rút gọn như vậy.

**2026-12-18 — 0.4.258 đã phát hành: nâng khả năng code.** `file_edit` nhiều khối, kiểm cú pháp sau khi ghi, trình soạn thảo Runestone + hàng phím, build C/ObjC song song + cache debug, `code_citations` outline/definition, `file_grep` context, rút mô tả `reason`. CI `50124726734` xanh ở `9cf76c3e`; tag `v0.4.258`, Release `50132761647` xanh. **Chưa làm:** tải gói đối chiếu `SHA256SUMS`, cài và thử trên máy (phiên chạy trên Windows). **Kế tiếp:** Sếp cài `iphoneos-arm64` và thử trình soạn thảo, kiểm cú pháp, build.

**2026-12-18 — 0.4.258 đã phát hành (tag `v0.4.258` trên `9cf76c3e`, CI xanh cả ba job).** Gồm phân model theo họ, đổi nhanh trong chat, sửa kiểm tra model (`0933b2b7`). 0.4.257 đỏ Host tests vì bước đọc quan hệ mã thiếu module map tree-sitter, sửa ở `9cf76c3e`. **Chưa cài lên máy, chưa thử phần model trên máy.**

**2026-12-17 (tiếp) — C3/P2: bộ đọc quan hệ mã giải được lời gọi thật trên CI; cổng `--require-calls` đã siết.** Sếp: «P2» của kế hoạch Kill. **Đã làm:** `ae699b3` (0.4.250) đọc **cả mô-đun** `ApelinAgent` cùng cờ dựng nên bộ đọc giải được kiểu của tệp anh em; `d16b81f` (0.4.251) nhận thêm **lời gọi khởi tạo kiểu** (`Type.init(label:)`) và nói rõ tệp nào chỉ mới đọc ở mức cú pháp; `dff2488` (0.4.252) **siết cổng**: `--require-calls` trước đếm mọi cạnh `resolved`, kể cả cạnh **khai báo**, nên một bản giải được **0 lời gọi** vẫn qua — nay đếm riêng `lời gọi đã giải` và đòi khác 0 (in thêm `lời gọi đã giải N` để đọc được). **Đo thật trên CI (lượt `50034442334`, xanh cả ba job):** `ký hiệu: RepairPolicy · tệp quét: 27 · tệp đọc: 2 · cạnh: 2 (khai báo 1, lời gọi 1, đã giải 2, lời gọi đã giải 1) · giây: 86,3` — bộ đọc giải được **một lời gọi thật**, và cổng qua đúng với con số ấy; 2 tệp chỉ đọc ở mức cú pháp có dòng riêng nói ra. Trên máy (`swiftc 5.9.2`, không đọc nổi cú pháp mới của `ApprovalGate.swift`) cổng trả về đúng: fixture `doThing` rc 0 (1 lời gọi), `RepairPolicy` rc 1 (0 lời gọi) — đã thử cả hai chiều. Ghi số đo: `Documents/Measurements/C3-edges-2026-12-16.md`; `Scripts/quick-check.sh --full` **12 đạt / 0 lỗi / 1 bỏ**. Tag `v0.4.252` = `dff2488`; workflow **Release `50041669196` xanh**, trang phát hành sửa lại theo `Documents/Releases/0.4.252.md`; tải gói, `sha256sum -c` **OK**, `icli pkg install` → `install ok installed` (201 tệp, `reinstalled` vì máy đã lên 0.4.252 trước đó), `icli app kill/launch`, `icli app info` trả **0.4.252 build 234** (gói lại mang build **234** ≠ 437 trong `Version.xcconfig` — cùng kiểu lệch đã gặp ở 0.4.249), không có báo cáo sập mới của Apelin. Commit tài liệu `a3b3bb5`. **Chưa kiểm:** cạnh `call/import/type` khác (cần resolver); số precision/recall so B0; ngân sách token.

**2026-12-17 — phát hành 0.4.249 và đưa máy lên bản mới nhất; ghi chép vòng kiểm thật (P0).** Sếp: «đưa máy lên bản mới nhất và ghi chép vòng kiểm thật». **Đã làm:** CI của `620b6e4` (0.4.249) lượt `49993848324` **xanh cả ba job**, commit chỉ tài liệu `85e3aba` (ghi chú `Documents/Releases/0.4.249.md`) CI `49995665050` cũng xanh. Tag `v0.4.249` đã trỏ `620b6e4` từ trước; workflow Release `49999171394` **xanh**, sinh `SHA256SUMS` + 27 tệp (gồm `wiki.qaq.apelin_0.4.249_iphoneos-arm64.deb`). Tải gói + `SHA256SUMS` về `/tmp/ap249`, `sha256sum -c` **OK** (`6fc821c1…`); cài bằng `icli pkg install` (root) → `install ok installed`, 201 tệp; `icli app kill/launch`, `icli app info` trả **0.4.249 build 230**, app sống sau hơn 5 giây, `apelin_crash_list` không có báo cáo sập mới của Apelin. **Một lệch cần nhớ:** build trong gói là **230**, không phải 434 như `Configuration/Version.xcconfig` ghi. **Đã sửa thêm:** mô tả trang phát hành `v0.4.249` lúc đầu là mẫu chung (vì tag dựng trước commit ghi chú) → đã `gh release edit --notes-file Documents/Releases/0.4.249.md` để trang phát hành mang đúng ghi chú. **Kiểm được trên máy:** `python3 Scripts/check-code-edges.py doThing Fixtures/CodeEdges/Demo` → `tệp quét 2 · tệp đọc 2 · cạnh 2 (khai báo 1, lời gọi 1, đã giải 2) · 5,9 giây` — bộ đọc quan hệ mã giải được lời gọi thật, đúng điều cổng CI mới bắt buộc. Ghi chép vòng kiểm: `Documents/Measurements/P0-0.4.249-2026-12-17.md` và `C3-edges-2026-12-16.md`. **Chưa kiểm:** chưa cầm tay đi vòng việc thật trên màn hình app (tạo/sửa/hoàn tác tệp, Chẩn đoán, Báo cáo lỗi khớp dSYM, việc sửa 2 tệp có vòng viết–phản biện–kiểm) — công cụ màn hình bị chặn với chính Apelin nên Sếp tự kiểm; bản đang chạy đã là 0.4.249 nên `apelind` chạy mã mới từ lần nạp này.

**2026-12-14 (tiếp 2) — Apelin IDE C3c: nối trích dẫn có dấu nội dung vào câu trả lời của agent.** Sếp: «Tiếp chặng C3… nối công cụ trích dẫn vào câu trả lời của agent». **Đã làm:** công cụ mới **`code_citations`** (`AgentToolName.codeCitations`), **chỉ-đọc**, chạy trên **chính dự án của phiên** (`ToolRunner.root`) — `resolve <symbol>` quét tệp văn bản của dự án, mỗi **dòng** có tên ký hiệu là một trích dẫn kèm `path`, `line`, `text`, `matches` và **`contentHash` = sha256 cả tệp**, băm từ **đúng những byte đã đọc ra dòng ấy** (một lần đọc, một lần băm); `relation` = `declaration` khi có **từ khoá khai báo** đứng ngay trước tên (`evidence: keyword`), ngược lại `reference`, và `confidence` **luôn `low`** — **ứng viên** ảnh hưởng, **không** phải đồ thị gọi đã phân giải. `check` nhận lại các trích dẫn (`{path, content_hash}`) và trả **`current` / `stale` / `gone` / `unknown`** bằng cách **dùng lại đúng `MemorySource.state(inRoot:)` của C3b** (một luật, một chỗ) — sửa tệp ⇒ `stale`, xoá ⇒ `gone`, hash không khớp **không** được nâng thành `current`, đường dẫn ra ngoài dự án ⇒ `unknown`. Nối vào đường công cụ: `ToolRunner.execute`, `ToolCatalog` (mô tả + schema, xếp **`readOnly`** nên đi theo **preset đọc**, không hỏi thẻ), `ChatTranscript` nhãn hiển thị **`Find citations`** (en+vi trong `Localizable.xcstrings`; `translation_gaps` trên máy: **0 khoá thiếu tiếng Việt**). **Không nới gì:** ngưỡng, bài kiểm cũ và **danh sách tám công cụ đọc của trợ lý phụ** (`SubAgent.allowedToolNames`) đều để nguyên — công cụ này thuộc agent chính. **Quét có biên:** bỏ `.git`/`.build`/`.apelin`/`node_modules`/`Pods`/`DerivedData`, chỉ đọc đuôi văn bản (tệp gọi tên thẳng thì đọc bất kể đuôi), tệp có NUL trong 8 KiB đầu **không đọc**, trần 1 MiB/tệp · 20 000 mục khi dạo · 4 000 tệp · 40 trích dẫn mặc định (≤200), cắt thì `truncated` nói ra. **Bất biến giữ:** đọc ngữ cảnh **không** thêm đường ghi nào (không hàm nào mở tệp để ghi); tìm kiếm **không** rời dự án (spelling `../`, đường dẫn tuyệt đối sang dự án khác và `~` đều bị từ chối trước khi đọc). **Ca kiểm mới:** `Packages/ApelinAgent/Tests/ApelinAgentTests/CodeCitationToolTests.swift` (5 ca). **Kiểm được trên máy:** `bash Scripts/quick-check.sh --full` **11 đạt / 0 lỗi / 1 bỏ** (cổng bản dịch cần macOS nên để CI). **Chưa kiểm:** phép đo thật của lát này là `swift test` ở job **Host tests** của CI (máy không có trình biên dịch Swift); chưa có **lượt chat thật** nào của mô hình tự gọi `code_citations` rồi gọi lại `check` sau khi sửa tệp; nhãn `Find citations` chưa nhìn thấy trên màn hình. Chi tiết `Documents/Plan/IDE-C3.md` §2c.

**Cập nhật (cùng ngày) — lượt CI đầu `49209071651` ĐỎ ở job Host tests, đã sửa gốc ở `b69e9ee`.** Hai lỗi **biên dịch** thật của mã mới (cổng "cú pháp Swift" trên máy chỉ *phân tích cú pháp*, không kiểm kiểu, nên không bắt được): (1) `JSONValue` của KWWKAI **không có** `stringValue` (đó là `MCPValue` của `MCPStdio.swift`) — thay bằng so khớp mẫu `case let .string(text)?`; (2) helper `read(_:)` của chính kiểu ấy **che `read(2)`** — đổi tên thành `contents(ofFileAt:)` và gọi thẳng `Darwin.read`. **Cách bắt được nhanh hơn CI (dùng lại lần sau):** máy **có** `swiftc 5.9.2` trong bootstrap — `swiftc -typecheck` tệp mới với các mô-đun giả (`ApelinCore`, `KWWKAI`, `ScopedRoot`) bắt đúng hai lỗi ấy trong ~3 giây, và một **bộ chạy thật** gộp lại một mô-đun, dùng **đúng `CanonicalPath` + `MemorySource` thật của ApelinCore**, `ldid` rồi chạy cho **30/31 ca đạt** (hai dòng FAIL là do bộ chạy gộp một tệp generated vào cùng dự án với ca đầu — khác ca kiểm trong repo, mỗi ca một dự án riêng — không phải lỗi mã): `current`/`stale`/`gone`/`unknown` đúng, `../` · đường dẫn tuyệt đối sang dự án khác · `~` đều bị từ chối, hình dạng JSON đúng thiết kế. **Lưu ý công cụ:** swiftc 5.9.2 **không** đọc được dấu phẩy cuối dòng trong lời gọi hàm (Swift 6.1 mới cho), nên bản sao để kiểm phải bỏ dấu phẩy ấy trước; đây là chỗ dễ hiểu nhầm thành lỗi cú pháp thật.

**Lượt CI thứ hai `49211829807` cũng ĐỎ ở Host tests — lỗi thứ ba, lần này ở tệp ca kiểm (sửa ở `521e987`, tài liệu đi kèm lượt đẩy đó).** Mã chính đã biên dịch được; chỗ hỏng là `CodeCitationToolTests.swift:74`: `'JSONValue' is ambiguous for type lookup` — **`ApelinCore` (ApelinKit) CÓ `JSONValue` riêng** (`Packages/ApelinKit/Sources/ApelinCore/JSON.swift`) và tệp ca kiểm `import ApelinCore` lẫn `import KWWKAI`, nên tên trần `JSONValue` có hai ứng viên. Sửa: nêu rõ `KWWKAI.JSONValue` ở **đúng ba chỗ khai kiểu** (`pinned`, `wrong`, `outside`); các chỗ khác chỉ truyền literal nên kiểu lấy từ tham số, không mơ hồ. **Bài học:** trong **tệp ca kiểm** của `ApelinAgent` thì đừng viết tên trần `JSONValue` (khác trong mã nguồn `Sources/`, nơi chỉ có `KWWKAI`); `Scripts/quick-check.sh` không thấy được lỗi này vì nó không kiểm kiểu, và bộ tự kiểm bằng mô-đun giả trên máy cũng không thấy (ở đó chỉ có một `JSONValue`).

**Lượt CI thứ ba `49213843794` (job `151399569561`) ĐỎ ở Host tests — ca kiểm của chính tôi dựng sai bối cảnh, mã không có lỗ.** Ca «the search never leaves the project it belongs to» báo `an error was expected but none was thrown` ở `CodeCitationToolTests.swift:202`; câu trả lời trong log là `scannedFiles: 0, files: [], citations: []` — tức lời gọi **thành công**, không phải công cụ đọc ra ngoài. **Đo được trên máy (bộ chạy bằng `swiftc 5.9.2`, dựng lại đúng bố cục `<home>/Projects/Hello` cho cả hai thư mục):** `TemporaryHome()` cho **mọi** dự án cùng tên «Hello», nên `"../Hello"` tính từ dự án này **quay lại chính nó** — resolve ra trong dự án và tìm thấy trích dẫn (đúng như đã đo). Còn những đường thật sự ra ngoài thì **đều bị từ chối**: `".."`, `"../Projects"`, đường dẫn tuyệt đối sang dự án khác, và `"~"`. **Sửa ca kiểm (không nới mã, không bỏ ca):** đặt tên hai thư mục khác nhau (`Here` / `Away`), thay `../Hello` bằng `..` và `../Projects` (thư mục có thật ở trên dự án), và **thêm đối chứng dương** — một thư mục **trong** dự án (`Sources`) phải được đọc và trả về khai báo — để chứng minh chỗ bị từ chối là **ranh giới dự án**, không phải công cụ từ chối mọi đường dẫn. Lý do hai thư mục không được trùng tên đã ghi ngay trong ca kiểm.

**Lượt CI `49216255576` cho `264651e`: XANH CẢ BA JOB** (Host tests — 580 ca, 89 bộ, không vấn đề — Parallel static checks, Build and verify Debian packages). Tag **`v0.4.192`** gắn cho `264651e`; **Release `49219446512` xanh**; tải 25 tệp về, `sha256sum -c` **25/25 OK** (gồm `wiki.qaq.apelin_0.4.192_iphoneos-arm64.deb`, gói rootless); **đã cài** bằng `icli pkg install` (root) — `result: upgraded` từ 0.4.191, 201 tệp, `status: install ok installed`, không thiếu phụ thuộc — rồi `icli app kill/launch`: app mở lại, `icli app info` trả `version 0.4.192`. **C3c xong.** Còn lại như dưới: chưa có lượt chat thật nào của mô hình tự gọi `code_citations` rồi gọi lại `check`, và nhãn `Find citations` chưa nhìn thấy trên màn hình.

**2026-12-14 (tiếp) — Apelin IDE C3b: ghi nhớ dài hạn có nguồn và dấu vân tay; phát hành 0.4.191.** Sếp: «Tiếp chặng C3… chọn lát nhỏ tiếp theo». Chọn lát **2** trong ba gợi ý (bộ nhớ có nguồn) vì **đo được ngay trong CI** (`swift test` ở job Host tests), không cần một lượt chat thật; máy này **không có** trình biên dịch Swift nên SwiftPM chỉ chạy được ở runner macOS. **Đã làm:** `MemorySource` + `MemoryRecord.sources` (tuỳ chọn ⇒ `memories.json` bản cũ vẫn đọc, tệp mới vẫn đọc được bởi bản cũ) trong `Packages/ApelinKit/Sources/ApelinCore/MemoryStore.swift`; `MemorySource.state(inRoot:)` trả **`current` / `stale` / `gone` / `unpinned` / `unknown`** — quyết định chỉ bằng hash nội dung cả tệp, `unknown` cho tệp không đọc được/quá 4 MiB/đường dẫn ra ngoài dự án kể cả qua liên kết, và **không bao giờ** nâng thành "còn đúng"; `MemoryStore.validate(_ sources:)` chặn đường dẫn tuyệt đối, `~`, `.`/`..`, NUL, hash sai dạng, trùng đường dẫn, quá 8 nguồn; `MemoryTools.pinnedSources` ghim **lúc lưu** qua `ScopedRoot.resolveExisting` và lưu đường dẫn tương đối đã canonical hoá (`sources` vắng khi cập nhật ⇒ giữ nguyên, rỗng ⇒ bỏ hết, cuộc gọi sang dự án khác theo id ⇒ từ chối ghim); `apelin_memory_list` trả kèm `state` từng nguồn (`MemoryView`), schema + mô tả công cụ và một câu trong prompt bộ nhớ đã thêm. **Chỉ đọc:** không thêm đường ghi tệp mã nào. **Kiểm được trên máy:** `bash Scripts/quick-check.sh --full` **11 đạt / 0 lỗi / 1 bỏ**; `python3 Scripts/check-parallel.py` **10 đạt / 0 lỗi / 4 bỏ**. Tăng **0.4.191/build 375** + `Documents/Releases/0.4.191.md`; kế hoạch `Documents/Plan/IDE-C3.md` §2b. **Đang chờ:** CI lượt mới xanh ba job, gồm hai tệp kiểm mới (ApelinCoreTests/MemorySourceTests.swift 4 ca; ca mới trong ApelinAgentTests/MemoryTests.swift) — **đây là phép đo thật của lát này**; xanh rồi mới gắn tag `v0.4.191` để `release.yml` phát hành hai gói + `SHA256SUMS` và cài lên máy. **Chưa kiểm:** chưa thấy trên màn hình (Cài đặt ▸ Ghi nhớ chưa hiện trạng thái nguồn), chưa có lượt chat thật nào của mô hình tự truyền `sources`. **Còn lại của C3:** cạnh `call/import/type` (cần resolver), ngân sách token + đo precision/recall so B0, nối trích dẫn vào luồng trả lời của agent, dựng fixture B01/B07 rồi mới có số (B0 vẫn ghi B01/B07 `blocked`).

**2026-12-14 — Apelin IDE: ghép C4 (bộ kiểm độc lập) + làm C3a (lớp trích dẫn có neo revision); phát hành 0.4.190.** Sếp: «Tiếp kế hoạch» — (1) ghép nhánh bộ kiểm C4 máy tính viết, (2) làm lát cắt đầu của C3. **(1) C4:** ghép nhánh `pc/c4-harness` (5 tệp **mới**: `Documents/Plan/IDE-C4-harness.md`, `Scripts/ide-c4-harness.py`, `Tests/IDEC4/{RecoverySafetyOracle,DiagnosticsSafetyOracle}.swift`, `cases.json`). Rà lại từng tệp và sửa **một lỗi thật** của bản nháp: `cases.json` ghi tên gói `ApelinkAgent`/`ApelinkKit`/`ApelinkProtocol` (thừa chữ “k”) ở `compile.sources`/`writer_scope`/`model_slice.file` nên bộ đo đọc nguồn không thấy tệp — sửa về `ApelinAgent`/`ApelinKit`/`ApelinProtocol`. Chạy thật trên máy: `--mode plan` in đủ 15 mã ca + 3 ca runtime, dấu vân tay oracle khớp; `--mode dev` **kết luận green, `cases: pass 15`, `mutation: red-as-required 15`** (biên dịch **nguồn thật** `FileBackups.swift`/`DiagnosticItem.swift`/`FrameSource.swift` + lát `Project.swift`, ký `ldid`); `--mode final`/`--with-model` **bị từ chối đúng thiết kế** (chưa có holdout, `tokens`/`cost` còn null). Ba ca màn hình còn `runtime-pending`. Đã cập nhật §10 của `IDE-C4-harness.md` bằng kết quả thật. **(2) C3a:** viết `Scripts/ide-code-query.py` — lớp **chỉ-đọc** bọc `Scripts/code-index.py`: `resolve <ký-hiệu>` sinh node/edge/citation có `schema_version`=1 + `revision.content_hash` (sha256 cả tệp; cạnh `contains` từ parser thật, cạnh `textual-reference` từ regex luôn nhãn `confidence: low`), `stale <artifact>` trả `current/stale/gone/unknown` và thoát 1 khi không còn `current`. **Bằng chứng:** `--self-test` **14/14** (trùng tên lồng giữ tách scope, tệp generated gắn cờ, sửa⇒stale, xoá⇒gone, hash sai bị từ chối, đối chứng current); `resolve FrameSource --exact` trên **mã thật**: 3 khai báo / 36 cạnh / 36 trích dẫn đều `current`. Cạnh `call/import/type` **chưa có** (chưa resolver, không bịa). Kế hoạch đã kiểm: `Documents/Plan/IDE-C3.md` (thay bản nháp `IDE-C3-nhap-tu-may-tinh.md`). **Kiểm được:** `bash Scripts/quick-check.sh --full` **11 đạt / 0 lỗi / 1 bỏ**; tăng **0.4.190/build 374** + `Documents/Releases/0.4.190.md`; push `a57efe9..ccb26c3` lên `Datkep92/Apelin-2.0`. **Đang chờ:** CI lượt `49190794074` xanh ba job rồi mới gắn tag `v0.4.190` để `release.yml` phát hành hai gói + `SHA256SUMS` và cài lên máy. **Còn lại của C3:** cạnh `call/import/type` (cần resolver), bộ nhớ có nguồn K31 (provenance + deletion/conflict trên `MemoryStore`), ngân sách token + đo precision/recall so B0, nối trích dẫn vào luồng trả lời của agent, dựng fixture B01/B07 rồi mới có số (B0 vẫn ghi B01/B07 `blocked`). Chi tiết §9 và handoff.

**2026-12-13 (tối) — Apelin IDE C2a: editor một tệp (I20) — mã xong, CI xanh, đã cài 0.4.184; kiểm hành vi lúc chạy đã làm, một lỗi khôi phục bản sao đã sửa gốc.** Sếp: làm lát cắt C2a theo lộ trình §7. **Đã làm:** nới `ProtectedEditPolicy` cho tệp trong `~/Documents/wiki.qaq.apelin/Projects/` (từ chối `.git`, giữ nguyên mọi từ chối cũ: symlink, hard-link, bit thực thi, Mach-O, quá 8 MiB), editor trong `FileViewerViewController` dùng đúng đường sửa an toàn của C1 (`protectedEditOpen`→`protectedEditCommit`: sao lưu trước, thay nguyên tử giữ chủ/mode, kiểm version → xung đột, một grant một lần lưu), mô hình thuần `FileEditorModel` (draft + revision, diff hợp nhất thật, đếm +a −b, tới dòng/vị trí), menu Diff/Tới dòng/Về vị trí trước/Bỏ thay đổi/Khôi phục bản sao, khoá dịch en+vi. **Bằng chứng:** mô hình biên dịch bằng swiftc và **chạy thật trên máy 18/18** (`Attachments/IDE-C2a/model-check`); `bash Scripts/quick-check.sh --full` **11 đạt / 0 lỗi / 1 bỏ**; **CI lượt `49111820868` tại `34d4e56` xanh cả ba job** (Host tests 25m9s, Parallel static checks 28s, Build and verify Debian packages 21m33s). Gói `wiki.qaq.apelin_0.4.184_iphoneos-arm64.deb` SHA256 `42637723…` khớp `SHA256SUMS`, **đã cài** bằng `icli pkg install` (root, `scripts_not_run` postinst/postrm/prerm) và `icli app` mở lại **0.4.184**. **Đã kiểm hành vi lúc chạy (13/12 tối; máy đã mở khoá và `apelind` đã chạy bản mới).** Vật thử: tệp nháp `Attachments/IDE-C2a/C2a-check.txt` của chính dự án này (dự án Kill cũng có sẵn `Attachments/c1d-check.txt`). **Đạt:** mở tệp ở chế độ **sửa được** (tiêu đề `•` + nút Lưu), gõ chữ đổi được nội dung; **Khác biệt** hiện đúng một hunk `@@ -3,3 +3,4 @@` với đúng dòng `+` đã thêm; **Lưu** ghi được (đọc lại đĩa thấy nội dung mới) và sinh **một bản sao** 129 B trong sổ nền `~/Documents/wiki.qaq.apelin/backups/`; **dựng xung đột** (sửa tệp từ ngoài bằng công cụ tệp rồi bấm Lưu) → hộp «Tệp đã đổi trên đĩa» với *Tiếp tục sửa* / *Tải lại từ đĩa*, và **đĩa giữ nguyên nội dung vừa sửa ở ngoài**; **Bỏ thay đổi** trả về đúng bản trên đĩa và **không ghi**; **Tới dòng** đưa con trỏ tới dòng 4 rồi **Về vị trí trước** trả về dòng 1; tệp PNG mở **chỉ xem** kèm lý do «Tệp này không phải văn bản…», tệp 9 MiB mở **chỉ xem** kèm lý do «too large to edit here». **Một lỗi thật đã sửa gốc:** *Khôi phục bản sao* luôn báo «Không khôi phục được» — `applyBackup` dựng đường dẫn bằng `NSHomeDirectory()`, mà app được cấp **data container** nên hàm ấy trả về đường trong `Containers/Data/Application/<uuid>` chứ không phải home của mobile; sửa thành `DataFolder.app.backups` (đúng như phần còn lại của app vốn băng qua container). Commit `fdb33b5` trên `main`; `bash Scripts/quick-check.sh --full` **11 đạt / 0 lỗi / 1 bỏ**; **CI lượt `49121536753`** cho `fdb33b5`. Chi tiết `Documents/Plan/IDE-C2a.md`; lộ trình §14 đã cập nhật.

**2026-12-13 (tiếp) — Apelin IDE C1d/C1e: hai lỗ còn lại của sổ bản sao đã đóng, prune hết bị chặn; CI xanh cả ba job, đã cài và kiểm lúc chạy.** Sếp: «Hotstets lỗi đỏ rồi / Kiểm và fix». **RED đo trước khi sửa:** `Scripts/ide-integration.py` + oracle `Tests/IDEBaseline/IntegrationOracle.swift` cho **39/45** — đỏ đúng hai ca `linked-ancestor-of-the-store-is-refused` (symlink ở cấp trên thư mục bản sao) và `concurrent-saves-keep-every-entry` (chỉ mục đọc–sửa–ghi không khoá). **Bản sửa** (`Packages/ApelinAgent/Sources/ApelinAgent/Tools/FileBackups.swift`): `Folder` mở **từng cấp** từ một **mốc neo** bằng `O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC` (tạo bằng `mkdirat`), nên symlink đứng ở *bất kỳ* cấp nào dưới mốc neo đều bị từ chối chứ không chỉ cấp cuối; phần đọc–sửa–ghi chỉ mục nằm dưới **một khoá `flock(LOCK_EX)`**. **CI đỏ của lượt trước** `49076650547` tại `236d87f` (C1d, chỉ chặn cấp cuối) — job Host tests, đúng một bài hỏng: «the folder keeps the newest limit copies across every file» (`FileBackupTests.swift:68`) — **gốc:** `Folder.entries()` `dup()` descriptor rồi `fdopendir`; bản dup **dùng chung offset** với thư mục, mà `save` liệt kê thư mục **hai lần** (`copies(of:in:)` rồi prune), nên lần hai bắt đầu ở EOF, trả rỗng, và prune thoát sớm ở `guard kept.count > limit` — tức **trim ngừng chạy**. Sửa: `lseek(duplicate, 0, SEEK_SET)` trước `fdopendir`. **Nghiệm:** oracle **45/45** (ba vòng: `c1d-green2`, `c1e-after` cùng oracle); probe prune riêng `Attachments/IDE-B0/c1e-prune-1797144820/run.sh` → `saved=65`, `kept=60 limit=60`; `bash Scripts/quick-check.sh --full` **11 đạt / 0 lỗi / 1 bỏ qua** (hai lần, trước và sau khi tăng bản). **CI lượt `49079798844` tại `cee630e` (0.4.183/367) xanh cả ba job:** Host tests, Parallel static checks, Build and verify Debian packages (đã đọc tận nơi). **Đã cài 0.4.183 lúc 17:19 cùng ngày** (dịch vụ nền chạy lại theo), nên **hành vi lúc chạy đã kiểm thật**: sửa rồi khôi phục chính `Documents/Plan/IDE-C1d.md` qua app — ghi sinh bản sao mới, khôi phục trả về đúng bản trước (sha `5343ca99`), và sổ bản sao vẫn dừng ở **60 mục mới nhất** sau ba lần ghi (61 tệp kể cả chỉ mục) — tức chỗ trim từng ngừng chạy nay chạy. Chưa tag/phát hành; `PublicationRaceTests`/`BackupSafetyTests` chạy ở CI chứ máy không dựng được (SwiftPM 5.9.2 < tools 6.1). **Còn mở của full C1:** kẻ ghi ghi đè vào tệp mới *sau* lần đổi tên (revision mới, không mất nhưng không có thứ tự); backup-dir symlink chéo dự án; index/prune đồng thời; hết đĩa/ngắt giữa hai lần đổi tên; live B0/holdout. (runtime app nay đã kiểm, xem trên.)

**2026-12-13 (tiếp) — Apelin IDE C1c: công bố có điều kiện đã xong và CI xanh; chưa cài.** Sếp: «Hotstets lỗi đỏ rồi / Kiểm và fix». **Gốc ca đỏ:** fixture chèn kẻ ghi ở `FixtureBarrier.beforePublish` (Oracle.swift:28) — đúng giữa ghi-tệp-tạm và công-bố-tên, tức *sau* khi đọc, *sau* `requireUnchanged`, *sau* khi giữ bản sao, nên mọi khoá/hash đặt trước đều bị lách; gốc thật là `rename(2)` vô điều kiện ở cuối `commit` — byte của kẻ khác bị xoá mà vẫn báo thành công. **Bản sửa:** `WriteTarget.commit(_:replacing:)` (`Packages/ApelinAgent/Sources/ApelinAgent/Paths/ScopedRoot.swift`) đổi tên bằng `renameatx_np(..., RENAME_SWAP)`, đọc lại tệp bị đẩy sang tệp tạm rồi so từng byte; lệch thì đổi lại lần hai và ném `PathPolicyError.conflict` — không khoá, không hash phụ. Đã nối vào `file_write`, `file_patch`, `file_revert`, `restoreChanges`, `project_environment_set` (`grep 'exclusive: false'` trong `Sources` = 0). **Ba lượt CI trên `main`:** `49065186162` tại `c352847` (0.4.180/364) **đỏ Host tests** — hai ca tạo tệp, vì nhánh tạo mới viết ngược `link(2)` (`guard linked != 0 else { throw }` ném khi THÀNH CÔNG), sửa ở `9db9c5c`; `49068392555` tại `9db9c5c` (0.4.181/365) **đỏ Host tests** — không biên dịch được (`cannot find 'tools' in scope`, PublicationRaceTests.swift:65,68), sửa ở `7c7318d` (0.4.182/366); `49069337221` tại `7c7318d` **xanh cả ba job** (Host tests, Parallel static checks, Build and verify Debian packages). **Nghiệm trên máy:** oracle tích hợp `Scripts/ide-integration.py --label c1c2-oracle-create --c1c` theo đúng đường mã ghi thật — **33/33 ca đạt, không ca nào hỏng** (trước bản sửa hai ca tạo tệp đỏ; vòng oracle cũ 18/21→21/21), `quick-check --full` 11 đạt/0 lỗi/1 bỏ. Ca oracle cho đúng chỗ lỗi bị nuốt — tên vắng lúc giải, có byte của kẻ khác lúc công bố — đã ghi vào `Tests/IDEBaseline/IntegrationOracle.swift` ở commit `1a84c72`, **chưa đẩy** (chỉ là bài kiểm, để đi kèm lần đẩy mã sau, khỏi đốt số phiên bản). **Chưa kiểm:** chưa cài gói (máy vẫn 0.4.176), chưa tag/phát hành, nên **chưa kiểm lúc chạy trong app**; `PublicationRaceTests` chạy ở CI chứ không dựng được trên máy (SwiftPM 5.9.2 < tools 6.1). **Còn mở của full C1:** kẻ ghi ghi đè vào tệp mới *sau* lần đổi tên (append/in-place — là revision mới, không mất nhưng không có thứ tự); backup-dir symlink chéo dự án; index/prune đồng thời; hết đĩa/ngắt giữa hai lần đổi tên; live B0/holdout; runtime app.

**2026-12-13 — Apelin IDE: C0 đo một phần, C1a có mã/kiểm native, full C1 chưa đạt.** Lộ trình `Documents/APELIN_IDE_ROADMAP.md`; sổ 12 oracle/một writer ở `Documents/Research/IDE-B0.md`, dữ liệu thô đã lọc `IDE-B0-results.json`. Bắt lỗi thật bằng file tools và FileBackups native: manifest hỏng bị reset, copy hỏng được đọc, hoàn tác nhận copy của tệp khác. Đã vá backup fail-closed, hash/provenance và patch một snapshot; native baseline từ3/9→9/9, safety21/21; Swift parse xanh; quick-check11/0/1 skip. Thêm8 package tests, chuẩn bị CI0.4.178/build362. **Chưa đạt:** 0/12 task full pass, C0 live/holdout chưa đo; CAS check→rename/concurrent index còn blocked; C1a 13e2069 CI 49053823118 xanh 3/3, chưa cài. C1b: hoàn tác nhận `expected_sha256` của tệp đích, kiểm **trước** khi giữ bản sao (huỷ thì tệp và sổ bản sao không đổi) — probe tích hợp cùng oracle 15/21→18/21 (ca hoàn tác với hash cũ 0/3→3/3, chỉ còn competing-writer hỏng), quick-check 11/0/1; CI 49058898278 **xanh cả ba job** tại f1d5912, 816 test/125 suite không lỗi, artifact tải về đối chiếu `SHA256SUMS` khớp toàn bộ, gói `wiki.qaq.apelin_0.4.179_iphoneos-arm64.deb` SHA256 `66e2ce12…`, có dSYM; **chưa cài**, chưa kiểm lúc chạy. Dedicated installer chưa nhận artifact CI, không dùng shell/icli thay thế. Không restart dịch vụ; handoff Gửi ngay dưới đây giữ nguyên.

**2026-12-12 (tiếp) — “Gửi ngay” chuyển từ thanh nút sang chính tin đang chờ, và rút được MỘT tin khỏi hàng đợi (0.4.176, đẩy cùng lượt này).** Sếp: nút máy bay cạnh nút Dừng ở 0.4.175 «không nhận ra, không muốn để ở đó»; thiết kế chốt: hàng đợi hiện có giữ nguyên (tin gửi trong lúc chạy thì lượt đang chạy lấy ở bước kế), còn việc “khác việc thì tách phiên” do Sếp bấm — **nút nhỏ CÓ CHỮ “Gửi ngay” nằm ngay dưới bong bóng tin mờ đang chờ** (`ChatMessage.isQueued`), bấm là tin đó rời hàng đợi của lượt đang chạy, sang một chat mới cùng dự án chạy ngay, lượt cũ không bị cắt. **Đã làm:** (1) lõi — `AgentSession.withdrawQueued(id:)` rút đúng một tin, ghi `queuedMessagesDropped(ids: [id])` cho giao diện bỏ đúng dòng, trả lại `told`/`restartUntold` như đường bỏ cả hàng đợi, và **dựng lại hàng đợi steer của kwwk** (`clearSteeringQueue` + `steer` lại các tin còn chờ, giữ nguyên `UserMessage` cả ảnh) vì kwwk giữ mọi tin đang chờ trong hàng steer — rút khỏi sổ sách mà không rút ở đó thì lượt vẫn đọc; trả `false` khi lượt đã lấy tin mất. (2) đường tin — operation `agentWithdraw` (AppOperation + `AgentWithdrawRequest`/`AgentWithdrawResponse(withdrawn:)` + `ApelinService.agentWithdraw` + `AgentHandler` chuyển tiếp + `AgentWorker` phục vụ, đúng kiểu `agentAbort`; chỉ app gọi, agent không có trong `CallerPolicy.agentOperations`). (3) app — `ChatRuntime.withdrawQueued`/`sessionID(of:)`; `ChatController.sendNowInNewChat` **gửi sang chat mới TRƯỚC, gửi xong mới rút** (gửi lỗi thì chữ vẫn ở hàng đợi), rồi thông báo có nút **Mở** (`apelin://conversation/<id>`); rút không được thì báo một dòng “lượt đã nhận tin này rồi”. (4) gỡ sạch nút khỏi `ComposerModelBar` (khai báo, layout, `onSendNow`, `setSendNow`, nhánh trong `refreshRuntime`). Khoá dịch mới en+vi: “Sent to the New Chat Too”, “This turn had already taken the message, so it stays here as well.” (`Send Now`, `Send Now in a New Chat` đã có sẵn từ 0.4.175). Dấu `FORK-PERSONALISATION: gửi ngay trên tin đang chờ (owner, 12/12/2026)` + test mới `one queued message withdrawn is never read, and the one behind it still is`. **Kiểm được:** `Scripts/quick-check.sh --full` **11 đạt / 0 lỗi / 1 bỏ qua** (hai lần); commit `1fb260c` (lõi + đường tin + test), `35ec472` (giao diện + khoá dịch + **0.4.176/build 360**). **Chưa kiểm:** CI và việc cài lên máy của chính bản này — ghi ở ghi nhớ `handoff`; chưa bấm thử nút trên máy (cần một lượt chat đang chạy thật để có tin đang chờ), chưa xác nhận được bố cục nút và việc hàng co lại đúng khi lượt lấy tin. **Cập nhật 13/12:** 0.4.176 đã cài lên máy và CI lượt `48975382842` xanh cả ba job; nhưng **vẫn chưa bấm thử nút**, và tiến trình nền `apelind-session` còn chạy mã 0.4.175 nên lệnh rút tin (`agentWithdraw`) sẽ bị daemon cũ từ chối **cho tới khi khởi động lại máy** (Sếp dặn không restart `apelind`) — nút chỉ chạy thật sau một lần khởi động lại.

**2026-12-12 — nút “Gửi ngay” mở phiên con, đã phát hành 0.4.175 và đã cài (chưa bấm thử).** Sếp: «Chat đang chạy thì có nút Gửi ngay, bấm là nội dung đang gõ sang một phiên con chạy song song, phiên chính không bị cắt.» **Đã làm:** khi phiên đang chạy một lượt, cạnh nút Dừng có nút **Gửi ngay** (`ComposerModelBar`); bấm thì app tạo một trò chuyện mới cùng dự án, ghi nó là con của phiên này (`ChatRuntime.sendNow` → `summary.parentID`, nên thanh bên tự lồng), gửi nguyên văn nội dung + tệp đính kèm sang đó, xoá trắng ô gõ ở phiên chính và hiện thông báo kèm dòng đầu nội dung đã gửi; lượt của phiên chính không bị dừng. Đường tin `AgentOpenedFrom` mang “mở từ phiên nào” xuống host: `AgentHandler` ghi phả hệ (`AgentSessionLineage`, độ sâu = cha + 1) và mỗi lượt của phiên con nhận dòng lời dẫn trong `<system-state>` (thì quá khứ, kèm link `apelin://conversation/<id>`, dặn để yên tệp phiên kia đang sửa và báo lại bằng tin nhắn). Khoá dịch en+vi; dấu `FORK-PERSONALISATION: gửi ngay mở phiên con` ở mọi tệp đụng tới. **Kiểm được:** `Scripts/quick-check.sh --full` **11 đạt / 0 lỗi / 1 bỏ qua** (ba lần); commit `aff5d7b` (đường tin + lời dẫn + test), `921f219` (nút + luồng gửi), `00735a0` (sửa test — CI đỏ vì `@Test` vừa có tên hiển thị vừa có tên hàm trong dấu huyền, swift-testing mới từ chối), `2c3ed58` (tăng **0.4.175/build 359** + `Documents/Releases/0.4.175.md`). Lượt CI đầu `48923404963` **đỏ ở job Host tests** (lỗi biên dịch test), lượt CI sau `48925173049` cho `2c3ed58` **xanh cả ba job**; tag `v0.4.175`, lượt **Release `48927620622` xanh**; tải `wiki.qaq.apelin_0.4.175_iphoneos-arm64.deb` khớp `SHA256SUMS` (`122f23e2…`), **đã cài** bằng `icli pkg install` (root) nâng 0.4.173 → 0.4.175 (postinst/postrm/prerm để nguyên, `apelind` không khởi động lại), rồi `icli app kill`/`app launch wiki.qaq.apelin` — app mở lại, là app đang ở trước. **Nhìn thấy trên màn hình (ảnh chụp lúc 10:58):** trong một chat đang chạy lượt, dãy dưới cùng có **nút máy bay màu xanh nằm ngay trước nút Dừng đỏ**, đúng chỗ đã xếp, dãy không bị tràn — nhưng công cụ đọc cây màn hình trả `unavailable: the foreground app did not settle within 3 s` ba lần (nên chưa xác nhận được nhãn đọc cho VoiceOver). **Chưa thử:** chưa bấm nút lần nào (chưa biết phiên con có thực sự chạy song song, thông báo có hiện đúng); và **dòng lời dẫn trong phiên con sẽ chưa có cho tới khi khởi động lại máy**, vì `apelind-session` đang chạy mã cũ từ 11/12 18:23 (thay nhị phân trên đĩa không làm tiến trình nền chạy lại). Bước tiếp: Sếp khởi động lại máy rồi bấm thử, hoặc bảo tôi bấm thử trong một chat (sẽ tạo một phiên con thật).

**2026-12-10 (tiếp) — app chỉ còn Anh + Việt (code xong, chưa đẩy, chưa build).** Sếp: «Chỉ Anh - Việt» và «sau này cũng chỉ biên dịch 2 ngôn ngữ này thôi». **Đã làm:** rút 11 thứ tiếng (Ả Rập, Đức, Tây Ban Nha, Pháp, Ý, Nhật, Hàn, Bồ Đào Nha-Brazil, Nga, Trung giản thể và phồn thể) khỏi **cả hai** kho chữ — kho app 2.722.022 → 441.542 byte, kho widget 56.898 → 6.717 byte; 1304 câu (app) và 29 câu (widget) giữ nguyên, mỗi câu chỉ còn `en` + `vi`; xoá 11 thư mục `Apelin/Resources/<tiếng>.lproj` (còn `en.lproj`, `vi.lproj`); `knownRegions` còn `en, Base, vi`; cổng `Scripts/check-translations.py` nay chỉ đòi bản tiếng Việt; sửa tài liệu theo bảng “một thứ một chỗ” (`DECISIONS.md` §Strings, `AGENTS.md`, `Guides/13-where-to-change.md`, README của bộ công cụ `translation_gaps`). **Kiểm được:** `Scripts/quick-check.sh --full` **11 đạt / 0 lỗi / 1 bỏ qua** (chạy sau khi sửa cả `project.pbxproj`); tự kiểm tương đương cổng bản dịch trên máy — 0 câu thiếu tiếng Việt ở cả hai kho, hai kho chỉ còn `en`+`vi`, 7 khoá `InfoPlist.strings` của Anh và Việt khớp nhau; JSON hai kho chữ đọc lại khớp đúng bản đã lọc nên nội dung Anh + Việt của từng câu không đổi. **Chưa kiểm:** **chưa build** (máy không có `xcodebuild`, việc dựng thuộc CI) nên chưa chứng minh gói chạy đúng; trên máy đặt ngôn ngữ khác (Nhật, Ả Rập…) giao diện nay sẽ lùi về **tiếng Anh**; bộ chữ của trình soạn code (thư viện ngoài) không đụng tới. **Bước tiếp:** đẩy CI kèm tăng bản + ghi chú phát hành khi Sếp cho phép; lưu ý lỗi đã gây ra và tự sửa trong lượt: lần lọc đầu cắt nhầm dấu đóng khối ngôn ngữ, phải khôi phục từ bản đã commit (`4c34360`) rồi lọc lại.

**2026-12-10 — công cụ `todo_update` (danh sách việc còn lại) đã phát hành 0.4.170 và đã cài; chưa thử sống.** Sếp: «Khi làm xong tính năng gì đó mà còn việc dở thì ghi lại để lượt sau không quên.» Đã thêm công cụ `todo_update`: mô hình ghi danh sách việc còn phải làm ngoài lượt đang chạy, đánh dấu từng mục đã xong; danh sách lưu cùng hội thoại (`.json` trong thư mục phiên, cạnh kế hoạch) nên còn nguyên sau khi tóm tắt, đổi mô hình hay mở lại chat, và được đưa vào phần trạng thái của mỗi lượt. Tối đa 60 mục, mỗi mục 200 ký tự; gửi `replace: false` chỉ để đánh dấu xong, gửi rỗng là xoá. **Kiểm được:** `Scripts/quick-check.sh --full` **11 đạt / 0 lỗi / 1 bỏ qua**; CI `48385425807` cho commit `5d140d3` **xanh cả ba job** (Host tests có 3 bài mới của `todo_update`; Build chạy cả cổng bản dịch — khoá nhãn hiển thị «Update the to-do list» đủ 13 ngôn ngữ), tag `v0.4.170`, lượt **Release `48393166761` xanh**, tải `wiki.qaq.apelin_0.4.170_iphoneos-arm64.deb` khớp `SHA256SUMS` (`ad7d327d…`), **đã cài** bằng `icli pkg install` (root) nâng 0.4.166 → 0.4.170 (277 tệp, `scripts_not_run` postinst/postrm/prerm). **Chưa kiểm chứng:** chưa có lượt chat nào gọi `todo_update` trên máy, vì `apelind` đang chạy vẫn là mã 0.4.166 (thay nhị phân không khởi động lại tiến trình nền) — phải **khởi động lại máy** rồi mở một chat mới nhờ agent ghi danh sách việc để thấy nó chạy; `icli app kill`/`app launch` trả `device_locked` nên app cũng chưa mở lại được. Vẫn giữ số **0.4.170** cho các bản sửa của chính bản này thay vì tăng số, vì 0.4.170 chưa từng được phát hành trước đó.

**2026-12-08 (tiếp) — chuyển khoá khi lỗi nay quay đúng một vòng đủ mọi khoá, theo thứ tự (đã kiểm thật trên máy, đã đẩy, phát hành 0.4.154 và đã cài).** Sếp: «Ví dụ tôi có 20 khoá sẽ cần quay vòng đúng 20 khoá thay vì nhảy lộn xộn và cần quay đủ. Khi hết 1 vòng lại lặp lại.» **Hai gốc, đọc từ mã:** danh sách dự phòng **bỏ khoá đang cầm** ra nên vòng chỉ có 19/20 và chỗ duy nhất nó không bao giờ quay lại được là khoá vừa lỗi; và lượt tự động dừng ở con số cố định **3** bất kể danh sách dài bao nhiêu. Nay khoá đang cầm được đặt lên **đầu** danh sách của vòng, nên một vòng là **mọi khoá đúng một lần theo thứ tự**, khoá vừa lỗi về **cuối** vòng; ngân sách lượt tự động lấy theo **độ dài danh sách ấy**, nên 20 khoá thì thử đủ 20 rồi dừng, nút **Thử lại** của Sếp mới mở vòng sau — và vòng sau lại đủ 20 khoá ấy theo đúng thứ tự. **Kiểm được:** `Scripts/quick-check.sh --full` **11 đạt / 0 lỗi / 1 bỏ qua**; **hai bài kiểm chạy thật trên máy** (máy không có `xcrun` nên tự dựng `ApelinCore`/`ApelinProtocol` bằng `swiftc 5.9.2` của bootstrap rồi liên kết): `checkModelCandidates`+`checkModelKeys` → «ok: vong khoa», `Tests/RateLimitRetry` → «ok: what the retry answers», cả hai mã thoát 0. Commit `301cf16` (mã) — tài liệu này đi sau. **Chưa kiểm chứng:** chưa thấy trên màn hình (máy không dựng được app, công cụ màn hình bị host chặn với chính Apelin) và **chưa gọi endpoint thật** để xem 20 khoá tự quay vòng trong một phiên chat thật. **Đã đẩy và phát hành (lượt «Ci đi»):** tăng bản **0.4.154/build 338** (`965c7753`), ghi chú `Documents/Releases/0.4.154.md`, CI `47988900236` **xanh cả ba job**, tag `v0.4.154` = `965c7753`, lượt **Release `47992462352` xanh**, tải gói rootless về `/var/mobile/tmp/apelin-0.4.154`, khớp `SHA256SUMS` (`594538d7…`), **đã cài** bằng `icli pkg install` (root) nâng 0.4.153 → 0.4.154 (277 tệp, `scripts_not_run` postinst/postrm/prerm). **Chưa mở lại được app** vì máy đang khoá — `icli app kill`/`app launch`/`app info` đều trả `device_locked`, đã đánh thức màn hình nhưng máy có mật khẩu nên vẫn ở màn khoá; chờ Sếp mở khoá. Chi tiết bảng 6.1 dòng 157.

**2026-12-08 (tiếp) — ba dịch vụ thêm bằng một chạm trong Settings ▸ Model Providers (code xong, đã commit, chưa đẩy, chưa phát hành).** Sếp: «Cả 3» — chọn cả Groq, Mistral, Kilo. **Đã làm:** nút `+` nay mở đầu bằng ba mục ấy, chạm một mục là cấu hình có sẵn địa chỉ, trang chi tiết mở ra chỉ hỏi khoá API (trước đây phải tự tra địa chỉ rồi gõ hai ô tên + Base URL). Mỗi mục chỉ là **cấu hình OpenAI-compatible** app đã có (`Apelin/Interface/Settings/Accounts/ProviderPresets.swift`), nên không thêm ca nào trong `AgentProvider`, không icon, không đường đăng nhập riêng; địa chỉ chuẩn hoá qua `AgentEndpoint.canonical` nên hai cách gõ một endpoint vẫn về một cấu hình, và tên Sếp đã sửa tay không bị lấy lại; ba khoá catalog `Groq`/`Mistral`/`Kilo` đủ 13 ngôn ngữ. Địa chỉ kiểm bằng lệnh thật ngày 08/12: Groq `https://api.groq.com/openai/v1` và Mistral `https://api.mistral.ai/v1` (cả hai `/models` trả **401** chứ không 404 → đúng đường dẫn), Kilo `https://ai-gateway.kilo.ai/api/v1` theo tài liệu gateway của họ. **Kiểm được:** `Scripts/quick-check.sh --full` **11 đạt / 0 lỗi / 1 bỏ qua** (chạy hai lần: sau khi sửa mã và sau khi thêm dòng 6.1); đọc lại chữ ký `PendingConfigurations.name(for:)`/`save(_:baseURL:for:)` và `ModelConfiguration.storageID` để chắc lệnh gọi khớp; commit `af73d40` (mã) và `e36997c` (tài liệu). **Chưa kiểm chứng:** menu `+` và việc chạm một mục **chưa thấy trên màn hình** — máy không dựng được app (không `xcodebuild`) và công cụ màn hình bị host chặn với chính Apelin, nên Sếp phải tự mở Settings ▸ Model Providers ▸ `+`; **chưa thêm khoá thật** cho dịch vụ nào nên chưa có lượt chat nào chạy qua ba địa chỉ ấy. Chi tiết bảng 6.1 dòng 156.

> Các mục cũ hơn đã bỏ khỏi tệp ngày 09/12/2026 (chúng là nhật ký, lịch sử
> commit giữ đủ). Chỉ giữ những việc còn mở hoặc vừa xong; việc đang mở
> thật sự nằm ở ghi nhớ `handoff` của dự án.

## 10. Sổ dọn ghi nhớ — tự động, không cần Sếp nhắc

Kho ghi nhớ của Apelin (`~/Documents/wiki.qaq.apelin/memories.json`) có **một
hạn mức chung cho mọi chat và mọi dự án: 64 bản / 32 KB**. Đầy là hỏng việc
ngày mai, nên dọn là **một phần của việc đang làm**, không phải việc riêng.

**Đo trước khi lưu** (chạy được, đã dùng nhiều lần):

```sh
python3 -c "import json;d=json.load(open('/var/mobile/Documents/wiki.qaq.apelin/memories.json'));r=d['records'];print(sum(len(x['body'].encode()) for x in r),len(r))"
```

Ra `<số byte> <số bản>`. **Quá 24 KB (75 %) hoặc 48 bản thì dọn trước khi thêm.**

**Thứ tự dọn** — dừng ngay khi xuống dưới 75 %:

1. Handoff `done` → xoá (hồ sơ đã nằm ở §9).
2. Bản trùng nhau → gộp vào bản còn đúng, xoá bản kia.
3. Handoff cũ mà §9 đã ghi đủ → xoá; nhiều đơn đang dở thì gộp thành **một**
   handoff “Bảng việc đang dở”, mỗi đơn hai dòng như bảng ở §9.
4. Bản dài mà phần cốt lõi đã nằm trong `AGENTS.md`, `CA_NHAN_HOA.md` hay một
   skill → bỏ khỏi ghi nhớ, để lại một dòng trỏ tới file. Quy tắc **riêng của
   dự án** nên nằm trong `AGENTS.md`: file này được nạp tự động mà **không tốn**
   kho ghi nhớ.
5. Chỉ khi đó mới rút ngắn bản dài còn lại — **bản Sếp tự viết thì hỏi Sếp
   trước**, không tự cắt. Bản luật 19 mục đã đi đúng đường này ở lượt 3: hỏi trước,
   chuyển **nguyên văn** vào skill rồi mới xoá bản trong kho (nhật ký dưới).

**Không bao giờ xoá:** sở thích giao tiếp (gọi “Sếp”, tiếng Việt, ngắn, ví dụ
đời thường), quy tắc lưu và dọn này, **dòng móc trỏ tới luật chung của Sếp** (bản
luật nằm ở skill `sep-working-rules`, không nằm trong kho — xoá dòng móc là mất
đường tới luật), và §9 ở trên.

**Chỗ lưu — chọn đúng, đừng tạo trùng:**

| Nội dung | Chỗ lưu |
|---|---|
| Luật áp cho **mọi** dự án (cách nói, cách làm việc) — hiện là 10 luật của Sếp | **skill `sep-working-rules`**; ghi nhớ chỉ giữ **một** dòng móc `scope=global` trỏ tới skill |
| Luật hiện hành, gồm bản nguyên văn cũ đã gộp | skill `sep-working-rules` (`SKILL.md`); file phụ `Operating-Specification.md` cũ đã mất, không trỏ tới nữa |
| Quy tắc **riêng dự án này** | `AGENTS.md`, mục *Fork personalisation* — không tốn kho |
| Việc đang dở tới đâu, kế tiếp là gì | **một** ghi nhớ `kind=handoff` bản ngắn; chi tiết ở §9 |
| Kế hoạch dài hơn hạn mức ghi nhớ | file `.md` trong repo (`Documents/Plan/…`), ghi nhớ chỉ trỏ đường dẫn |
| Cách làm một **loại** việc dùng lại ở nhiều dự án | skill (`apelin_skill_save`), không phải ghi nhớ |

**Nhật ký dọn:**

- **2026-11-04 (lượt 2):** 13 bản / 28 134 byte (86 %). Gộp 4 handoff rời thành
  **một** handoff “Bảng việc đang dở” (xoá 3 bản: `8b955458`, `bb8bd1fe`,
  `acaa821f`), rồi rút gọn 3 bản dài — kỹ năng tự tạo, hai clone Apelin, quy tắc
  lưu trạng thái — xuống 26 159 byte (80 %). **Còn một bản do Sếp tự viết** nặng
  ~13 KB (“Assistant Operating Specification”) chiếm một nửa kho: theo bước 5 nó
  chỉ được rút khi **Sếp gật**, nên vẫn để nguyên và đã hỏi Sếp.

- **2026-11-04 (lượt 3):** 20 735 byte / 13 bản (63 %), trong đó bản 13 KB của Sếp
  chiếm gần một nửa. Sếp cho toàn quyền tái cấu trúc, nên: bản đó chuyển thành
  **skill `sep-working-rules`** — `SKILL.md` 6 402 byte (10 luật L1–L10 + L8b, luật
  lưu/dọn), `Operating-Specification.md` 15 313 byte giữ **nguyên văn** 19 mục (đã
  `diff` với bản trong kho: giống hệt, không mất chữ nào) — rồi xoá **4 bản trùng**:
  `5783d40e` (19 mục), `32a1b006` (luật “bắt buộc”, nay là **L8b** trong skill),
  `34c0001c` (quy tắc lưu/dọn, nay ở skill + §10), `cce3bf60` (danh sách skill, mỗi
  phiên tự hiện nên không cần ghi nhớ); thêm **một** dòng móc `scope=global`.
  Kết quả: **4 149 byte / 10 bản (13 %)**. Từ nay luật chung **chỉ** ở skill,
  `AGENTS.md` và `Documents/Personal/Operating-Specification.md` chỉ trỏ, kho không
  chép lại. Chi tiết ở lịch sử commit.

- **2026-11-25:** kiểm lại thấy file phụ `Operating-Specification.md` trong folder
  skill đã không còn; luật gộp lại một chỗ trong `SKILL.md`. `AGENTS.md`, mục này
  và `Documents/Personal/Operating-Specification.md` chỉ còn trỏ tới skill; đừng
  đọc tệp phụ nữa. Đồng thời bỏ nghi thức ba luồng cố định: co giãn theo việc,
  trần 6/2 của app chỉ là bảo vệ.

**2026-12-18 — Trang Trợ lý máy tính chạy qua cổng `cana-agent.ps1` (chưa dựng bằng CI, chưa thử trên máy).** Chọn CLI / model (theo họ, lọc miễn phí, thử model) / Chỉ đọc hay Được sửa / thư mục; phiên lưu trên máy tính (`threads`, `thread`, `send`, `forget`), đổi model giữa phiên; xem thay đổi và áp dụng từng lượt. Đã thử cổng thật bằng opencode model miễn phí; CLI trả phí chưa thử. Script đã chép sang `%USERPROFILE%\Documents\Apelin\agent` trên CANA. Còn lại: soát (`review`) chưa có nút; gemini không nói tiếp được phiên; **Cùng ngày, thêm:** «Dự án trên điện thoại» (nút thư mục) — app gửi bản sao dự án sang `agent\phone\<khoá>` (`mirror`), CLI làm trên bản sao, «Áp dụng vào điện thoại» lấy tệp đổi về (`export`/`applied`), lệch một tệp thì không ghi gì; bỏ qua `.git`, `Builds`, tệp > 2 MB, gói build (deb, dylib, zip…), thư mục build, trần 64 MB và báo thư mục nào nặng nhất. **Sửa MCP:** mở phiên chờ mọi máy chủ tối đa 6 giây, song song; máy chủ hỏng chỉ sinh một dòng thông báo. Vòng cổng máy tính đã thử thật; mã Swift (kể cả ghi tệp về điện thoại và MCP) chưa dựng, chưa chạy.
