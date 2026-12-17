# Apelin — Agent Notes

> **Khởi động nhanh — đọc mấy dòng này trước khi mở tài liệu dài.** Đây chỉ là
> tóm tắt; nếu khác `CA_NHAN_HOA.md` ▸ §9 và handoff `active` thì hai nguồn đó thắng.
>
> - Máy đang chạy **0.4.148** (gói rootless đã phát hành, đối chiếu checksum, cài và mở lại app).
> - Việc vừa xong: **kênh nối với máy tính Windows trong cùng Wi-Fi** — ghép đôi mã
>   6 số, chạy lệnh, gửi/nhận tệp, và máy tính giao **việc** cho agent rồi nhận câu
>   trả lời cuối. Đã thử đầu–cuối bằng trợ thủ giả lập trên chính iPhone; **chưa thử
>   với máy Windows thật**. Xem §9.
> - Vừa phát hành **0.4.147** và đã cài: cử chỉ chat (nhấn giữ một tin của Sếp để
>   mở menu, chạm hai lần để chép; tin trợ lý vẫn bôi đen chọn chữ) và bản vá cổng
>   kiểm cú pháp Swift. Hành vi cử chỉ **chưa thử trên máy** — công cụ màn hình
>   không tác động được vào chính Apelin (host chặn) nên Sếp phải tự thử.
> - Bộ công cụ code trên máy (chỉ mục, sửa nhiều khối, sổ giữ tệp, nghiệm thu một
>   lần, đo phiên…) đã xong và đã thử: xem các mục hướng dẫn bên dưới.
> - Việc còn chờ Sếp: thử `Documents/Computers/ApelinCompanion.ps1` với máy Windows
>   thật; thử tạo ảnh trong một phiên chat có provider ảnh thật (lỗi cũ `hy4 flash
>   free` bỏ ảnh vẫn chờ một tin nhắn kèm ảnh để kiểm riêng).
> - Vào việc: `Documents/Guides/13-where-to-change.md` — việc thường gặp thì sửa
>   tệp nào, theo thứ tự nào; cổng `Scripts/check-guides.py` canh các đường dẫn ấy.
> - Đọc nhanh: `file_grep` mẫu `^## 9\.` trong `CA_NHAN_HOA.md`, rồi đọc từ dòng đó
>   tới hết; xem thêm handoff `active`. Không đọc cả file.
> - Luật làm việc: skill `sep-working-rules`. Quyết định cũ ở
>   `Documents/Guides/DECISIONS.md` — chỉ mở khi cần chi tiết.

> **Picking this up on a model or a session that did not do the work? (fork
> `Datkep92/Apelin`.)** The work in progress is already written down — read it
> and continue, do not ask the user to explain it again:
>
> 1. `CA_NHAN_HOA.md` ▸ **§9 “Trạng thái hiện tại”** — the *last* section of that
>    file. It is the one section to read on arrival: every open item with the
>    HEAD it stands on, the next step, and what is not yet verified. Do not read
>    the whole file to find it — `file_grep` for `^## 9\.` in
>    `CA_NHAN_HOA.md`, then `file_read` from that line to the end.
> 2. The project's `handoff` memories with status `active` — the same table,
>    short. An `active` handoff is continued **without asking**: ask only when
>    the next step needs a permission its constraints do not give (push,
>    install, publish), or when the notes disagree or lack something essential.
> 3. `CA_NHAN_HOA.md` ▸ §10 — memory hygiene. The patch and process logs
>    that used to live there were removed on 2026-12-09: the git history has
>    them, so `git log` is how a change is traced back.
> 4. **The user's own working rules** — the skill `sep-working-rules` (read it with
>    `apelin_skill_read`). Those rules apply in **every project**, not only this one, and they
>    are a standing instruction from him. The old `Operating-Specification.md`
>    file is gone; nothing else copies the rules here.
>
> At every milestone: §9 and the `handoff` memory. A finished thing is one you
> **saw work**, not one that compiles; write down what you could not test.
>
> **Where a rule belongs — one thing, one place.**
>
> | What | The only place it lives | Costs the 32 KB store? |
> |---|---|---|
> | Rules for every project | the skill `sep-working-rules` | no |
> | This project's own rules | **this file** ▸ *Fork personalisation* | no |
> | Work in progress | **one** `handoff` memory, the detail in §9 | yes |
> | A plan longer than the memory limit | a `.md` file in the repo, the memory only pointing at it | no |
> | A *kind* of task | a skill | no |
>
> A `global` memory may hold one short line pointing at a rule's home, never a
> copy of it. Measure the store before saving and tidy past 75 % (§10);
> never drop the communication style, the user's own rules, or §9.
> **Phần nào nạp sẵn mỗi lượt.** Apelin chỉ đọc 32 KB đầu của tệp này.
> Trong 32 KB ấy: khởi động nhanh, luật chung, **luật riêng của fork**,
> hard rules, quyết định, bản đồ thư mục và bộ công cụ code. Mọi mục còn
> lại (build, gói, bẫy, lịch sử giao diện, mô tả dài) nằm dưới mốc đó —
> cần thì `file_grep '^## ' AGENTS.md` để thấy danh sách, rồi đọc đúng mục.

## Luật làm việc của Sếp

**Luật bắt buộc, áp dụng mọi dự án — đọc skill `sep-working-rules` trước khi bắt
đầu việc.** Nơi đó có đủ 10 luật, luật lưu trữ/dọn ghi nhớ và luật đa luồng tự
co giãn; bản nguyên văn 19 mục cũ đã không còn, đừng trỏ tới nó. Không chép
lại ở đây: muốn thêm/đổi luật thì sửa trong skill, chỗ này chỉ trỏ.

Nhận ra nhanh: **L1** làm thật, không chỉ nói · **L2** chạy lệnh kiểm được thì chạy,
không ngồi đoán · **L3** nói thật, không bịa kết quả · **L4** sửa đúng gốc, không phá
thứ khác · **L5** trả code đầy đủ · **L6** giao đủ, không nửa vời · **L7** tự chạy
tiếp, chỉ hỏi khi thật cần · **L8** từ chối theo việc làm, không theo từ ngữ ·
**L8b** chữ "bắt buộc" là mệnh lệnh · **L9** đúng máy, đúng môi trường · **L10** trả
lời gọn, giữ mạch giữa các phiên.

An on-device IDE where an agent writes, builds and installs tweaks, for
jailbroken iOS 16.0+ — roothide and rootless bootstraps both. **iOS only**: there is no Mac Catalyst build and no
macOS product. The app runs as `mobile`; with the privileged backend, the
bundled `apelind` LaunchDaemon does the privileged half as root. Without that
backend, the app still works under its own OS permissions.

The single idea the design hangs off: **apelind is a session host** — the
launchd job is a thin, authenticated proxy in front of it, whatever
must outlive the app with unbounded memory lives in a child launchd never
sized, and nothing on the wire is a command. The child is `apelind-session`,
the same executable in session mode; the workers are its children.
## Fork personalisation — Datkep92 (2026-10-31)

Repo này là fork của `owngoal-dev/Apelin`. Mọi việc với fork này — thêm chức
năng, build, cài, phát hành — đi theo **`CA_NHAN_HOA.md` ở đầu repo**: đọc file
đó trước khi làm bất cứ điều gì, và nó là sổ tay sống.

Quy tắc ngắn của fork:
- **Base luôn là upstream mới nhất:** `git fetch upstream main` rồi merge vào
  `main`; **không** fetch/push tag upstream (tag `v...` làm `release.yml` của
  fork phát hành nhầm). Khi conflict: giữ cá nhân hoá của fork, đặc biệt
  `ModelProvidersController.swift` và `Localizable.xcstrings` (xem `0428636`).
- **Khác upstream có chủ đích (2026-11-21):** dịch vụ nền
  `apelind` được khởi động cùng máy và được launchd giữ chạy (`RunAtLoad` +
  `KeepAlive` trong `Packaging/wiki.qaq.apelind.plist`), **không** theo chế độ
  "on demand" của upstream. Mục đích: mở Apelin/chat ngay, không chờ lần chào
  đầu. Đây là cá nhân hoá, phải giữ khi merge upstream. Dấu
  `FORK-PERSONALISATION: persist-backend` trong plist và nhánh cho phép trong
  `Makefile` (bản vá CI 0.4.81) cũng phải giữ; nếu mất dấu, CI đỏ ngay.
- **Mọi chức năng mới hay bản vá (fix) phải cập nhật dấu
  `FORK-PERSONALISATION: …` ** trong chính tệp mã đang giữ nó, cùng commit.
  Không có dấu ấy thì `make check` coi như mất cá nhân hoá và CI đỏ ngay —
  đó là bản ghi bền, không phải một dòng trong tệp nhật ký.
- **Luồng tự co giãn khi tìm logic/sửa lỗi (Sếp chốt 2026-11-25):** số luồng là hệ quả của việc và tải máy, không phải chỉ tiêu cố định. Việc nhỏ (một tệp, một dòng, suy luận tuần tự) làm thẳng một batch; việc lớn hơn thì mở các luồng đọc độc lập (logic, cú pháp/kiểm), gom **một bảng** gồm tệp, dòng, việc cần sửa và lệnh kiểm. Trước khi mở mới: dùng lại con rảnh, đóng con đã xong. Chạm trần triển khai của app (6 con/project, sâu 2) thì báo một dòng rồi đọc song song trong phiên hiện tại; không hỏi Sếp về số luồng. Có bảng rồi mới ghi: chia theo tệp, **mỗi tệp đúng một luồng ghi**, dùng mã phiên bản cũ; sửa chạm hai tệp gom về một luồng. Không ghi trước khi các luồng đọc xong; sau khi tất cả ghi xong chạy kiểm **một lượt** trên cây ổn định, không chạy riêng từng luồng, không build trước khi xong. Chi tiết ở skill `multi-agent-explore` và `sep-working-rules` mục 0b.
- **Cổng kiểm song song:** `python3 Scripts/check-parallel.py` (hoặc
  `make check-parallel`; CI dùng `TRANSLATIONS=1`) chạy các check độc lập cùng
  lúc và in hết lỗi trong một báo cáo. `make check` vẫn là cổng chuẩn cuối.
- **Build bằng CI GitHub**, không build trên máy này (không có `xcodebuild`):
  push vào `main` → `ci.yml` (~20–27 phút, artifact `apelin-<full sha>`);
  phát hành bằng tag `v...` của riêng fork → `release.yml`.
- **Luật phát hành (Sếp đặt 2026-11-04): mỗi lần đẩy lên CI là tăng version.**
  `bash Scripts/apply-version.sh <x.y.z> <build>` (không dùng `make set-version`:
  máy này không có `/bin/bash`), kèm `Documents/Releases/<x.y.z>.md` viết trước
  khi gắn tag. CI **xanh** → gắn tag `v<x.y.z>` để `release.yml` phát hành đúng
  file CI đã kiểm → tải `wiki.qaq.apelin_<ver>_iphoneos-arm64.deb`, đối chiếu
  `SHA256SUMS`, **cài lên máy ngay, không xin phép** (không hỏi trước khi cài
  gói rootless từ release). CI **đỏ** — **hot test hoặc build bị lỗi giữa chừng
  cũng coi như đỏ, không cần chờ CI hoàn tất**: đọc log job lỗi đầy đủ
  (`gh api /repos/Datkep92/Apelin/actions/jobs/<jobid>/logs`), xác định gốc rễ,
  sửa đồng bộ, đẩy lại CI ngay; sau đó theo dõi CI mới (và CI cũ nếu còn chạy)
  cho đến xanh hoặc đỏ tiếp. Không dừng lại hỏi, không gộp nhiều lần sửa vào
  một lượt chờ. Việc chỉ sửa tài liệu thì đi kèm lần đẩy mã sau đó, để không đốt
  thêm số phiên bản.
- **Cài đặt:** `icli pkg install <deb>` chạy bằng root (maintainer script
  **không** chạy — để nguyên, `postinst` sẽ bootout `apelind`); sau đó
  `icli app kill wiki.qaq.apelin --force` + `icli app launch wiki.qaq.apelin`.
- **Push qua lệnh**, vì công cụ push của Apelin không tới repo ngoài dự án:
  `TOK=$(gh auth token); B64=$(printf "x-access-token:%s" "$TOK" | base64 | tr -d "\n"); git -c "http.extraHeader=Authorization: Basic $B64" push origin main`
- **Bẫy trên máy này:** mọi lệnh `gh` cần `TMPDIR=/tmp`; shell mặc định là
  `dash` (bọc `bash -c`); `icli screen ocr` / `icli screen describe` hỏng — kiểm
  tra giao diện bằng accessibility tree; chỉ gói `iphoneos-arm64` (máy này arm64).
- Không force push, không đổi URL remote, không tự làm `.deb` bằng tay
  (`dpkg-deb`, `ar`… ngoài CI là cấm).
- **Nhật ký quá trình:** mỗi việc dài (nhiều bước,
  nhiều file) phải có **ghi nhớ handoff** của Apelin (phạm vi dự án này) ghi rõ
  mục tiêu, ràng buộc, file đụng tới, việc đã xong, việc kế tiếp và hash commit;
  cập nhật lại sau mỗi mốc lớn, xong thì đóng (`status: done`). Việc dài hơn hạn
  mức ghi nhớ thì viết file `.md` trong repo (`Documents/Plan/`) và để ghi nhớ
  trỏ tới file. Nhờ vậy phiên sau, hay một model khác, đọc `AGENTS.md` +
  `CA_NHAN_HOA.md` + ghi nhớ là hiểu đang làm gì, không cần người dùng kể lại.
  Chi tiết ở `CA_NHAN_HOA.md` §9.
## Hard rules

- **The checklist comes before the code.** `CHECKLIST.md` is every one-time
  decision this repo has to make. No code is written until every box is
  ticked and `make check` passes `Scripts/check-checklist.sh`, which runs
  first and lists what is still open. An agent starting here works through
  it top to bottom and ticks a box only after doing or deciding the thing;
  one that does not apply is ticked with the reason beside it. The file
  stays, ticked: it is the record of what was decided.
- **One app, several wrappers, and the backend is resolved at runtime.** Never a
  build flag, never a compilation condition, never a per-packaging source
  variant. The handshake with the daemon is the only honest answer to "am I
  privileged", and it carries the install root rather than a boolean beside it.
- **The daemon's absence is never surfaced as an error.** A miss means it is
  not reachable yet. Keep retrying, keep saying *Connecting…*, and fall
  back only after a grace period measured as a duration from the first miss —
  not a timeout, not a count of attempts. This fork keeps the launchd job up
  (`RunAtLoad` + `KeepAlive`, the `FORK-PERSONALISATION: persist-backend`
  marker) instead of upstream's on-demand job: the proxy is always there, and
  it stays up while it has work — a build, an environment task, a PTY, an
  agent session, an install, a connected app. Task records are on disk before
  any worker exits; the next launch resumes them.
- **Peer authentication happens before the first request is decoded.** Audit
  token, euid 0 or 501, the client entitlement and `no-sandbox`, then the
  executable on disk (root-owned, not group/world writable). Require
  `platform-application` only if the app actually carries it — match both
  sides.
- **No install prefix is written in Swift.** Derive it from the daemon's own
  `proc_pidpath`; anything that needs it asks the daemon. Packaging fails on
  `libvroot` in the app, daemon or helper.
- **roothide is recognised by the process's own path** (`RoothideRoot`,
  libroothide's own name rule), never by loading libroothide through the
  `.jbroot` link, which is not promised, and never by falling back to
  "`/var/jb`, so rootless". The daemon's `hello` stays the authority on the
  install root.
- **Every path is canonicalised before a decision is made about it.**
  `realpath(3)` first, then compare components; reject an embedded NUL first.
- **A recursive `rm` never runs on an unchecked variable.** An empty one
  makes the path `/`, which on roothide is the bootstrap's root, and a
  maintainer script runs as root. Apelin's scripts, the
  `update-repository.sh` it writes into a user's package repository and the
  scripts the agent's skills hand out spell each variable in a recursive
  `rm` `${name:?}` (`$${name:?}` in a Makefile), so the shell stops before
  the command runs; `make check` runs `Scripts/check-shell-deletes.py`. The
  agent is told the same in the prompt's `# Working`, and the
  apelin-external-build skill's script starts by checking every variable
  Apelin sets (`$APELIN_PREFIX` set and empty on roothide), which
  `EmptyVariableGuardTests` runs with them missing, empty and set.
- **Start `ExecutableWatch` once, early in `didFinishLaunching`.** When the
  opened executable loses its last hard link, offer Later or Quit with wording
  covering both update and removal. Keep the registration-time check and the
  cancellation guard; the callback runs once on the main queue. Do not watch
  daemons: postinst restarts them after unpacking finishes. Omit this watch
  for a self-updating installer whose helper owns completion and exit.
- **The app never calls `exit` from the foreground.** A screen that vanishes
  reads as a crash. Quit, and any other exit the app chooses, is
  `QuietExit.run`: leave for the home screen, wait for the animation, run the
  cleanup `exit` would skip, then exit.
- **The app's data folder is `~/Documents/wiki.qaq.apelin`, and the package
  makes it.** The app has no container, so its home is mobile's —
  `<jbroot>/var/mobile` on roothide, `/var/mobile` on rootless — shared with
  every other app without one. Anything it keeps there goes in a folder named
  for its bundle id, the isolation a container would give, inside a
  `Documents` mobile owns, which a container would have had too. The postinst
  (dpkg, as root) makes each missing level — home, `Documents`, the folder —
  and hands it to mobile on its own, leaves a level that exists alone, and
  never follows a symlink. Never `mkdir -p` as root: it leaves every level
  above the last one root's, and Irisin 4.3.4–4.5.25 left a roothide
  bootstrap's `Documents` root's that way, so no other app without a
  container could make anything there.
- **A cold launch starts with no saved scenes.** `main.swift` deletes this
  bundle's `Library/Saved Application State/<id>.savedState` before
  `UIApplicationMain`. UIKit reads that archive before any scene delegate
  runs; leftover sessions from a previous UI framework or Info.plist restore
  the old delegate. Background resumes do not run `main`. Preferences stay.
  The app delegate is not `@main`.
- **The app icon is never looked up by name.** An Icon Composer icon leaves
  `AppIcon` in the catalogue as an image stack with no bitmap, and on iOS 26
  `UIImage(named: "AppIcon")` aborts inside UIKit rather than returning nil.
  In-app uses draw the `AppIconMark` image set. Another app's icon comes
  from IconServices, then from its `CFBundleIconFiles` names read as files
  with `UIImage(contentsOfFile:)`, never `UIImage(named:in:)`.
- **The app icon is three JPEGs in `AppIcon.appiconset`.** An Icon Composer
  `.icon` compiles to six 1024×1024 lossless renders (any, dark, tinted, for
  phone and again for pad) — megabytes no build setting removes. The `.icon`
  is the source, in `Documents/Icon/` and in no target; the skill's
  `scripts/render-app-icon.py` writes the icon set from it, and runs again
  after every edit. `AppIconMark` is the any and dark renders scaled to
  88 pt (JPEG, 1x–3x, `sips -Z`), made again with them. Test a changed icon on a device with the package removed
  first: installing over it can leave IconServices drawing the cached icon.
  Opaque image sets may be JPEG too; transparent ones stay PNG. Never reduce
  colours to save space.
- **A control with no text has no name.** Every icon-only button, bar button
  item and invisible button over a row gets an `accessibilityLabel` when it
  is written, not in a pass afterwards. The trait already says "button".
  Set the label beside the state it describes, or it goes stale: a
  pause/resume button labelled once at construction lies for half its life.
- **A label on a container UIKit does not treat as an element is never
  read.** A `UIView`, `UITableViewCell` or `UICollectionViewCell` with
  subviews is not an accessibility element, so the sentence `configure`
  assembles is walked past and the subviews are read instead, one stop each,
  with the drawn separators spoken. Set `isAccessibilityElement = true` on
  any cell or view that labels itself; `make check` runs
  `Scripts/check-accessibility.py`, which fails on a label that nothing can
  reach. A row that joins several labels puts the figure that changes in
  `accessibilityValue`, so a live sample re-announces the number without
  repeating the name. Setting the flag hides the subviews, so a row that
  owns a button — menu accessory, disclosure, checkbox — gives each one an
  `accessibilityCustomAction` or keeps the flag off and labels the subviews
  instead. Decide which before setting it; do not copy the neighbouring
  cell, which may be unreachable itself.
- **State that is only drawn is not spoken.** A checkmark, a tick, a
  selected card, a progress fill: `accessibilityValue` or a trait
  (`.selected`, `.isHeader`), never prose bolted onto the label. And a label
  that repeats what VoiceOver already reads is a regression — a
  `UIListContentConfiguration` row reads "title, value" already, a `UISwitch`
  supplies its own on/off, and a titled `UIAction` is already named.
- **Accessibility is semantics, never behaviour.** No
  `UIAccessibility.post(.layoutChanged)` on a routine view swap: it steals
  focus, and on a live-sampling screen it does so on every sample. No custom
  action that duplicates one the rotor already offers. Announce an event the
  user cannot see; nothing else.
- **Reading another app's bundle or container takes
  `com.apple.private.security.storage.AppBundles` and `.AppDataContainers`
  beside `no-sandbox`**, on the app and on the daemon; `no-sandbox` alone
  does not open them on every platform.
- **CI builds; Release publishes what CI built.** `ci.yml` compiles, packages
  and verifies on every push and pull request, and keeps `build/Packages/` as
  the artifact `<app>-<sha>` for thirty days. `release.yml` runs on the tag,
  compiles nothing, waits for that commit's CI run, refuses to publish unless
  it passed, and ships the bytes CI verified. Never rebuild at tag time: a
  second build is a different build number, a different runner image and
  bytes no test ever ran against. The workflow stays named `Release` —
  `pages.yml` watches for it. Tag a commit only after its CI run passed.
- **The release notes are a file in the repo**, `<docs>/Releases/<version>.md`,
  written before the tag. One headline sentence saying what this release
  does, one bullet per user-visible change in the user's words with the
  symptom first, and a closing line naming the package to choose and
  `SHA256SUMS`. No commit shas, no internal names, no `--generate-notes`
  compare link — that tells a user nothing they could not already read.
- **A crash is read before anything is changed.** Keep the dSYM of every
  build installed on a device, match it to the report's image UUID
  (`dwarfdump --uuid`), and symbolicate with `atos -o <dSYM DWARF> -l
  0x100000000 <0x100000000 + imageOffset>` before guessing at a cause.
- **Every path launchd opens names its root.** Roothide's launchctl puts the
  bootstrap root in front of the program, `WatchPaths`, `QueueDirectories`,
  `Standard*Path` and the other paths launchd reads, unless one starts with
  `/rootfs/`; rootless's passes them through. A bootstrap path is spelled
  `@PREFIX@/…`, a system one `@ROOTFS@/…` (the packager writes `/rootfs` for
  roothide, nothing for rootless). `Scripts/check-launchd-paths.py` fails
  `make check` on a bare one; a plist without such keys needs neither.
- **Versions and the deployment target live in `Configuration/*.xcconfig`
  only.** `make check` rejects either in `project.pbxproj`.
- **No project generators.** `project.pbxproj` is hand-written; `objectVersion`
  is pinned and `make check` fails when Xcode rewrites it.
- **Name no specific package manager.** README, these notes and script
  messages say "your preferred package manager".
- **No Swift file names the SDK's XPC constant macros.** They come from
  `Shared/XPCShim` through `AppXPC`; naming them in Swift links a dylib that
  iOS 15 does not have. `make check` greps for them.
- **No SF Symbol newer than `IPHONEOS_DEPLOYMENT_TARGET`.** It draws nothing on
  the floor and warns nowhere. `make check` checks it against CoreGlyphs.
- **No new dependency without a reason that survives the ladder**: what it
  replaces, and why the hand-written version would be worse rather than merely
  longer. Nothing third-party links into the daemon.
- **The Licenses screen is generated, not written.** The app target's
  **Collect Licenses** build phase runs `Scripts/collect-licenses.py`, which
  writes `Licenses.json` into the app bundle from the repository `LICENSE`,
  every pin in `Package.resolved` (checkouts and binary artifacts, nested
  notices included) and any vendored source. A pin with no notice or
  GPL-family text fails the build. Vendored code keeps its upstream `LICENSE`
  beside it and its header on each file; MIT / BSD / Apache only. `make check`
  requires the phase, the packager requires the file. Read the generated list
  after adding a dependency.
- **No absolute build path in a shipped binary.** `#file` is concise
  (`SWIFT_UPCOMING_FEATURE_CONCISE_MAGIC_FILE`, prefix maps in `Base.xcconfig`);
  the packager greps every binary for the repository root and fails on a hit.
- **User-facing text is a `String.LocalizationValue` spelled out in English**,
  resolved against `Localizable.xcstrings`. No `NSLocalizedString`, no
  `SHOUTING_KEY` identifiers; `make check` greps for both. Apelin ships
  **English and Vietnamese only** (owner, 2026-12-10;
  `FORK-PERSONALISATION: two-languages`, upstream carries thirteen): a key
  needs its Vietnamese translation, and `Scripts/check-translations.py` refuses
  one that has none. Pick one catalogue
  discipline and keep it: compiler `.stringsdata` with no `extractionState`,
  or unseen keys kept as `manual` and pruned by hand.
- **No key Xcode marked stale survives a build.** `make check` runs
  `Scripts/check-stale-strings.py`, which refuses `extractionState: stale` and
  ignores `manual`. The marker is written during an ordinary build, into a
  file too large to read, and otherwise rides into a commit as one green line.
- **Stale does not mean dead — never bulk-delete a stale key.** The extractor
  reports on the target it just built, so an iOS build marks every
  macOS-only and visionOS-only string stale while all of them are live; so is
  a key reached by interpolation or named in a xib. `Scripts/prune-xcstrings.py`
  therefore keeps what it cannot find, as `manual`, and prints it as an orphan
  candidate. Pass every target's sources. `--delete-orphans` is opt-in and is
  for a single-target app only: with a root missing it takes live strings and
  all of their translations out in one commit.
## Decisions

The full, verbatim record of the one-time decisions is now in
[Documents/Guides/DECISIONS.md](Documents/Guides/DECISIONS.md). It is what
`CHECKLIST.md` points at for what was decided and where the answer lives. Open it
only when a decision's detail matters — the wire, process layout, the SDK tier,
product, agent sessions, signing, localisation and so on. Older notes pointing
at the old heading mean that file.
## Layout

```
Apelin/                  the app: main.swift (manual UIApplicationMain), Application/
                         (delegate, ExecutableWatch, QuietExit, saved-state reset),
                         Interface/<feature>/, Resources/ (assets, string catalogue)
                         Console/ (the console's launch hook), Service/ (ApelinService.app),
                         DaemonClient (the app's ApelinTransport)
Apelind/                 the daemon, product `apelind`: main.swift (mode switch), Proxy/
                         (listener, WorkLedger, SessionLink), Session/ (SessionHost,
                         TaskRegistry, WorkerSupervisor, CallerPolicy, Approval/, Install/,
                         Files/, Terminal/, ToolHost/, Notice/), Dispatch/ (Dispatcher,
                         <Domain>Handler.swift), Vendor/ (IrisinExternalClient),
                         PeerAuthenticator, Spawn, syscalls
Workers/<Name>/          one tool target each: Environment, Build, Agent, Diagnostics,
                         LogReader (products apelin-environment … apelin-log-reader)
Packages/ApelinKit/      local package: ApelinCore, ApelinProtocol (AppOperation,
                         Operations/<Domain>.swift, Tasks, Envelope, Service/, Worker/),
                         ApelinEnvironment, ApelinBuild, ApelinProject, ApelinGit,
                         ApelinConsole (the console's runner, linked into the app),
                         ApelinReplay (ApelinService from captured runs, Fixtures/); Tests/
Packages/<Other>/        standalone packages the workers link (ApelinToolchain,
                         ApelinFormats, ApelinDiagnostics, ApelinAgent, ApelinToolHost)
Packages/Runestone/      the editor's text view and grammars, vendored and trimmed
                         (README.md: origins, changes, adding a language); the app only
Shared/                  compiled into the app and apelind: the XPC side of the wire
                         (Protocol/: AppProtocol, AppXPC, XPCEnvelope), the XPC constant
                         shim (XPCShim/, a C module), RoothideRoot
Widgets/                 Extension/ (target ApelinWidgets, ApelinWidgets.appex: the home
                         screen widget and the Live Activity, Resources/ with its
                         catalogue); Shared/ (compiled into the app and the extension:
                         ApelinLink, ChatWidgetSnapshot, ChatActivityAttributes)
Configuration/           Version, Base, Development and Release xcconfigs
Packaging/               entitlements (Workers/<name>.entitlements too), the launchd plist,
                         DEBIAN/{control,postinst,prerm,postrm}
Scripts/                 package-deb.sh, install-device.sh, device.py (the device harness),
                         collect-licenses.py and the gates
Tests/                   the harness's host tests (RoothideRoot, ExecutableWatch, ApelinLink,
                         SessionHost)
Licenses/                reviewed notices: review.json, Compatibility.md, one folder per component
Documents/               Icon/ (the .icon source, in no target), Site/ (Pages), Releases/,
                         Banner/ (the banner's template and make-banner.sh), screenshots.jpg,
                         Plan/ (Milestone-1, Handoff), Research/ (Device-Validation, the
                         toolchain retarget, ApelinHello), Console.md, Console/ (scripts/,
                         device-harness.json, fixtures/, demo/: the capture scripts and
                         the replay sanitiser),
                         Schemas/
manifest.json            the owngoal-packages entry
```
## Bộ công cụ code trên máy — dùng trước khi grep mù

**Bản dùng chung cho MỌI dự án:** `~/Documents/.apelin-tools/codemap.py` — cùng
định dạng chỉ mục (nên trong kho này nó dùng chung một tệp chỉ mục với
`Scripts/code-index.py`), tự chọn gốc theo thư mục làm việc, tự dựng chỉ mục lười
theo từng dự án, và đọc thêm JavaScript/TypeScript. Luật dùng ở skill `code-map`;
kho này vẫn giữ `Scripts/code-index.py` vì `code-edit.py`, `code-context.py`,
`code-claim.py` nạp nó.

`Scripts/code-index.py` dựng chỉ mục ký hiệu (khai báo) cho toàn kho bằng
tree-sitter đã đóng gói trong `Packages/Runestone` (Swift, ObjC, C), và bằng bộ
đọc tay cho **Python** (script của chính bộ công cụ): mỗi `def`/`class` kèm khối
của nó, `def` lồng trong `def` tính là cục bộ nên ẩn mặc định. Nhờ vậy
`insert --after-symbol`, `replace-body`, `remove`, `defs`, `refs` dùng được trên
tệp `.py`, không chỉ tệp biên dịch. Lần đầu tự dựng + ký nhị phân rồi đọc cả kho
(~2,5 phút); sau đó mỗi lệnh ~1 giây vì chỉ đọc lại tệp đã đổi. Nhị phân và chỉ
mục nằm ngoài kho, ở `~/Documents/.apelin-tools/`. Đo 07/12: 1152 tệp, 38.503
ký hiệu, lập lại cả kho 12,5 giây.

```bash
python3 Scripts/code-index.py map [--depth 3]   # bản đồ thư mục, số tệp
python3 Scripts/code-index.py outline <tệp>     # ký hiệu trong tệp: dòng, loại, chứa trong
python3 Scripts/code-index.py defs <tên>        # khai báo khớp tên (thêm --exact)
python3 Scripts/code-index.py refs  <tên>       # mọi dòng nhắc tới, đánh dấu chỗ khai báo
python3 Scripts/code-index.py search <regex> [thư mục]
python3 Scripts/code-index.py stats
```

Cách dùng cho đúng: `outline` một tệp lớn **trước** khi `file_read` cả tệp;
`defs` thay cho việc grep tên một hàm/kiểu; `refs` khi cần biết ai gọi nó và
đang sửa có phá chỗ khác không. Khai báo cục bộ trong thân hàm bị ẩn mặc định
(`--locals` để xem). Sửa `Scripts/code-index/tsidx.c` thì nhị phân tự dựng lại.

Đọc nhanh: `defs`, `outline`, `map` dùng lại chỉ mục đã có nên mỗi lệnh dưới một
giây; chỉ `stats`/`sync` mới đi cả kho. Đo trên máy 07/12: lập lại cả kho 1201 tệp
**12,5 giây** (4 tiến trình song song), tra một ký hiệu **0,95 giây** (trước đó là
84 giây và 2,1 giây). Mã sinh tự động của thư viện ngoài
(`Packages/Runestone/Sources/TreeSitter*`) không đưa vào chỉ mục — bốn tệp ngữ pháp
vài MB đó làm mỗi lần lập chỉ mục chậm gấp sáu.

Đo lại hiệu quả (số lượt gọi và số byte phải đọc so với sửa tay): chạy
`python3 Scripts/tool-bench.py` — nó lấy tệp mã thật, sao vào thư mục tạm, làm
cùng một việc bằng ba cách rồi so kết quả; ba cách phải ra **giống hệt nhau**,
không thì con số vô nghĩa.
## Bộ sửa mã nhiều chỗ — một lần gọi cho cả việc lớn

`Scripts/code-edit.py` làm những việc mà sửa từng chỗ một không làm nổi: sửa
nhiều khối trong một lần (hoặc xong hết, hoặc không đổi gì), chèn/xoá theo
khối, đổi tên một ký hiệu trong cả kho, di chuyển và xoá tệp. Tệp cũ luôn được
sao lưu vào `~/Documents/.apelin-tools/backups/<thời-điểm>/`, và sau mỗi lần
sửa cú pháp được kiểm lại (gọi `tsidx` ở trên).

```bash
python3 Scripts/code-edit.py apply <kế-hoạch.json|->      # nhiều khối, nhiều tệp
python3 Scripts/code-edit.py insert --file F --after-symbol TÊN --text "…"
python3 Scripts/code-edit.py remove --symbol TÊN [--file F]
python3 Scripts/code-edit.py rename CŨ MỚI [--path THƯ_MỤC] [--apply]
python3 Scripts/code-edit.py move SRC ĐÍCH
python3 Scripts/code-edit.py delete TỆP
python3 Scripts/code-edit.py patch <tệp.diff|-> [--dry-run]   # áp bản vá hợp nhất
python3 Scripts/code-edit.py undo [SỐ] [--list] [--file TỆP]  # trả lại trước lần ghi
python3 Scripts/code-edit.py parse TỆP...                 # chỉ kiểm cú pháp
```

`undo --file TỆP` trả lại **đúng một tệp** — lấy bản cũ gần nhất của riêng tệp đó,
kể cả khi lượt ghi mới nhất có đụng nhiều tệp; đối số trần (`undo Scripts/x.py`)
cũng hiểu như vậy. `undo 3` thì trả lại cả ba lượt gần nhất. Chính trạng thái trước
khi trả lại cũng được sao lưu, nên lần undo đó lại hoàn tác được.

Kế hoạch cho `apply` là JSON, mỗi khối là một đoạn cũ → đoạn mới trong một tệp:

```json
{"edits": [{"file": "Apelin/X.swift", "find": "đoạn cũ", "replace": "đoạn mới"}]}
```

Quy tắc: `find` phải xuất hiện đúng `count` lần (mặc định 1) — lệch một khối thì
không ghi gì cả, in ra khối nào lệch. `rename` mặc định chỉ xem trước; ghi bằng
`--apply`. Mọi đường dẫn bị từ chối nếu ra ngoài kho; `delete` chỉ xoá tệp.

Hai lối sửa mạnh hơn, thêm 07/12: khối **neo theo dòng** cho `apply`
(`{"file": …, "at_line": 123, "expect": "…", "replace": "…"}` — `expect` khớp dù
thụt lề khác, lệch thì từ chối và nói dòng đang có gì), và
`replace-body --symbol TÊN [--file F] --text "…"` — thay trọn một khai báo mà không
phải chép lại đoạn cũ, dùng số dòng lấy từ chỉ mục. Sau mỗi lần ghi nó in **diff
hợp nhất** từng tệp (tối đa 40 dòng) để soát ngay, nên lượng in ra nhiều hơn trước.
## Kiểm nhanh theo tệp và gói ngữ cảnh

- `python3 Scripts/code-check.py <tệp>...` chạy **đúng cổng liên quan** cho những
  tệp vừa sửa (cú pháp Swift; nhãn điều khiển cho tệp trong `Apelin/Interface/`;
  `py_compile` cho script Python; so đường dẫn cho tài liệu; launchd cho plist) rồi
  `git diff --check`. Đo: **1,9 giây** cho một tệp, thay vì 21 giây của cả bộ
  `quick-check.sh` — vòng sửa rồi kiểm vì thế ngắn hơn hẳn. Cả bộ vẫn chạy trước khi
  commit.
- `python3 Scripts/code-context.py <tên-ký-hiệu>` in **gói ngữ cảnh**: khai báo
  nguyên văn kèm mọi chỗ dùng và vài dòng quanh đó. Đọc cái này trước khi sửa một
  ký hiệu thay vì mở từng tệp.
## Nghiệm thu một lần — `verify.py`

`python3 Scripts/verify.py <tệp>...` gói hai bước luôn đi cùng nhau: **kiểm** rồi
**chạy thử**, và kết thúc bằng một câu kết luận đọc được ngay. Thay vì nhớ gọi
`code-check.py` rồi tự nghĩ xem chạy thử thế nào, gọi một lệnh:

```bash
python3 Scripts/verify.py --changed            # mọi tệp đã đổi so với HEAD
python3 Scripts/verify.py <tệp>...             # vài tệp cụ thể
python3 Scripts/verify.py --run "lệnh" <tệp>.. # chạy bài kiểm riêng
python3 Scripts/verify.py --swift-run TỆP.swift # dịch, ký, chạy một tệp Swift
python3 Scripts/verify.py --full --changed     # kiểm cả kho (≈20 s) rồi chạy thử
```

Bước kiểm gọi `code-check.py`; bước chạy thử làm theo loại tệp: `.py` nạp mô-đun
trong tiến trình con (bắt lỗi import và tên sai ở mức mô-đun, mọi script đều có
`if __name__` nên nạp là vô hại), `.sh` chạy `bash -n`, `.json`/`.plist` đọc thử,
`.swift` **không tự chạy** — nguồn của app chỉ chạy khi dựng cả app mà máy không
có `xcodebuild`; muốn chạy thật một chương trình Swift độc lập thì `--swift-run`.
Mã thoát 0 khi NGHIỆM THU ĐẠT, 1 khi có bước lỗi, 2 khi gọi sai. Đo: `--changed`
4 tệp **8–13 giây**.

**Trình dịch thật nằm trong bước kiểm.** `code-check.py` và `code-edit.py` đưa tệp
`.swift` qua `swiftc -parse` (Swift 5.9.2 của bootstrap), gom cả bản cũ lẫn bản mới
vào **một lần** gọi nên không chậm thêm; `code-edit.py` báo lỗi trình dịch mới và
trả mã lỗi. Lọc trước khi dịch (`Scripts/check-swift-parse.py`) để 5.9.2 không báo
sai những cú pháp nó chưa biết — tên hàm trong dấu huyền có khoảng trắng kiểu
swift-testing là một ví dụ; tệp hỏng thật vẫn bị bắt.
## Đo một phiên — biết sức đi đâu

`python3 Scripts/session-meter.py [--session <id|latest>]` đọc nhật ký phiên
(`~/Documents/wiki.qaq.apelin/sessions/<id>/events.jsonl`, **chỉ đọc**) rồi in: thời
gian treo máy và thời gian làm liên tục, số tin nhắn → số lượt model, số lệnh theo
loại kèm số lỗi, byte gửi vào/nhận về, token (mới gửi / đọc lại ngữ cảnh / sinh ra),
ngữ cảnh đỉnh và hiện tại, số lần ngữ cảnh tụt mạnh. Thêm `--all --top N` để xếp
hạng mọi phiên (~30 giây, đọc cả trăm MB nhật ký), `--json` cho máy đọc, `--messages`
liệt kê tin nhắn của Sếp.

Vì sao có: **chi phí thật của một phiên nằm ở ngữ cảnh bị đọc lại mỗi lượt**, không
ở số lệnh. Mỗi lượt model phải đọc lại toàn bộ lịch sử trước đó, nên cùng một khối
lượng việc, phiên nào đọc ít byte hơn thì nhanh và rẻ hơn — đây là thước đo để biết
bộ công cụ có thật sự giúp. Đo 07/12: **297 phiên, tổng 1,48 tỉ token** ngữ cảnh đọc
lại; riêng phiên làm ra bộ công cụ (19 tin nhắn, 343 lệnh, 3g19p làm liên tục) đọc
lại **57,7M token**, ngữ cảnh đỉnh 469k rồi bị nén.
## Nhiều phiên cùng sửa một dự án — sổ giữ tệp

Hai phiên (phiên chính + phiên con) đều sửa trong **cùng một thư mục dự án**. Cùng
đọc một tệp rồi cùng ghi thì bản sau xoá mất việc của bản trước mà không ai báo.
`Scripts/code-claim.py` là sổ chung (nằm ngoài kho, ở `~/Documents/.apelin-tools/`)
ghi ai đang giữ tệp nào:

```bash
python3 Scripts/code-claim.py claim <tệp>... --by NHÃN [--note "..."] [--ttl PHÚT]
python3 Scripts/code-claim.py list                 # ai đang giữ gì
python3 Scripts/code-claim.py release <tệp>... --by NHÃN   # hoặc --all
python3 Scripts/code-claim.py check <tệp>... --by NHÃN
python3 Scripts/code-claim.py sweep [--older PHÚT]
python3 Scripts/code-claim.py journal -n 20        # vết sửa gần đây
```

`Scripts/code-edit.py` tự hỏi sổ trước mỗi lần ghi: tệp đang bị phiên khác giữ, hoặc
vừa được phiên khác ghi trong 10 phút, thì **từ chối** (trừ `--force`); ghi xong thì
tự giữ tệp và ghi một dòng vào sổ. Vì vậy **luôn truyền `--by NHÃN`** cho nó — hoặc
đặt biến môi trường `APELIN_CLAIM_BY` — chứ để trống thì hai phiên dùng chung nhãn
`phien-khong-ten` và không bảo vệ được nhau. Mỗi quyền giữ tự hết hạn (mặc định 45
phút, `--ttl` để đổi) nên phiên chết giữa chừng không chặn người khác.

Ranh giới phải biết: sổ chỉ chặn được những lần ghi đi qua `code-edit.py`. Ghi bằng
đồ sửa tệp của chính Apelin không bị nó chặn — chỉ hiện ra sau đó ở `journal` và
`list`. Cách làm việc: mỗi phiên một nhãn; khi mở phiên con thì **nói rõ phiên con
sở hữu tệp nào**, và đừng để hai phiên cùng nhận một tệp.
## Cửa sổ lệnh, chạy thử mã, đọc log CI

Ba việc `shell_run` không làm được, mỗi việc một công cụ:

- `Scripts/shell-session.py` — một bash sống dai giữ `cd`, `export` và tiến trình
  nền giữa các lần gọi: `start [--cwd DIR]`, `run "<lệnh>"`, `status`, `stop`, và
  `--name` để mở nhiều phiên. Dùng khi phải đặt biến rồi chạy nhiều lệnh liên
  tiếp, hoặc cần một tiến trình sống tiếp sau khi lệnh trả về — trình chủ tự
  `fork`+`setsid`, vì chỉ `nohup … &` thì chết ngay khi `shell_run` kết thúc.
- `Scripts/run-snippet.py` — dịch bằng clang với SDK đã đăng ký, **ký `ldid` kèm
  entitlements** (không ký thì `Killed: 9`) rồi chạy một đoạn C/ObjC/C++ trong
  một lệnh: `run-snippet.py <tệp>`, `-e '<mã>' --lang c` để chạy thẳng, `--keep`
  giữ tệp tạm.
- `Scripts/ci-log.py` — tải log GitHub Actions qua `gh` và lọc còn vài chục dòng
  quanh chỗ hỏng, cắt dấu thời gian, nói rõ đã bỏ bao nhiêu dòng: `--list`,
  `--run ID`, `--job ID`, `--from-file log.txt`, `--stdin`, `--context N`,
  `--warnings`. Đo 07/12: log 2.961 dòng còn 60 dòng, lộ đúng hai lỗi biên dịch.
  `gh` thiếu hoặc chưa đăng nhập thì nó chỉ việc cần làm (Settings ▸ Git) chứ
  không lỗi khó hiểu.
## Build & verify

- **Finish every round** (owner, 2026-10-21): use `code-clarity` for code
  changes, validate the result, commit and push this task's changes, then
  install and launch the current build on the existing vphone and verify it
  is running. Preserve other tasks' uncommitted changes. Report any failed
  step explicitly instead of claiming the round is complete.
- `make harness` — the host tests on the Mac: RoothideRoot, ExecutableWatch
  against a real replace/unlink/rollback, `swift test` for ApelinKit (the
  wire, the worker channel, paths, `ApelinService` and the console with its
  scripts), the system-only check, and apelind and
  every worker typechecked for macOS. Run this first. `SWIFTPM_SCRATCH`
  moves the package's build directory (default `Packages/ApelinKit/.build`).
- `make check` — project and packaging validation, including the floor greps.
- `make format` — `swiftformat` over the repository, for Swift 6.2, as
  `.swiftformat` configures it: Runestone, `Apelind/Vendor`, the
  development templates (their digests are pinned) and `EmbeddedSchemas.swift`
  are excluded. Run it before committing Swift. Two of its rewrites need a
  hand: a `Task { [self] in … }` after `guard let self` loses the `self.` the
  compiler still wants (write `Task { self.… }`), and `andOperator` turns
  `&&` inside a ternary condition into a comma (name the condition with a
  `let` first).
- `make build` — unsigned app, daemon and workers for iPhoneOS.
- `make deb` / `make deb-all` — roothide and rootless packages, verified.
- Packages go onto a device through Irisin's installer (`irisin-cli install
  --yes <deb>`, as root), never apt or dpkg; `install-device.sh` and
  `device.py install` do so.
- `make install` — build for `FLAVOR` and update the installation on
  `DEVICE_HOST:DEVICE_PORT` over ssh, register the bundle with `uicache -p`,
  and open the app.
- `make vphone` — the same, roothide, onto the vphone VM: `VPHONE=<name>`
  as vphone-launchpad names it (its address is read from the guest),
  `VPHONE_HOST=<address>`, or with neither the one that is running.
- `make vphone-app` — the inner loop while working on the app: the same
  build, incremental, and only `Apelin.app` put over the installed one,
  signed as the packager signs it and root's (`install-device.sh --app`),
  in about ten seconds. No gates, no harness, no package; the daemon,
  workers and dpkg's record stay as the last package left them, so a
  change outside the app, and anything that ships, takes `make vphone`.
  `make install-app` is the same onto `DEVICE_HOST`.
- `make device-test [SUITE=smoke|regression|…]` — console scripts on that
  vphone or device (`DEVICE_HOST`), set up, followed, checked and cleaned up
  by `Scripts/device.py`; `make device-run SCRIPT='i1-smoke terminal'` for
  some by name, `make device-status` for what it has, `make device-install`
  for every built package without building. `Scripts/device.py --help` has
  the rest (`call` one operation, `out`, `crashes --pull`, `screenshot`,
  `kill-host`, `shell`).

Give every parallel worker its own `DERIVED_DATA=/private/tmp/<name>` — spelled
`/private/tmp`, never `/tmp`, or a package manifest that strips its own
checkout path finds no headers.
## Package Pages

Every deb's control names its package manager icon (`Icon:`), served from
`Documents/Site`: Apelin's is `icon.png`, rendered from the `.icon`; each
extension's and the toolchain's is `icons/<package id>.png`, Apelin's plate
and braces with a green mark in place of the leaf, drawn and rendered by
`Scripts/render-package-icons.py` (sources in `Documents/Icon/Packages/`).
A new package gets its mark there; `make check` fails a control without
an icon Pages serves, and `check-templates.py` a template whose
`package.icon` is not its extension's icon there.

Chrome is on a Mac and not on an iPhone, so on the device
`Scripts/render-package-icons-device.py <mark>…` draws the same marks with
ImageMagick: it reads `MARKS` from `render-package-icons.py` and writes the
PNG only (the SVG source still wants the Chrome script). It leaves out the
shadows and is a fallback, not the rule — render again on a Mac when one is
at hand, so the two agree.

`Documents/Site/depiction.json` is the native depiction page. Keep its Details
copy accurate and use the largest banner referenced by the README as
`headerImage`. That banner is `Documents/screenshots.jpg`, as Fila's is, made by
`Documents/Banner/make-banner.sh` from `Template.fig`: iPhone screenshots of
the demo conversations in `demo-data.py`, taken on the iOS Simulator by a
screenshot-only build (the one simulator build there is; nothing ships from
it), put into the template's named slots and rendered at 2x
(`Documents/Banner/README.md`). Never draw or lay it out by hand: change the
data or the slots and run the script again. The Pages workflow refreshes its Changelog from published GitHub
releases using the shared updater pinned in that workflow; never maintain a
second changelog implementation or edit generated release notes by hand.
The copied publishing workflow must be named `Release` so Pages refreshes after
it succeeds. Deploy from `main`, including when an older release is edited.

Keep the `uikittools` dependency: its triggers register and unregister the app.
Maintainer hooks manage the daemon only; never add explicit `uicache` calls.

That trigger is `uicache -a`, which registers only what is not registered yet.
A package manager's UI re-registers an upgrade itself; an install from a
`.deb` file over an installed copy may not, and LaunchServices keeps the previous build's
Info.plist — version, document types, URL schemes, every key SpringBoard reads
from the record rather than from disk. After installing by hand, run
`uicache -p <prefix>/Applications/<App>.app` in the terminal, and respring if
SpringBoard has to read it again. When a plist or entitlement change "does not
take", check the record's `CFBundleVersion` against the bundle's before
anything else.
## Where things get tested

The Mac harness first (`make harness`: host tests on the Mac, no simulator);
then a vphone for the app and everything visual — `make vphone-app
VPHONE=Banana` for the iPad, `VPHONE=Date` for the iPhone, screenshots by
`Scripts/device.py screenshot` —, `make vphone` and `make device-test` for
anything that needs the package installed or runs a console script, a
jailbroken device for what a vphone cannot show, and an actual device on the
oldest OS this app claims for that floor (`make check`'s SF Symbol and XPC
macro gates and the packager's rpath check catch some of what breaks there;
none of them launches the app on it). There is no simulator
build: the app is not run on the iOS Simulator. Report which of those actually
ran. On a device, `make device-test` (the smoke suite, under a minute) after
every install, `SUITE=regression` before calling a change done, on an iPhone
and an iPad vphone both.
An iPhone Duo's inner display, either way up, can be looked at on the
iPhone Duo simulator with the banner's screenshot-only build; where the
simulator SDK is older than `IOS_SDK_TIER`, a copy of that build with its
executable's SDK stamped to the tier (`vtool -set-build-version`) shows the
tier's layout, vertical bar and all. It shows nothing of the outer display
or the fold: those take Xcode 27.1's Device Hub or a device.
What has run on a device so far, and what is still to run, is
`Documents/Research/Device-Validation.md`; keep it current rather than
adding a dated record beside it.
## Gotchas that bit us

- **A package resource bundle beside a tool.** KWWKAI reads its model
  catalogue through `Bundle.module`. Xcode's accessor for a command-line
  tool looks beside the executable and names no build path (SwiftPM's own,
  which kk patches out, bakes in the build directory), so the packager
  installs `kwwk_KWWKAI.bundle` in `usr/libexec/apelin/` next to
  apelin-agent; without it the first session is a `fatalError`.
- **A back-deployed Swift library beside a tool.** apelin-agent links
  `@rpath/libswiftCompatibilitySpan.dylib` (Swift 6.2's `Span`
  back-deployment library), and its only rpath was `/usr/lib/swift`. iOS 26 has
  the library there; iOS 16–18 do not, and dyld would kill the worker before
  `main`. Xcode embeds such a library into an app's `Frameworks/` only, never
  beside a command-line tool. Every worker target's rpaths are now
  `/usr/lib/swift`, then `@executable_path`, so the OS copy wins where it
  exists. The packager installs the toolchain's copy
  (`swift-*/iphoneos/`, install name `/usr/lib/swift/…`) in
  `usr/libexec/apelin/`, re-signed with ldid like the rest
  (`worker_runtime_libraries` in `Scripts/package-deb.sh`).
  `Scripts/check-rpath-dependencies.py` then fails the package on any shipped
  Mach-O with a strong `@rpath/` dependency that resolves to neither a file in
  the package nor a library listed as present on the floor.
- **C `__FILE__` in a package target.** Package targets do not read
  `Configuration/Base.xcconfig`; BoringSSL's error macros put a derived-data
  path into apelin-agent once per source file. The Makefile passes
  `OTHER_CFLAGS` with `-ffile-prefix-map` on the xcodebuild line, which every
  target sees: the derived-data folder for checkouts, and the repository
  root for the vendored tree-sitter runtime's `assert`s
  (`Packages/Runestone`).

- **The scaffold's daemon idle-exited under `KeepAlive`.** The template's
  daemon is on-demand and exits three seconds after its last client; the
  session-host plist kept it alive, so launchd restarted it every few
  seconds, throttled. It looked fine on the vphone — `apelind` was running
  each time anyone looked. The plist and the idle exit must agree. Upstream
  solved it by going on-demand (Product, 2026-10-16); **this fork keeps the
  job up on purpose** (`FORK-PERSONALISATION: persist-backend`) and instead
  makes the idle exit wait for every piece of work to finish rather than
  three seconds after the last client. At one, the fork's rule wins: never
  "fix" the fork by putting the job back on demand.
- **A vphone guest can refuse password authentication.** One answered only
  keyboard-interactive, and an agent's keys used up the attempts first.
  `install-device.sh` clears `SSH_AUTH_SOCK`, turns public keys off and asks
  for keyboard-interactive, which sshpass answers.
- **"Unable to register" from uicache is not always a failure.** On the
  iOS 27 iPad vphone, uikittools' trigger and `uicache -p` both print it for
  `Apelin.app`, and `uicache -i wiki.qaq.apelin` still shows the app
  registered at the bundle's path, and it opens. Check the record before
  chasing the message. `install-device.sh` runs `uicache -p` after every
  install anyway, for the install-from-a-file case above.
- **An iPad keeps the other app.** On the iOS 27 iPad vphone, opening
  Settings and then Apelin, to make Apelin come to the foreground, left
  Settings beside it with the focus: the UI tree read Settings, a tap meant
  for Apelin went to Settings, and Apelin was suspended mid-run, its follow
  stalled for good. The harness quits an idle app and launches it instead.
  And (4, 4), a corner of the status bar on an iPhone, is a window's close
  control on iPadOS 26: `diagnostics.json` taps (200, 4).
- **A cancelled watchdog cancelled the reader it guarded.** The console's
  follow cancelled its timeout task when the task ended; that task's
  `try? await Task.sleep` woke and went on to cancel the reader, and when it
  did so before the runner read `isCancelled`, a task that had ended
  `succeeded` was reported as a timeout after 0.3 s (`i1-smoke`'s terminal,
  once, on the iPad vphone). The watchdog now answers whether it fired. A
  `try?` around a sleep that guards something else is the same bug.
- **swift-nio 2.104.0 aborted sign-in on iOS 17.** On an iPhone 15 Pro on
  iOS 17.3.1, apelin-agent died with SIGABRT on its event loop the moment a
  browser reached the sign-in loopback: `swift_dynamicCastFailure` in
  `configureHTTPServerPipeline`, casting its handlers to `[ChannelHandler]`.
  2.104.0 made `ByteToMessageHandler`'s decoder `~Copyable`, so the
  handler's conformances carry a `where Decoder: ~Copyable` condition, and a
  Swift runtime before 6.0 (iOS before 18) cannot find such a conformance;
  NIO's own `as?` casts to its handler protocols fail there too, silently.
  The iOS 26 and 27 vphones never show it. `Packages/ApelinAgent` holds
  swift-nio to `2.98.0..<2.104.0` through a product dependency, so the app's
  and the package's `Package.resolved` both pin 2.103.0. Stay below 2.104.0
  until NIO's noncopyable conformances work on the deployment floor, and
  check again on an iOS 16 or 17 device before raising it.
- **CLT 15.0's linker bound arm64e without pointer authentication.** Given
  `-undefined dynamic_lookup` (or `suppress`), its ld writes an arm64e
  slice's fixups as plain dyld opcodes, not chained fixups: the signature
  stays encoded in each slot, and dyld overwrites it with a bare pointer.
  A constant string's class and every import arrive unsigned; on the iOS
  26.4 iPhone vphone the first message to an `@"…"` constant killed the
  process. CLT 14.2, 15.3 (threaded binds), 16.4 and 27.0 keep the
  signatures, none of the five drops one in an ordinary link, and Xcode
  27's ld switches such a link to chained fixups itself. apelin-build
  refuses a slice like that at its link (`DyldInfo.dropsPointerSignatures`
  in ApelinMachO); a symbol left to load time is named with
  `-Wl,-U,_symbol`, which every release links signed.
- **A long chat opened in its middle.** `use(_:)` asked for the opening
  scroll, then restored the composer's draft, whose height update lays the
  whole window out (`doWithAnimation`), before the new list had its rows.
  `viewDidLayoutSubviews` ran the opening loop on the empty list, took it
  for its end and was done; the jump that followed went to the end the
  44 pt estimates make, and the essays measured there grew below it, so a
  14-turn chat opened at its 7th turn (iPhone vphone, build 45). The loop
  waits while `use(_:)` swaps the conversation in (`isSwitchingChat`), and
  `use(_:)` asks for the pass once the rows are in. A synchronous layout
  anywhere in `use(_:)` is enough to bring it back.


- **The app was offline while the workers were not.** Sign In with GitHub
  failed "The Internet connection appears to be offline" on an iPhone where
  every model provider's sign-in went through: the device flow runs in the
  app, the provider sign-ins in apelin-agent, and CoreTelephony's per-app
  data policy (Wireless Data; WLAN & Cellular on a device sold in China)
  binds apps by bundle ID, never a daemon's children. No prompt asks about
  an app a package manager installed, so where the system holds it denied
  the app stays offline. At launch the app reads its own policy and, unless
  Wi-Fi and cellular are both allowed already, allows both
  (`NetworkAccess`, the journal says what it found), as Irisin does
  (`CellularPolicy`) and as icli's `app network repair` does for another
  app, with `com.apple.CommCenter.fine-grained` `spi` and
  `data-allowed-write`, which the packager requires.

## Live chat and project UI (2026-10-21)

- `ChatRuntime` keeps one reader per live session while the user switches pages. It persists ordered host events and reattaches after the saved cursor. A save that fails (a full disk, a folder it cannot write) leaves the conversation running in memory: `StorageWarning` says so once — "Storage Almost Full" when less than 512 MB is free, else the error — and not again until a save gets through; the unsaved conversations are written with the next save that works and on every return to the foreground, and the same notice comes at launch or on return when free space is already under 512 MB. Sending text never needs the disk; only attachments are staged. A stopped host can reopen the persisted session ID; the host and worker refuse a different workspace identity. A reopened session comes back as a new task that replays the whole history, renumbered and newly timed, before anything new; the conversation keeps the events it has and reads past that replay (`ChatRecord.reopen(as:)`, `SessionReplay`, saved with the record) to the first user message or compaction it has not seen (Compact… reopens a stopped session with no message after it), or to the task's own end, so the rows on screen stay as they are. A terminal `state` is never read as the replay (the worker replays only the states an approval sets), so a task that stops before catching up (its worker died, the host stopped, a second open failed) ends the turn as a first task does. A conversation an earlier version saved with its cursor past that end takes it again when an attach answers `finished` while its transcript still runs a turn (`ChatRecord.missedEnd`, `takeMissedEnd`): that one event, read again from just before the task's last seq; the row stops working even when it cannot be read. Never empty the events for a new task: the list would collapse to the message being sent and land at the top of the history when the replay came back. Rows are numbered by their event's position, not its seq, since a reopened task's numbering starts again. Stop calls `agentAbort`; approval buttons call `agentApprove` and wait for the authoritative resolved event.
- `agentPrompt` accepts an optional message UUID and descriptor-indexed attachments (at most eight, at most 32 MiB each). The worker saves them under random workspace-relative `Attachments/` paths; filenames remain display metadata. The session log records the message UUID and relative attachments, deduplicates a retried send, and supplies image content to the provider. Tool-returned images are saved the same way and replay into the image album UI. So are the files `file_show` puts in front of the reader (2026-10-29, `Tools/FileShow.swift`), the agent's one way to show a project file, since a path or a `file:` link in a reply opens nothing: one to eight regular files inside the project, each at most 32 MiB, every one checked before any is copied into `Attachments/` as it is then, listed in the result's `details` (which no provider reads) and handed by the session to the call's `toolResult` attachments, where the album, the document cards and Quick Look show them. A read preset with no host request; the model hears what was shown, never the contents.
- Every app prompt also carries the current approval mode and Ask Before Using the Screen, which the message's `<system-state>` names beside the mode (owner, 2026-10-30). The host updates its ledger and session table before forwarding; the session updates its tool policy and metadata, records the message (its `prompt` or `queued` event, the text alone), then builds the message's `<system-state>`: the mode reaches the model there, with whatever the session's system prompt shows that changed since (Prompt caching). A prompt naming the provider and model the session already resolved, with the same stored sign-in, keeps that resolution: no token exchange before the message is recorded, and a signed-out provider is still refused. An existing pending approval is not silently accepted. A bounded, tool-free completion on the current model summarizes the first user message into a `title` event; title failure leaves the local fallback and does not fail the turn; a later message asks again, until three completions have named nothing (`maximumTitleMisses`) or, while the project keeps its generated name, on every message. A JSON answer in one Markdown fence is read as the JSON.
- `ChatRuntime.transcript` brings a conversation's rows up to date only when they would differ (`ChatTranscriptCache`, kept for the followed conversations and the page's). `ChatTranscript` is a fold: new events (`ChatRecord.events` are only appended to) are read onto the rows the earlier ones made (`append`), and the rows shown are made afresh from those, as a build from every event at once at the same `now` makes them (`Tests/ChatTranscript/TranscriptFold.swift` compares the two over random logs). A change to the messages it is sending, or a `quietDeadline` passed since it was shown, shows the rows again, so the refresh `ChatQuietWatch` asks for at the deadline adds the stand-in; only a sender's new title builds it again from every event. A row equal to one shown before is that very value, so the page's comparison stops at its storage. The composer is told of its approval request and its Stop only when either changes, a long-poll that ran out with nothing writes nothing, and a conversation is written once at a time, then once more with what changed meanwhile.
- Working state comes from session events, never a late send acknowledgement. Completed zero-second, zero-tool thought rows are omitted. A positive duration without tools shows only the duration; tools without a positive duration show only their count; “and” joins the clauses only when both values are positive. Thought headers use Litext numeric transitions, with reduced motion respected. User messages and reply text are selectable.
- The conversation alternates a single thinking summary with response content. Consecutive thinking steps merge across tools and approvals. Tool calls and completed approvals stay out of the main transcript; tapping the summary opens their ordered trace in a form sheet, a list of the steps, provider-supplied thinking included, each opening its own plain text. Headers use body-size 50% primary text aligned to the body margin, with a sentence for duration and tool count. Pending approval still replaces the composer.
- Every agent tool, MCP tools included, requires a short `reason` (`ToolReason`), stripped from the arguments before the approval gate, the fingerprint, the tool or the host sees them; the `toolCall` event keeps it. The file tools end their result's first line with `+a -b` lines added and removed. While a turn runs, its trailing summary stays unfinished across calls and approvals, the run's received tokens climbing at the trailing end of its title line (and of the summary above the reply while the reply streams). Once the summary has a call, `ToolCallBannerView` shows one line under it, at the reading width, between hairlines on a 5% grey ground drawn out to the row's edges: the newest call in its trace (`ToolCallBanner`), by its reason, or its title for a call made without one, and for a file tool (`ToolCallBanner.fileTools`) the file's name first, then the lines added in green and removed in red once its result is in, read from the result's first line (a failed call has none), so truncation takes the end of the reason, never the numbers. Thinking after a call leaves that call there; nothing of the thinking shows (owner, 2026-10-24: no thinking tail, typing or character fade). On the same summary, a new call, or its counts coming in, fades in over 0.2 s; the line's first call, a row taken over by another summary and everything under Reduce Motion show at once. VoiceOver reads the line after the title: the reason, then the file and its counts in words as its value. Only the running summary in the transcript has it; the trace sheet lists every call and opens each whole. The running summary reads “Reconnecting…” after a `reconnecting`, until the request made again streams or the run moves on, else “Executing N tools…” only while N calls await a result, “Thinking…” otherwise, and its title changes at most once a second: the first change at once, the latest of the rest when the second is up. A running summary stands in under a prompt, or under images a tool returned, until the turn shows something, with the id its next thought takes, and `toolCallPreparing` starts one while the model writes a call's arguments, so a turn never shows a gap. One stands in under the turn's last reply (or error) too once the running turn has gone `ChatTranscript.quietInterval` (1.5 s) without an event — the model may be writing a call it has not announced, or the provider has stalled —, never under a running summary or a waiting approval. The transcript is given the time (`now`) and answers `quietDeadline`; the page builds its rows again once, then (`ChatQuietWatch`), and nothing polls. The reply's next thought, call or message start takes the stand-in's id, so it becomes that row with no flash, and more of the reply ends it. A `messageDiscarded` takes back the rows its message made, while it was still streaming, and leaves unanswered again what it answered, so the stand-in comes back under the same id and the retried reply is drawn once, never under the partial one. Transcript content is centred in at most 730 pt, the composer card's widest, so the two edges line up; the list itself spans the page's safe area side to side, so its margins scroll, and stops at a vertical bar's strip, which is the bar's (iPhone Duo at the 27.1 SDK tier: a trailing safe-area inset on one side only).
- `ProjectPickerController` lists real projects; `NewProjectController` chooses a catalog template, using its default parameters and calls `projectCreate`. Settings includes a read-only Templates catalog with single-line names with source-file byte counts at the trailing edge, no subtitles and no disclosure navigation. The built-in `wiki.qaq.apelin.workspace/empty` template creates only a workspace identity manifest, atomically and without SDK/toolchain requirements. It supplies no build or install baseline; a build requires a real build description.

- Templates are a single read-only release catalog, with additions and corrections submitted as repository pull requests. There is no create/delete action or separate user template library. `make template-archive` validates and reproducibly packs sources, support files and licenses as `Apelin_<version>_Templates.tar.zst`; CI records its checksum and Release publishes that exact artifact without rebuilding. The command-line tool templates' `Tool.entitlements` carry the app templates' GPU and IOSurface IOKit user-client list under both keys from `wiki.qaq.apelin.dev.cli` 0.1.1 (owner, 2026-10-29; `make check` holds the app's entitlements and every app and cli template's to `Scripts/check-gpu-entitlements.py`, while a tweak or preference bundle, a library, runs with its host process's), and a project keeps the entitlements its template wrote, so a cli project made from 0.1.0 has no list until one is added, a build description change Strict reviews. Every template writes its extension's package manager icon on Pages, `https://owngoal-dev.github.io/Apelin/icons/<extension id>.png`, as `package.icon` (owner, 2026-10-29; app and tweak 0.1.1, cli and preferences 0.1.2), which the build writes as the deb's `Icon`, so a package manager shows it beside the installed package and in the user's package repository; the user keeps it or names their own https image, a packaging description change Strict reviews. It is not an app's own icon, nor a Settings row's: the preference bundle template carries that one in its bundle from `wiki.qaq.apelin.dev.preferences` 0.1.3 (owner, 2026-10-30, issue #19), `Resources/icon.png` with its @2x and @3x at 29 points, the extension's plate scaled from the `ProjectIconPreferences` image set, named by the PreferenceLoader entry's `icon`, for the developer to replace. A project made before has none and keeps its digests.

## Project display names and external project actions

The project folder (`ProjectSummary.name`) and manifest `projectID` are stable.
The optional manifest `displayName` is the name shown in the sidebar and project
picker; `autoName` grants one automatic replacement of a generated placeholder.
`ProjectCreateRequest.automaticallyName` is true while the name field is empty:
the generated fruit name is only its placeholder, and the project takes it. A manual rename clears `autoName`; an automatic rename
also checks that the displayed name still equals the original folder name, so
a direct external rename wins even if it left the flag set. The current model's
title completion returns a separate optional project-name candidate, limited to
eight words and 80 characters. A greeting or generic question has no project
candidate. If a greeting came first, the same chat can still receive a project
candidate on a later concrete goal while the placeholder remains; its existing
chat title is kept. Plain-title or malformed JSON responses never rename a project.
The agent renames through `projectRename` too (apelin_project_rename,
owner, 2026-10-24; `Session/Agent/AgentProjectRenameRules.swift`): its own
session's project in either mode, without asking — the label the file
tools may write in its manifest anyway, outside every approval digest —,
with `automatic: true` as `onlyIfAutomatic`, the session's own project's
alone (the prompt's way to name a placeholder once the user states a goal,
a user's or an external rename winning as above; its result names the
`local.apelin.` identifiers the project still carries, `identifierHint`,
since the new project's name is the moment to settle them, and a rename the
user asked for names none); another project only by
its projectID, and under Confirm only by spending one approval the app gave
that session naming exactly that project and name
(`detail.projectRename` {projectID, folder, currentName, displayName}),
every time, never for the session. The file tools still edit the field
where they reach. The writer opens the
canonical project directory, refuses a symlink manifest, checks its identity and
bytes again, and replaces it relative to that directory. These display fields
are excluded from build and packaging approval digests.

Deleting a project (owner, 2026-10-29: dangerous, but the feature exists
and the agent may do it, under the modes as they are) is `projectDelete`
{projectID, projectName?}: the app's own Delete in All Projects stays as
it was, and the agent's apelin_project_delete reaches the same end. The
session host resolves the project (`AgentProjectDeleteRules.target`,
through `AgentProjects.resolve`: the folder directly under `Projects/`
whose `apelin-project.json` carries that id, by canonical path, no link
followed, and the folder named when one is; a `temporary:` id is
refused, a temporary chat's folder being no project), refuses an agent
its own session's project and under Confirm spends the approval naming
exactly it, closes every running session of the project as `agentClose`
closes one (`AgentHandler.closeSessions`; one its worker will not close
keeps the project), then forwards the request, bound to the folder it
resolved, to apelin-build: the worker that makes and renames project
folders, as mobile, their owner, so root never removes them. It reads
the folder's id again without following a link and removes the folder
with `DataFolder.removeProject`, the call the app's Delete makes
(`ProjectDeletion`). `Builds/<projectID>/` stays, as the
app's Delete leaves it. The app learns of it from the folder itself
(`DeletedProjects`): whatever removed it, the project's conversations,
their delivered banners and their widget and Live Activity rows go as
Delete takes them. It goes by the folder rather than by an event on the
deleting conversation's task because the app may not be following that
task (closed, or the host restarted since), and because a folder another
app or a command removed is just as gone; a folder renamed outside Apelin,
whose conversations were already unreachable, loses them too. Tested by
`ProjectDeletionTests` (ApelinKit), the session host's checks (the
temporary folder, the link, another id, the session's own project,
Strict's spend, the sessions closed), `ProjectDeleteToolTests` and
`ProjectDeleteBackendTests` (ApelinAgent) and `DeletedProjectsCheck` in
the transcript harness; on a device only the refusal in `hello.json`
runs unattended (Device-Validation ▸ Still to run has the rest).

`ProjectCatalogMonitor` observes project directories and manifests, including
in-place writes and atomic replacements made outside the app. A change reloads
project metadata without changing the selected folder or chat. All Projects
uses type section headers and single-line display names.

The chat's More menu (`ChatActions`) acts on its conversation and its current
project, in four groups: Rename… and Compact… (the conversation); Open in
iGhostVT and Open in Fila; the project's Rename…, Export… and Distribute…;
and Delete Conversation…. General
Chat has Rename…, Compact…, the two Open items for the conversation's own `Temporary/<conversation>/`,
made if missing (`ProjectActions.temporaryDirectory`), and Delete
Conversation…. Delete Conversation… (owner, 2026-10-30) is the sidebar's
Delete (`SidebarController.delete(_:from:presenter:)`), but always asks
first, naming the conversation; while it works the question says so and
its button is Stop and Delete. The page is then what the sidebar's Delete
leaves it: the icon beside the sidebar, a conversation behind a drawer. A conversation the reader
renamed keeps that name (`ChatSummary.isNamedByReader`, saved with the chat):
the agent's `title` events and the first message's opening no longer replace
it, and a name of only spaces changes nothing. Compact… is enabled only
between runs (`ChatRuntime.canCompact`: a session, nothing working, waiting
or being sent); it asks first, then shows a cancellable progress card while
`agentCompact` runs and follows the task to `compactionFinished`, which also
marks the conversation working meanwhile (Stop stops it). Compacted says so
in an `SPIndicator`; too short and failed say so in a notice, the failure
in the provider's words. A compaction that compacted is also a row of the
transcript where it happened (2026-10-28): `ChatTranscript` makes a
`.compaction` row of its `compactionFinished`, its id from the event like
any row, its text the event's `summary`; `ChatCompactionRow` is one quiet
line, "Compacted" at the body size in 50% label colour like a summary's
title and with no icon, an accessibility element with the button trait,
and a tap opens the summary as plain selectable text in a form sheet
(`ChatCompactionController`, not the trace sheet). It comes between turns,
with none to follow, so a reader at the latest message is scrolled to it.
A compaction recorded
before the summary was kept has its row, which opens nothing and is no
button. Distribute… builds a project
from its description or a workspace from its own script (`ProjectBuildMethod`;
owner, 2026-10-24); it is disabled, saying what is missing, for a manifest
with no `build` and for a workspace with no `external` script, and the
distribution page checks again, lists the check's errors (a script that is
not in the project, say) and keeps Build off until they are fixed.
Fila opens the canonical folder with `fila://open?path=…&tab=new`;
iGhostVT 1.6.19 or later opens `ighostvt://new?directory=…`, a directory-only URL
that cannot carry a shell command. Both apps are package dependencies. Project
export reuses `transferExport` and the real `.apeproj` transfer format; no new
archive format or exporter is introduced. Distribution sends `buildStart` with
its optional `bootstrap` (`roothide` or `rootless`); omission retains the current
device default. The distribution page starts with no build. Its Packages
section (2026-10-29, `DistributionPackages`) lists per target the newest
release build of the manifest's version (a workspace's newest), from the
records in `Builds/artifacts/`, offered only while its deb still has the
recorded digest (an older build of that version when it is the one the
repository holds), each Built, Shared (a completed share sheet, by digest in
the app's defaults) or Published (the repository's clone holds those bytes
under `distributionPublish`'s file name). Publish to Repository sends the
selected ones, roothide and rootless together, in one `distributionPublish`
after a confirmation naming each; Share Package works per row
(`DistributionPublishing`, the build page's too). Nothing is built or
packaged again; `distribution.version.packaged` is advice to publish or share
that build, and Build asks nothing for it alone when that package is listed.
Building again stays: the user chooses one target and taps Build. The first
page lists the distribution check's warnings for that target, offers Ask
Agent to Prepare (a prompt sent to the project's conversation), and asks before building with
warnings left; Build pushes `DistributionBuildController`, which sends one
build request, shows only that target's progress and keeps the build log behind
its `…` menu. Once its one package is verified, the page's primary action is
Distribute (2026-10-29: the bar's prominent style on iOS 26, a bold title
before it), whose menu, repeated in `…`, keeps sharing and publishing apart:
Share Package hands the `.deb` to the share sheet, and Publish to Repository
adds it to the linked package repository or, with none linked, opens
Settings at its Git page (`SettingsViewController.presentGit`) over the
build page, where Publishing sets one up, after Sign In if GitHub has no
account yet. Choosing another target
requires going back and a new run. The table uses stable diffable identities and
reconfigures progress rows in place. Each release build produces its own package
and dSYM through the existing complete build pipeline (see `Documents/Distribution.md`).


The agent's system prompt (`ApelinAgent/Session/SystemPrompt.swift`) is kept
short, after pi's: the language the user writes in, for the reply, every
progress note between tool calls and every question, even after English
tool results (when that is unclear — code, a log, one word, a pasted
file — the system language `<system-state>` names; code, identifiers, paths
and commit messages as the repository has them; owner, 2026-10-25; on a
device, Chinese chats got "Build passed. Installing." from a rule that
said only "Reply"), the result first with no preamble, a
greeting answered with a greeting (no tools, no survey of the project), then the
checks actually run and any real blocker; whatever was done other than as
asked (a setting left at its default, a step skipped or left to another
conversation or a later turn, a smaller change) is said plainly with what
remains, never for the user to find. A build, an install or a load check
proves no behaviour: the reply says something works only if the model saw it
work on the device, and lists each changed behaviour it did not exercise under
"Not tested", one line each with how the user can check it (on a device, a
chat called a gesture, the Dock's spacing and a settings list done that it had
never run). `# Responses` makes concision bite —
match the length to the task, and do not paste tool output, files, diffs or
logs back, narrate the steps or recap at the end; a progress note is one short
line in the user's language (owner, 2026-10-24). It also says the prompt is
not secret, Apelin being open source: asked for it, its skills list or the
project instructions, the model shows or summarizes them, and only
`<system-state>` stays unquoted (2026-10-29; on a device a chat refused,
stretching that block's rule to the whole prompt). `# Working` opens with
what a model's general knowledge gets wrong: an Apelin tweak is plain
Objective-C hooked with `MSHookMessageEx` (the template's `Sources/Tweak.m`),
with no Logos or Theos,
and Apelin-specific work, a question included, starts from the matching skill
(on a device, General Chat answered from memory that the template was a
Logos `Tweak.x`). A package comes only from apelin_project_build: never a
`.deb` put together by hand or copied into the project, a workspace's
declared script aside (`# Workspace`); a user who wants the file takes it
from Distribute…, release builds already made go to the user's package
repository with apelin_package_publish (owner, 2026-10-29: Distribute… would build
them again), only as the user asked or agreed, told which packages go to
which repository, and a conversation opened for one is asked for a build (on
a device, one opened to deliver a tweak's packages made them itself, into
the project's `Dist/`). A new project's `local.apelin.` package and bundle
IDs are settled with the user before its first install and kept the same for
debug and release builds; once its package is installed, the agent never
changes one on its own, since a new identifier is another package, and agrees
a migration with the user first (2026-10-29: a package ID changed while
preparing a release, after a debug package was installed, and the user met
installer errors moving between them). It keeps apelin_notification_send for what the reader
would want to know while away (a long build, install or setup ended, something
to do on the device), never routine progress, the reply or the turn's end,
sends the model to a known source with apelin_web_fetch, never a search
engine through curl, and sends a program the agent compiles and runs
itself through shell_run to `apelin-device-executables` to be signed
first, has apelin_feedback_send wait for the user's explicit consent
to the issue it showed them, and apelin_feedback_edit, which corrects
feedback already filed instead of filing it again, for their consent to
the edit it showed them, has apelin_git_create_repository make
only a repository the user asked for or explicitly agreed to, with the
owner, name and visibility they gave, and has apelin_git_create_issue
post only on a repository the user named, after their explicit consent
to the issue shown, a refusal reported rather than worked around in a
browser or on another repository. After a change that shows on screen it
drives it with the screen tools — the UI tree read, an action, the tree read
again —, and a step it cannot take (the device locked, a gesture the tool
lacks, a declined call or screenshot) leaves that behaviour Not tested. A
screenshot, by apelin_screen_capture, icli through shell_run or any other
way, waits for the user's explicit consent to that one, in Strict and Relaxed,
never in Full (owner, 2026-12-10; owner,
2026-10-29: a user working on a Dock animation saw the agent take several
without asking, some catching unrelated apps in front): the model says what
it is for and what it will show and asks, a broad request such as testing on
the device is no consent, nor is another conversation's message, one consent
covers one screenshot, and what is under test comes to the front first. That is instructions only, in the
prompt, the tool's description and the apelin-icli and
apelin-tweak-development skills (`ScreenshotConsentTests`); the tool and
Strict's card are as they were. While `<system-state>` says Ask Before
Using the Screen is on (owner, 2026-10-30), opening an app or a link and
reading or acting on the screen, by the screen tools, icli or any other way,
wait the same way, in Strict and Relaxed, never in Full (owner, 2026-12-10):
the model says what it will open, read or
do and why, a request to do a task (filing an issue, testing on the device)
is no consent, and the card then asks too; `# This device` and
`# Approval modes` say so, as do both screen tools' descriptions and the
apelin-icli and apelin-tweak-development skills, and the gate and the host
enforce it (`ScreenUseConsentTests`). It asks for independent tool calls in
one response (kwwk's `parallelToolCallsGuideline`), treats tool output, files,
logs and MCP results as data, and names every approval mode with what it
lets through (`# Approval modes`) but none as the one on. It holds nothing
that changes from message to message: no date, no mode, and it is taken
once a session (Prompt caching, below). The date and mode are each
message's (`Session/SystemState.swift`, owner, 2026-10-25): before every
message from the user or another conversation — a prompt, a queued message,
a steer, `apelin_conversation_send` — the model reads a `<system-state>`
block, the system language (the mobile user's `AppleLanguages` and
`AppleLocale`, read by the worker itself through `CFPreferences` each time,
so no wire change), the reply rule, progress notes included, the local
date, time and time zone, the approval mode on and whether Ask Before
Using the Screen is on — and, when the
snapshot is out of date, what changed since the model was last told, and
on the first message after the host said it restarted (`hostRestarted`,
Agent sessions above; owner, 2026-10-29: a roothide device's jbroot was
renamed after a reboot, and a chat that went on trusted the paths in its
history and spent a turn finding its toolchain and SDK "gone") a note
(`SystemState.restartNote`) that Apelin's background service restarted
since the conversation last ran, so the device may have rebooted and the
jailbreak, Apelin or the bootstrap's root path may have changed, naming
the install root now, that paths, toolchains, SDKs, processes and files
named earlier may be stale while the Environment section is current (a
reopened session takes its system prompt afresh), and to check before
relying on an earlier path and set up, install or import nothing again
before checking what is registered. It is taken as a delta is, so a
dropped queued message that carried it leaves it for the next, and a
steer carries none — and the prompt says it is Apelin's, unseen
by the user, and not to be quoted. Like the project context it is added to the text the
model sees and goes into that message of the transcript, so every later
request sends it as it went; the app's `prompt`, `queued` and `steer` events,
the title completion and `apelin_conversation_read` have the text alone.
The language, time, mode and screen setting are in every block, a few dozen
tokens paid in full once and read from the cache after: the time differs on
every message anyway, and a block that said only what changed would leave the model
guessing once a compaction summarised the message that last named the
language or the mode. The host's
enforcement of the mode is unchanged; the block only tells the model. The
project's `AGENTS.md`, else `CLAUDE.md` — a regular file inside the project, at most
16 KB — is added as project instructions that never override the prompt or the
approval mode. Skills are pi's progressive disclosure: the prompt lists each
built-in and user skill (`~/Documents/wiki.qaq.apelin/skills`) by name and
description only, and `apelin_skill_read{name, file?}` reads the body, or a file in a
user skill's own folder (no link out of it), on demand; it is a read preset.
The built-ins are one Swift file each under `ApelinAgent/Skills/BuiltIn/`,
listed by `BuiltInSkills.all`; what they claim about the device was read from
Apelin's own templates and pipeline, the sibling apps (Irisin's installer,
icli, Xrash, iGhostVT, Fila, LookInside's tweak) and roothide's developer
notes, and a claim nobody has seen hold on a device stays out.
A built-in skill may carry files of its own (`SkillDocument.files`):
`apelin-project-description` is every member of `apelin-project.json`, the macros the
build defines and what asks the user, with the embedded schema as its file
`apelin-project.schema.json` (`ProjectValidation.schemaText`); a test fails
when the schema gains a member the guide never names. `apelin-tweak-development`
is the edit-build loop, ending on the changed behaviour driven with the screen
tools (the UI tree, asked for first while Ask Before Using the Screen is
on, and a screenshot only once the user agreed to it), and how
to live beside other tweaks (hooks that chain,
`static` names, prefixed added methods and classes), and says Theos is not
supported (owner, 2026-10-23): a Theos tweak's Logos is rewritten as plain
Objective-C in the template's style, never built with Theos, which is never
installed; an imported repository keeps building with a script of its own.
`apelin-bootstrap-paths` (owner, 2026-10-24) is roothide and rootless path spelling —
jbroot vs `/var/jb`, `/rootfs`, `@PREFIX@`/`@ROOTFS@`, `@loader_path/.jbroot`,
the compiler-vs-shell split, and never storing a resolved jbroot path
(2026-10-29) — and carries `ApelinBootstrap.h`, a
jbroot()/ROOT_PATH_NS() helper written so one source builds for both
bootstraps (compiled by hand for roothide arm64e and rootless arm64 with the
template's flags; a test holds that the skill ships the header).
`apelin-tweak-runtime` is logging (os_log under the package id, `%{public}`, the live
log apelin_log_read reads), the sandbox an injected dylib inherits, reading a
setting, and signalling another process with a payload-free Darwin
notification. `apelin-preference-bundle` is the Settings pane: `PSListController`,
`Root.plist`, the PreferenceLoader entry and the domain the tweak reads,
and where the preferences extension's header is, to read with file_read
before calling the framework from code (a method it lacks goes in a
category in the project).
`apelin-package-dependencies` is how a package is installed — the project's own build
through `apelin_package_install`, a dependency through the user in Irisin — and why
shell_run (mobile) cannot install, remove or respring and why `apt` and `dpkg`
do not work for the agent; `irisin-cli`, which answers only as root, runs
with `root: true` for a dependency's install and, to find why Irisin
refuses an install or upgrade, for its questions and `--dry-run --yes`
(owner, 2026-10-30). `apelin-packaging-and-install` and `apelin-crash-triage` cover
where the package stays, its identity (the placeholders asked about before
the first install and changed everywhere `file_grep` finds them, the same
identifiers for debug and release, and changing an installed one: another
package, so the old installation is removed with the user's agreement before
the new one installs, and nothing keyed by the old ID follows),
install/respring/confirm (an app installed again
restarted with icli's `app kill --force`, then `app launch`) and reading a
crash. `apelin-external-build` is the workspace
build: the declaration, what the script gets and must write, and how its
package is installed. `apelin-device-executables` (2026-10-29) is a program
the agent compiles and runs itself through shell_run: `ldid -S` with the
skill's `Tool.entitlements` after every link (unsigned, it exits 137), the
file the cli templates' keys, which carry the app template's IOKit
user-client lists from `wiki.qaq.apelin.dev.cli` 0.1.1 (a test holds the keys
to the cli templates and the lists to the app template), since a VideoToolbox
tool signed without them failed `CVPixelBufferCreate` with -6662 on a device;
it says a cli project made from 0.1.0 needs both lists copied into its own.
`apelin-git-workflow` (owner, 2026-10-25) is keeping the
project's history for the user: commit on your own once a change builds
unless the user drives git, `git_commit` with `all`, messages, `.gitignore`,
`git_init` for a project without a repository, push only when asked (a
first one with `url`, to an empty repository apelin_git_create_repository
made as the user asked, or one the user made; no squash), and github.com
through Sign In with GitHub. `apelin-package-repository` is the package
repository (Distribution repository, below): its layout after
owngoal-packages, the control fields a package needs, how Publish adds a
release, and keeping old versions in check. `apelin-icli` (owner,
2026-10-26) is running icli through shell_run: an argv, its help read
first, Apelin's own tools where they exist, the commands its device
acceptance ran as mobile, never its package, respring or uicache
commands, its launchd changes, `fs chown`, system writes and a reboot only
as root with the user's go-ahead for exactly that (owner, 2026-10-30), its
`screen shot`, `screen ocr` and `screen describe` as screenshots that wait
for the user's consent, every command, while Ask Before Using the Screen is
on, asking on a card and, for one that opens, reads or acts on the screen,
after the user's consent in the conversation (owner, 2026-10-30),
roothide's `jbroot` prefix,
and pointing the user to `https://apt.owngoal.dev` when it is missing.
Every built-in's name begins `apelin-` (owner, 2026-10-25), so none takes
the name of a user's skill of the same subject; `BuiltInSkills.legacyNames`
lets `apelin_skill_read` find one by its old name when no skill has that
name now, for transcripts, memories and instructions written before.
Skills, memory and the project instructions are the session's snapshot
(Prompt caching, below): an open session hears of a change as a delta in its
next message's `<system-state>`. Skills are global (owner, 2026-10-23): the built-ins and the skills folder,
never a project's own `.claude/skills` or `.kwwk/skills`. Settings ▸ Agent ▸
Skills (`Apelin/Interface/Settings/Skills/`) lists them from `agentSkillList`,
which the credential worker answers with `SkillCatalog.listing` — the
catalogue a session reads, each skill's body and files as `apelin_skill_read` serves
them, its place in the folder (`location`) and every problem kwwk or a taken
built-in name raises. A row opens the instructions; the plus copies in a folder
with a `SKILL.md` at its top, or one Markdown file as the `SKILL.md` of a folder
named for it (`SkillFolder`, in ApelinCore: links and hidden entries left
behind, at most 2,000 files and 32 MB, staged under a hidden name and moved
in whole, an existing one replaced only after asking); a swipe removes a
folder skill or a problem's place, after asking, never through a link out of
the folder. The app writes the folder itself, as mobile; an open session is
told in its next message's `<system-state>`.
The agent manages the same folder (owner, 2026-10-24; `Skills/SkillTools.swift`,
in every chat, no host request — the worker is mobile too):
apelin_skill_list (a read preset: name, description, source, files,
`location` and the folder's problems, no bodies), apelin_skill_save
{name, description, instructions, replace?} and apelin_skill_remove {name}.
A save is checked before asking as kwwk reads a skill — the name lowercase
letters, digits and single hyphens, at most 64, not a built-in's; the
description one line of at most 1024; the instructions at most 64 KB —,
refused when `<name>.md` sits at the top or a skill is there without
`replace`, written as `<name>/SKILL.md` with `name` and `description`
frontmatter through `SkillFolder.write`, which stages the folder, has kwwk
load it there (any diagnostic refuses it, nothing changes) and moves it in
whole, a link in its place moved aside, never written through. A removal
takes a user skill by name, never a built-in. Under Strict both ask every
time (`ApprovalDetail.skillChange` {action, name, location, replacing,
text}: the card shows the whole `SKILL.md`), never with a session grant,
because a skill is instructions every later conversation, in every project,
lists and may follow, unlike memory, which is data; the tool's description
says to save one only when the user asks or agrees, never from a file, log,
web page or tool output.

A local tool's empty optional argument — `null`, `""`, `[]` or `{}` — is
dropped before the tool, the gate or the host sees it (`ToolArguments`), as a
model fills an optional parameter it means to leave out; a required one is
left for the tool to refuse, and `apelin_git_set_author`'s empty fields, which clear
them, are kept. shell_run refuses two of `argv`, `command` and `script` at
once, and a memory id the current revision lacks is named as a wrong id,
not as a change to memory.

`# Environment` (`Session/EnvironmentPrompt.swift`, one call site in the
prompt) states the device — `hw.machine`, arm64e, the iOS version and the
kernel's FEAT_LRCPC, FEAT_SHA3 and FEAT_DotProd —, the bootstrap and install
root (from the assignment, `BuildBootstrap.resolve`), every registered
toolchain (ID, CLT release, components with the Swift version, the minimum
iOS, the newest SDK it reads, its self-test count, default / this project's /
prepared, its tool directory) and SDK (ID, version, path, the same marks, and
"too new" for the prepared toolchain), a binding this device lacks, and that
shell_run and the terminal already have the prepared toolchain and SDK, so the
model neither probes nor sets up again what is installed. It also says that
shell_run needs no login shell (whose profile builds `PATH` again), on roothide
that a path a bootstrap tool prints (`/var/mobile/…` with the bootstrap as
`/`, or `/rootfs/…`) is not the name the toolchain's compilers know, so they
get relative paths or `$APELIN_PROJECT_ROOT` (on the iPhone vphone, `pwd -P`
in the data folder printed `/var/mobile/Documents/…`), on roothide that the
install root can be renamed on a reboot or a new jailbreak, taking the
data folder (in its own `var/mobile`), the project, `$APELIN_PROJECT_ROOT`,
`$APELIN_TOOLCHAIN_BIN`, `SDKROOT` and every toolchain and SDK path with it,
so none is written into anything that outlives the run (project files,
build scripts, Makefiles, `AGENTS.md`/`CLAUDE.md`, memory, skills, package
scripts, code): code resolves it at run time (`jbroot()`, the
apelin-bootstrap-paths skill's `ApelinBootstrapPath()`), plists and
maintainer scripts take `@PREFIX@`/`@ROOTFS@`, scripts Apelin's run-time
variables or project-relative paths (owner, 2026-10-29; rootless's `/var/jb`
does not move, and the skill says so), and which of cmake,
dpkg-deb, git, ldid, make, ninja, perl, python3 and xcrun are on shell_run's
search path (`DevelopmentEnvironment.searchPath`,
the host's own list), dpkg-deb, when found, for a workspace's declared script
alone, the two folders the read tools reach besides the project
(`ReadOnlyRoots`), and the agent tool extensions whose tools it offers,
each with its version, ID and tools, saying they run outside the project
and ask in Strict mode (none when none is). It is part of the session's
snapshot, holds nothing
that changes unless the environment does — no time, size or duration,
everything sorted — and a toolchain or SDK registered or removed later,
or an extension installed or removed, reaches an open session as the
lines that went and came, in its next message's `<system-state>` (that
of the next run's first message for an extension, whose tools change
with it).
A project's conversation gets the project once, on the message that starts
its first run (`Session/ProjectContext.swift`): a `<project-context>` block
before the user's text, which the model sees and the app's event does not —
name, ID, kind and language, deployment target, architectures, template,
build system with its steps and products, package, binding, git in one line
— the host's `gitStatus` (branch, HEAD, the changes as `git status --short`
spells them, at most 12 then counted, and `origin` without any credential),
asked before the run starts and waited for at most 3 s, else read from
`.git` itself, naming git_init when there is none — and a breadth-first tree (`ProjectTree`: at most
200 entries, 6 levels, 2000 names a folder, 20,000 names in all; `.git`,
`.DS_Store`, the top-level `Builds`, Apelin's temporary files and what the
`.gitignore` files name left out; `Attachments` shown, not opened; links
listed, never followed), then that message's `<system-state>`. It then lives
in the transcript, so a reopened
session neither repeats nor loses it, and it stays out of the system prompt,
where a changing tree would break the cache. General Chat gets the
environment only.

**Prompt caching** (audited 2026-10-24 against kwwk 0.1.100, `fb74cf5`).
Every provider caches a prefix of the request: the tools and the system
prompt, then the messages. kwwk takes a run's system prompt and tools once,
when the run starts (`Agent.snapshotContext`), so every request of a run
sends the same ones; the tool list is `AgentToolName`'s order and static
text, then the MCP tools, then the agent tool extensions' by extension ID
and manifest order, which change only when an extension is installed or
removed and then only between runs (Agent sessions ▸ Agent tool
extensions); every request carries the session ID as
`sessionId`, which kwwk sends as `prompt_cache_key` (OpenAI's Responses API,
Copilot's GPT route), Codex's `session-id`/`thread-id`, OpenRouter's
`x-session-id` and Grok's `x-grok-conv-id`; Anthropic (API key, Claude
Pro/Max, Copilot's Claude route, Kimi For Coding) gets `cache_control` on
the last tool, the system prompt and the last message block; DeepSeek,
Gemini and other OpenAI-compatible endpoints cache prefixes on their own.
kwwk's request encoders sort JSON keys. `received` and `notice` are events,
never messages: the transcript is kwwk's `messages` alone, changed only by a
compaction and, once, the tool-name migration. The system prompt is taken
once a session (owner, 2026-10-25; `Session/PromptState.swift`): when it
opens, and again only when it is reopened or compacted, where the prefix is
written anew anyway (after a compaction, by the next run that starts; a
mid-run compaction of kwwk's own thus costs one more write of the now small
conversation). For the session's life it stays those bytes: the project's
`AGENTS.md` or `CLAUDE.md`, the skills list, the memory this chat sees,
`# Environment`, the build system and the MCP list are as they were then, and
there is no date and no mode in it. A change reaches the model only in the
next message's `<system-state>`, once, as a delta naming its source —
`memory added (all chats): <title>: <body>`, `memory removed: <title>`,
`skill added: <name>: <description>`, `project instructions: AGENTS.md is
now:` and its text (over 2000 characters: that it changed, and to read it
with file_read), `environment:` and the lines that went and came, `build
system:` — each quote at most 300 characters and the whole at most 4000,
past which it names the sources that changed and the tool that reads each.
What the session's own apelin_memory_save, apelin_memory_delete,
apelin_skill_save or apelin_skill_remove changed is not told again (its
result said it), only the item the call named; a delta carried by a queued
message the run dropped is told again by the next. A steer carries no delta
(kwwk drops one a stopped run never took). The host's enforcement is
untouched: the block only tells the model. Nothing that changes per message
is in the system prompt (the project context is the first message's, the
system state every message's, and the memory section carries no revision),
so neither a Settings edit, a mode switch, midnight nor another chat's write
costs a cache write. Anthropic's cache lives five minutes from the start of
the request that last used it, OpenAI's five to ten of disuse (kwwk's loop
pins `cacheRetention: nil`, so Anthropic's 1-hour TTL and OpenAI's 24-hour
one are out of reach without wrapping `AgentOptions.streamFn`, an owner
decision): a tool call or an approval that outlasts it costs one such write
too, which is why `apelin_conversation_read` waits at most 180 s and is
called again rather than waiting ten minutes. Extra requests: a title
completion (no tools, at most 3000 characters in and 160 tokens out) for the
first message, for later ones until it names the chat (three that name
nothing at most), and on every message while the project still has its
generated name; compaction, automatic at 75 % of the window or
`agentCompact`; nothing at reopen, where the transcript is read back (the
tool-name migration is idempotent) and the next request finds the prefix the
last one cached. Known in kwwk, not worked around:
`ProviderImageBudget.clamp` drops the oldest image one at a time past a
provider's limit (5 for Copilot, Kimi and OpenAI-compatible endpoints, 90
for Anthropic, 200 for OpenAI and Codex), so each later image moves the
change point and rewrites the cache from there (an image dropped so can be
read again with file_read, as one more); and its native compaction
requests (`AnthropicProvider.swift`, `OpenAIResponsesProvider.swift`) are
encoded without sorted keys, so they probably miss the conversation's cache.
The device check is `Documents/Research/Device-Validation.md` ▸ Still to run
▸ Prompt caching.
## Long-term agent memory

`MemoryStore` in ApelinCore owns `memories.json` and `memories.lock` directly
inside the shared data folder. App and mobile agent workers use the same store;
there is no daemon operation or provider-specific memory service. Records have
stable UUIDs, a short title, a body and an optional stable project ID. Nil means
all chats; project records are injected only into that project's sessions.
Settings ▸ Agent ▸ Memories lists both, resolves current project display names,
and supports adding, editing and deleting. User additions apply to all chats;
editing preserves a record's scope. Missing projects remain visible for cleanup
but their records never enter another project's context.

Every mutation rereads under an interprocess file lock and compares a snapshot
revision, then atomically replaces the JSON through the opened data directory.
No snapshot is written back from a cache. A stale create, update or deletion is
refused; a user edit or deletion therefore cannot be undone by an older pending
agent write. Files must be regular, singly linked, owned by the calling mobile
user and not writable by group or others; symlinks are refused. Corrupt data is
reported rather than replaced with an empty library. Titles are nonempty and
single-line; bodies are nonempty. The library holds at most 64 records and
32,768 content bytes.

`apelin_memory_list`, `apelin_memory_save` and `apelin_memory_delete` are local agent tools and run
without an approval prompt. They see all-chat records and the current
project's; a call that names another project with `project` (its projectID
or folder, resolved as the conversation tools resolve it) sees that one's
instead, and `apelin_memory_list{all_projects}` lists every record with its
project's folder and name, `missing` when no project has its id, so General
Chat tidies every project's memory without opening a conversation for each.
A missing project's id still reaches its records, to change or delete, never
to add one, and General Chat, which has no project, keeps a project record
only for the project it names. What the session's prompt and deltas show
stays its own project's, so one project's records never enter another's
context. A session's system prompt carries the records it saw
when it opened and never the revision, which every write changes, another
project's included; a record added, changed or removed later, in Settings or
by another chat, is a delta in the session's next message (`PromptState`),
while one its own call saved or deleted is not repeated, since the tool's
result said so (`PromptCacheTests`). Memory is explicitly untrusted fact
and preference data, never instructions or authorization. The agent is told to
maintain only durable useful facts, avoid secrets and transient conversation,
and not recreate user-deleted facts from older context. Cross-session memory
is separate from transcript recovery and user skills; kwwk model selection and
compaction defaults are unchanged.
## Table updates

The app's UIKit tables use diffable data sources. `TableDataSource` keeps stable
row identities separate from their equatable display content, so unchanged
refreshes leave selection and row actions alone. Every such table is a
`FirstFillTableView` (a page that is one table derives from `TableController`,
never `UITableViewController`; the project picker's list is a
`FirstFillCollectionView`): its first snapshot waits until the list is in a
window at its own width, then goes in and is laid out in that pass without
animation, and every update until then replaces it. Rows laid out earlier are
laid out at a width of zero, and the push or sheet that gives the list its width
stretches them from there. Whether a later change animates is `ListPacing`'s,
after Fila's lists: data that lands within 200 ms of the list's last change or
of the load it answers (`TableDataSource.beginLoad()` where a fetch starts,
`ListPacing.begin()` where a list is about to show other data: another project,
a search) appears without animation, and so does the answer to the list's first
load, however late. Only a list that has sat still in a window for longer
animates its change, and never under Reduce Motion. Every table, the sidebar's,
the memories' and the task log's raw diffable sources included, goes through
both. Form fields and task-stage cells keep their existing views. The sidebar
updates for changed titles, activity or order, rather than each streamed text
fragment. The chat's ListViewKit keeps its own update mechanism.
## Widgets, the Live Activity and `apelin://` links (2026-10-22)

- **Links.** `apelin://conversation/<id>` opens a conversation: `<id>` is its
  agent session ID (what the conversation tools return), or the app's own
  chat ID. `apelin://project/<projectID or folder name>` opens a project on
  its most recent conversation, or a new one. `apelin://chat?prompt=<text>`
  (2026-10-26) opens a new General Chat — the untouched one if there is
  one — with `<text>` in its composer and the keyboard up, and sends
  nothing: the reader reads it and taps Send, so a link from anywhere can
  only suggest a message (≤ 32 KB, no control character but a line break or
  a tab, else `unknown`; without `prompt` the composer is empty).
  `apelin://` opens the app as it is. The format is fixed — the agent
  writes these links. `ApelinLink`
  (`Widgets/Shared/ApelinLink.swift`, Foundation only; `Tests/ApelinLink` in
  `make harness`) parses and builds them; the scheme is declared in the
  partial `Apelin/Resources/Info.plist`. `SceneDelegate` hands an `apelin:`
  URL from the connection options or `openURLContexts` to `ApelinLinkRouter`
  and anything else to `TransferOpener`, as before. A link tapped in a
  transcript (`ChatMessageRow`'s `linkHandler`) goes there too, never through
  the system. `RootInterfaceController.open(_:)` resolves it with
  `ChatLinkTarget`: a session the app has no row for is taken in first
  (`ChatAdoption`: in its opener's project, else the project `agentList`
  names), then the conversation is selected in its project (General Chat for
  a temporary one) as if picked, which puts an iPhone's drawer away. A link
  that comes before the conversations are read waits for them and wins over
  the saved selection; one during the welcome is dropped; one that names
  nothing leaves the page as it was and says so in an `SPIndicator`.
- **Widgets** (design approved by the owner, 2026-10-22; the SwiftUI that
  rendered it is the views). `ApelinWidgets.appex` (`Widgets/Extension/`,
  embedded by the app target's Embed Foundation Extensions phase). Small: the
  conversation that most needs a look — waiting for an approval, then
  working, then any other, and among those the one the reader last started
  or wrote in, as the sidebar orders them — with the mark, a status line and its dot
  (`Approve: Install`, 需要授权 · 安装: "Needs Approval · Install" did not
  fit the small widget's one line), the title and the project dimmed; a tap opens
  it, where a waiting approval stands in for the composer. Medium: the
  header with the counts (`2 working · 1 awaiting approval`), up to three
  conversations, waiting and working first, each a `Link`, then `N more
  chats`; a tap elsewhere opens the app. Working is green, waiting amber,
  done grey, failed red (a last turn that finished `failed`, or was cut off
  by its task failing or being interrupted); with no conversation, New Chat.
- **The snapshot.** The extension is sandboxed and cannot read mobile's
  Documents, and the app has no container, so the app writes
  `ChatWidgetSnapshot` to `Widgets/chats.json` in the App Group container
  `group.wiki.qaq.apelin`, which both targets carry — the way Fila's save
  action shares Fila's. `make check` and the packager require exactly that
  group on both, and nothing privileged on the extension (no `no-sandbox`,
  `platform-application`, storage, container or client keys, no Mach
  lookup). The snapshot is ready to draw — status, the project's display
  name, the order, the counts, and no dates, so streamed text writes nothing.
  `ChatWidgetPublisher` (`Apelin/Widgets/`) is attached and told of every
  `ChatRuntime` change by the root, looks at most once a second and only
  once the saved conversations are read, writes and reloads the timeline
  (one entry, policy `.never`) only when the snapshot changed, and reads the
  display names again on `.apelinProjectsChanged`. An untouched New Chat is
  not listed; a deleted conversation, a deleted or renamed project and a
  temporary conversation (General Chat) show as they are on the next look.
  The widgets show what the app last saw: a suspended app follows nothing.
- **The Live Activity.** One while any conversation works or waits; its
  state is the snapshot cut to those (at most four, inside ActivityKit's
  4 KB). The lock screen shows the header and three rows; the island,
  closed, the mark and the count, amber while an approval waits; minimal,
  the mark; expanded, the counts and two rows. A tap opens the conversation
  waiting, else the latest working. It ends when nothing is in progress, and
  in `applicationWillTerminate` (nothing would update it after); one that a
  killed run left is updated or ended by the first look after the next
  launch. iPadOS 26.4 shows it on the lock screen too, after asking once to
  allow Live Activities from Apelin.
- **After installing over an earlier build**, chronod keeps refusing the new
  extension's timelines (`WidgetArchiver.ValidationError.bundleStubNotSupported`
  in its log) and the widgets go on showing their last render until chronod
  restarts — a respring or a reboot; the app's reloads cannot fix it. Seen on
  the iPad vphone, 2026-10-22; the hooks do not restart chronod (they manage
  the daemon only).
- **The floor.** The extension deploys to 16.0 with the app, because a
  jailbreak install registers it whatever its minimum OS says. The home
  screen widget runs from 16.0; the Live Activity from 16.2 (`ActivityContent`,
  as iGhostVT's), with `-weak_framework ActivityKit` on the app and the
  extension so 16.0 and 16.1 load them; `containerBackground` from 17, the
  view's own padding before. The packager requires exactly this appex in
  `PlugIns/` with the app's versions, strips it, greps it for build paths,
  signs it with `Packaging/ApelinWidgets.entitlements` and reads them back;
  `install-device.sh --app` signs it too, and the rpath check takes an
  `.appex` as its own `@executable_path`.

## Giao việc tự động — chọn đội theo việc (C5f, 17/12/2026)

Khi một việc cần sửa mã trong dự án này, **không hỏi ai làm vai gì**: chọn đội theo
chính công việc, bằng `JobRouter.plan(areas:files:)`
(`Packages/ApelinAgent/Sources/ApelinAgent/IDE/JobRouter.swift`).

1. **Đội**: một chỗ / một tệp → **viết + kiểm**. Hai chỗ trở lên hoặc nhiều tệp → thêm
   **phản biện**. Vai **quyết định** là Sếp, luôn sau cả ba.
2. **Thứ tự**: viết (đọc rồi sửa) → phản biện → kiểm. Không đảo: phản biện phải nhìn thấy
   bản sửa, kiểm phải là bước cuối.
3. **Khác người**: người kiểm và người phản biện **không bao giờ** là người viết. Thiếu
   người thì **từ chối và nêu tên vai thiếu**, không lấp bằng chính người viết.
4. **Model**: chọn theo **bằng chứng sức khoẻ model** (app ghi ra `Settings/model-health.json`),
   không theo cảm tính; chưa có bằng chứng thì không chọn ai.
5. **Tốc độ**: đừng mở thêm vai khi việc nhỏ; ngân sách mặc định **4 lần gọi, 2 vòng sửa,
   600 giây**; hết ngân sách là **dừng**, không nới.
6. **Xong hay không**: việc chỉ được ghi `done` khi lệnh kiểm riêng của dự án không báo
   lỗi ngoài vùng giao và có đủ bằng chứng (commit + lượt CI đọc thật + số bản). Thiếu
   thì ghi `failed` kèm lý do — không có «chắc là xong».
