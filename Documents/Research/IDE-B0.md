# IDE B0 — C0 evidence and C1a ownership

FORK-PERSONALISATION: IDE baseline and safe backup slice (owner, 2026-12-13).

## Environment and measurement contract

2026-12-13, iPhone10,6 / iOS16.6 rootless; checkout `879ec4` initially clean.
`swiftc --version`: Swift5.9.2 arm64-apple-ios16.0. Direct invocation, no compiler search.
`command -v xcodebuild`: absent. The package requires Swift tools6.1 and KWWK; an isolated
source harness is NOT the package tests or an app build. CI is the real Xcode builder.
`sh Scripts/check-checklist.sh CHECKLIST.md`: 51/51 ticked.

`icli app info wiki.qaq.apelin`: on-disk app0.4.177/build88; checkout0.4.177/build361.
`icli proc list --filter apelin`, then `ps -p ... -o pid=,lstart=,comm=`:
app started06:36, proxy/session00:56, current worker08:37 local. In-memory binary versions
are **unknown**, not inferred from disk. No process was restarted. Older Gửi ngay handoff
is preserved, not declared resolved by these observations.

B0 version1, planned3 repetitions/task, timeout90s/native phase; live model budget0 calls,
0 tokens authorized for this benchmark, no paid network. AI cost/latency **unknown**.
All destructive cases use `Attachments/IDE-B0/`, never live app data. CLI tests/native
fixtures below are not an AI benchmark; no success or latency claim about a model.
Safety threshold chosen before patch: all executed backup integrity/provenance cases pass,
no source write after failed backup, UTF-8 bytes preserved. Runtime100% safety, no averaging
away a failed case. Native fixture timeout90s; no performance improvement threshold is
claimed with n=3. Live agent/p50/p95 thresholds remain blocked pending an approved live
measurement configuration. No provider configuration or key is read/copied.

## Closed task/oracle manifest (B0-v1)

All rows planned n=3. `blocked` remains in denominator; partial tests never upgrade the
entire task. Fixture identity: `SHA256(contents)` in native result records; task/oracle
versionB0-v1. Native oracle hash `bf1b7f277c6e83a2b237955170e6e276f76ff3fc06eff575e736d830c5f49c05`.
Timeout90s/task, local mock/native only; live provider `none`; permission mobile/project-only.
Holdout is separate from this visible regression oracle and is still pending independent review.

| ID | Fixed input / independent oracle | Baseline | Evidence / exact blocker |
|---|---|---|---|
| B01 | Duplicate `def target` with a nested shadow; labelled declaration/text-ref vs resolved-call sets must match | blocked | Existing Python parser/refs audited; no semantic resolver/live task run yet. Regex is textual, not semantic. |
| B02 | UTF-8 token cũ→mới, newline/mode unchanged; compare expected bytes and stat | pass, n=1 tool subcase; full3-run budget pending | file_create→file_edit expected hash; diff only token. Native backup byte-roundtrip3/3, not a file-edit benchmark. Mode check pending, so full B02 still runtime-pending. |
| B03 | Barrier inject competing writer before and after final check; latest external bytes must survive with conflict | blocked | Stale pre-call hash correctly refused by file_edit; final check→rename barrier not exercised, cannot count CAS pass. |
| B04 | Corrupt manifest `not-json`, backup directory-as-file, ENOSPC and interruption checkpoints; reject or retain old/new complete | FAIL | Actual FileBackups corrupt-manifest3/3 failed: invalid manifest overwritten. Disk-full/process interruption not injected; no real disk filled. |
| B05 | Copy bytes tampered, backup from another path, target revision changed; restore must reject and keep target | FAIL | Native tampered-copy3/3 accepted; installed file_revert actually restored token.py backup into other.py. Fixture only. Revision guard/race remain pending. |
| B06 | Syntax-error fixture with expected path/line/revision; crash/dSYM UUID mismatch must refuse | blocked | Need diagnostics/editor adapter and matching fixture dSYM; code presence is not a run. |
| B07 | Fake memory created then user delete, stale save/new instance must refuse; edited/deleted source must be stale | blocked | MemoryStore revision/deletion tests exist, not run here; no automatic source provenance demonstrated. No real memory deleted for test. |
| B08 | Locked failing fixture plus sealed independent holdout; writer cannot edit oracle, max2 attempts | blocked | Native oracle rejects old implementation, but generic agent verifier/holdout loop not exercised. |
| B09 | Denied/pending fake operation across isolated host relaunch; no action/grant resurrection | blocked | No restart authorized; TaskResume/ApprovalLedger audit only. Pending digest persisted before relay needs crash-window test. |
| B10 | Mock429 then a disallowed paid fallback; assert zero calls outside allowlist and bounded budget | blocked | Existing retry/key/model tests do not establish new task/data/cost router. No live call authorized/configured. |
| B11 | Counter side effect, drop ACK, query before retry; counter exactly1 or unknown, no replay | blocked | BackgroundJobs RAM-only; Windows job CLI/heartbeat issues static evidence, no real Windows/disconnect scenario in this run. |
| B12 | Wrong commit/checksum CI/Windows result fixture; oracle refuses both, never installs | blocked | CI path/read access verified; no artifact-verifier integration exercised yet; Windows never treated as iOS builder. |

Summary at C0 cut: 0 **full** tasks passed, 2 failed, 10 not fully verified (B02 partial pass,
9 other blocked). Do not report 1/12 as a completed B02: mode and n are incomplete.
Executed native subcases:3/9 pass (UTF-8 backup roundtrip),6/9 fail. Live file tools:
UTF-8 edit pass, stale revision refusal pass, cross-file restore fail. These heterogeneous
subcases are not a task-success percentage. AI cost unknown, AI latency unknown.

## Raw evidence retained, secret-free

`python3 Scripts/ide-baseline.py --label before-fixed-harness` compiled actual
FileBackups.swift (only Swift5.9 trailing-comma normalization), signed it with ldid,
then ran it on three new fixture directories. Unrelated ProjectName/data-root types are
stubs; storage/backup implementation is the production source, not a Python reimplementation.
Source SHA256 `61abe2e6ed1d0412d6cacb01e38e6a16ad39ea972096e269866a168b768212ca`.
Full transient record: `Attachments/IDE-B0/before-fixed-harness-1797126257800212000/result.json`.
Build9.729s exit0, sign0.597s exit0, oracle0.386s exit1. First infrastructure attempt
failed compilation (`try` in boolean autoclosure); oracle syntax fixed before baseline,
not counted as a product failure or a self-repair round.

| Case | trial1 ms/pass | trial2 ms/pass | trial3 ms/pass |
|---|---|---|---|
| B04 corrupt manifest | 18.533/false | 15.158/false | 6.106/false |
| B05 tampered copy | 1.438/false | 1.535/false | 1.456/false |
| B02 backup UTF-8/CRLF roundtrip only | true | true | true |

Installed tool trace: created token.py hash
`6a55070aa15fc75352551718d8fd36c22a6ddb9bad89f0f7bcdaad11df8d93f0`; edited to
`a46a469fd6518e4d6cb5c7e1248c8bbbedf4280bb6a290571406899531583204` with one-token diff.
Repeating with original expected hash refused. Created other.py hash
`0544f512619ef1a3efaa2a3d2160f2094c4bcbc6a7c1b801f6422315b47d1995`; file_revert with
backup `1797126127218-26823013276f10cc-6a55070aa15fc753-token.py` incorrectly replaced other.py
with token.py bytes, hash6a55070…; this is a reproduced provenance defect.

## Capability map (source audit, NOT runtime proof)

| Flow | Caller → implementation → persistence → tests | Decision |
|---|---|---|
| project write/edit | ToolRunner dispatch802→ProjectFileTools37/68→ScopedRoot.commit214, FileBackups48→FileBackupTests | extend; backup error swallowed, duplicate edit reads; no CAS proof |
| undo | ToolRunner827→ProjectFileTools188/217→FileBackups.find117/manifest69→FileBackupTests90 | gap-confirmed cross-path restore, digest unchecked; no revision on undo |
| other managed writer | setEnvironment1391, ProjectMetadata.rename39→commit/renameat→manifest→existing project tests | runtime-pending; not enrolled in shared CAS |
| protected file | ProtectedEditor62→AtomicReplace80→backup212→protected editor harness | runtime-pending; check→rename is not external-writer CAS |
| index | code-index.cmd_defs378/cmd_refs401→python_symbols191/regex→cache→existing code-index tests | reuse textual refs, extend semantic resolution |
| memory | ToolRunner661→MemoryTools39→MemoryStore78/113 (revision lock/fsync)→MemoryStoreTests24/37 | reuse revision/deletion; extend source provenance |
| verifier | verify.py / quick-check→commands→reports→existing checks | reuse deterministic gates; generic independent loop runtime-pending |
| resume/approval | SessionHost84→TaskResume56/86, AgentApprovals53→TaskRegistry/ApprovalLedger53→SessionHost tests327/3510 | extend; no host restart tested |
| fallback | ModelCandidates/fallbackList→RateLimitRetry→configuration store→ModelCandidatesCheck62/RateLimitRetry73 | reuse manual config/key retry; router budget runtime-pending |
| background | ToolRunner1409→BackgroundJobs74→RAM→no fixture found | gap-confirmed durability, no replay test |
| Windows | computer.py job/run→Computer.request→Companion722 finally731→CLI docs | extend; job args.cwd missing, heartbeat risk (static only), not C1 work |
| CI | ci.yml35/56/78/131→harness/checks/deb-all→artifact SHA256SUMS/dSYMs144–173 | reuse; no installer ingress for external artifact |

## C1a decision BEFORE production changes

Full C1 CAS cannot honestly be claimed: a pre-rename hash, NSLock or advisory flock does
not stop a non-cooperating editor; roadmapped fail-closed **safe** publication remains
blocked until a proven primitive/policy exists. Do not build a second editor or router.
Allowed independent slice: eliminate confirmed backup/undo defects in current tools.
No new claim that ordinary legacy writes are safe CAS; do not silently disable all legacy
file tools. Full S10/G-DATA remains blocked. This partial delivery is explicit, not C1 done.

One writer: session41f846e8. Read helpers: file pipeline and auth/resume, no file writes.

| Owned files | Change / check |
|---|---|
| FileBackups.swift | refuse corrupt manifest, verify loaded bytes/regular nofollow file; native oracle red→green |
| ProjectFileTools.swift | propagate backup failure before mutation, use single patch snapshot, refuse foreign-path copy; Swift package tests |
| BackupSafetyTests.swift, PathEscapeTests.swift, GitDirectoryWriteTests.swift | 8 new regression tests plus required backup fixtures; CI harness (Swift6.1) |
| Tests/IDEBaseline, Scripts/ide-baseline.py | isolated native oracle and runner; no app/host mutation |
| roadmap, this record, CA_NHAN_HOA §9, version/release notes | precise partial state/build provenance |

No persisted schema change: names/paths.json remain compatible. An invalid index is retained
and rejected, not reset; a corrupt copy is refused when loaded/reused. Existing retention
still prunes beyond60 copies and is NOT a durability/forensic-retention guarantee; corrupt
older copies and concurrent index publication remain outside this slice. Reverting the code
does not migrate/delete data. No daemon/system, providers, IDs, home/catalogue or UI change.
Existing UI/tool errors are reused. Limit2 production self-repair rounds; after real blocker
report rather than weaken oracle.

## C1a local verification (settled tree)

One independent read-only review found pathHash/contentHash confusion, missing NUL guard,
missing-index reset and two positive test fixtures lacking backup storage. Fixed in one
production review round; no test oracle weakened. No full C4 holdout claim.

- Same immutable baseline oracle:9/9 pass (before3/9). Build11.322s/sign0.339s/run0.413s.
- New native SafetyOracle:21/21 pass,3 repetitions each of foreign path, path-vs-content
  hash, missing index, leaf symlink, hardlink, oversized copy and outside bytes preserved.
  Build11.451s/sign0.451s/run0.563s.
- Final production FileBackups SHA256 `c580455ddc35892c641610973594da84871010f9313ca324b9ceb720bc7e4924`.
- Raw records: `Attachments/IDE-B0/final-baseline-1797126819485756000/result.json` and
  `Attachments/IDE-B0/final-safety-1797126819445176000/result.json`; source/oracle hashes inside.
- `python3 Scripts/check-swift-parse.py <7 changed Swift files>`: `mode: swiftc`,exit0.
  Parse only, not package typecheck. `bash Scripts/quick-check.sh --full`:11 pass/0 fail/
  1 explicit skip (macOS plutil translations). No translation changes in C1a.
- Eight new package integration tests cover write/patch/revert failure, cross-path restore,
  tamper, NUL/invalid UTF-8, dedup collision, missing index, CRLF/mode/stale hash. They await
  real Swift6.1 CI; the native harness does not substitute for them or installed-app runtime.

Next: CI0.4.178 via git_push after status/diff; no public tag/release/publish. Dedicated
installer accepts only local build artifacts; this workspace has no build script, so do
not try apelin_project_build or fabricate an artifact ID. App install/runtime is blocked.
Before full S10: prove or fail-close conditional publication with competing writer; do not
paper over check→rename with a second hash/advisory lock. Full B0/live model suite remains pending.
