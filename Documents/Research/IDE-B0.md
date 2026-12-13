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

## Supplemental integration and remaining risks (13e2069)

These are additional isolated probes, not upgraded live B0 completion. Initial C0-cut
accounting above is retained as historical evidence; B03 is now also a reproduced failure.
No full live task is declared passed, no model speed/cost claim is made.

| Probe (each repeated3 times) | Before879ec4 | After13e2069 |
|---|---|---|
| Actual write/patch UTF-8 bytes, CRLF, mode0640 and backup snapshot | 3/3 | 3/3 |
| Stale pre-call expected hash refused | 3/3 | 3/3 |
| Foreign-path copy refused by revertFile | 0/3 | 3/3 |
| Corrupt index blocks write, patch and revert without source mutation | 0/3 | 3/3 |
| Backup directory-as-file failure blocks replacement | 0/3 | 3/3 |
| Competing writer injected immediately before publication survives with conflict | 0/3 | 0/3 |
| Revert with stale expected_sha256 refuses and keeps external bytes | 0/3 | 0/3 |

Same oracle `f452255ca14da419b745fffc0518ef1feb9e804311b8868d44c07d6a5526ebcb`:
6/21→15/21 subcases pass. Uses exact write/create/patch/revert/check/backup/read methods,
real ScopedRoot, CanonicalPath, GitDirectoryGuard and FileBackups; only JSON transport
is stubbed (argument accessors are actual), Swift5.9 trailing commas normalized, and a
fixture-only hook before publication injects the competing writer. No production hook.
First before-harness compile missed legacy readText; added the original method without
changing oracle, then compiled/signed/ran. Infrastructure error is not a product failure.
Raw: `Attachments/IDE-B0/integration-before-1797127552002006000/result.json` and
`Attachments/IDE-B0/integration-1797127488495960000/result.json`. These support the C1a
failure gate/provenance repair, not full CAS or app-runtime safety.

Additional source/native probes:
- B01 actual parser/text refs matched labelled lines3/3; semantic call identity remains
  null. Raw `Attachments/IDE-B0/index-1797127183468802000/result.json`.
- B07 actual isolated MemoryStore: delete stays deleted, stale create refused, stale
  update refused, each3/3. No real memory changed; source provenance/staleness still
  untested. Raw `Attachments/IDE-B0/memory-1797127152973859000/result.json`.
- Legacy valid copies made by original879ec4 loaded3/3 in the new FileBackups. This is a
  valid-copy compatibility fixture, not a migration/durability guarantee.
- Independent review P2 confirmed3/3: if a caller with access outside the project changes
  the backup directory itself to a symlink to another project's backup directory, the
  same-relative-path copy is accepted. Leaf O_NOFOLLOW does not secure ancestors.
  Only synthetic directories under Attachments were linked. Raw
  `Attachments/IDE-B0/legacy-boundary-1797127645934231000/result.json`.
- Backup filename hashes retain the legacy64-bit prefix of SHA256 for compatibility;
  the new integrity check is **not full256-bit authentication**. ProjectFileTools'
  expected_sha256 remains a full hash. At 13e2069 revert did not consume it; from C1b it
  does (see *C1b: revision-aware revert* below).

Open gates: trusted/anchored backup-directory
identity, concurrent index/prune durability, disk-full/interruption, live B0/independent
holdout and installed app. The competing-writer CAS listed here was addressed by C1c (below) at
the primitive level; installed-app runtime is still unverified. Do not open C2 based
on native passes or a green build. Revision-aware revert was open here and is addressed by
C1b (below), not yet by CI or installed-app runtime.

## CI build and host tests

`gh run view49053823118` confirms **success** at exact commit
`13e2069ff0c0a96764b2fd4efe1dc8e1a0cd9837`: all three jobs (Host tests,
Build and verify Debian packages, Parallel static checks) passed. No second build,
tag, public release or publish. The eight new BackupSafetyTests all passed in the actual
Swift package; its test run reports566 tests/87 suites passed. Full host log retained at
`Attachments/IDE-B0/ci-49053823118/host-tests.log` (650457 bytes,
SHA256 `37ff8c3e8e181d49459aa63692ee3bf5422794752e2514f9927ff953432d4bda`).
This is CI package-test/build evidence, not installed-iPhone runtime proof.

Artifact16651397777 is `apelin-13e2069ff0c0a96764b2fd4efe1dc8e1a0cd9837`,142814624 bytes,
nonexpired, workflow_run49053823118/head_sha13e2069. GitHub archive digest:
`401c8b92051faf021fe47f7d08777bdabf68214b575a82617a3054a5fb182d91`.
Package/checksum/dSYM verification is pending artifact download; archive metadata is not
a substitute for checking the downloaded package. First download timed out300s with no
files extracted; one retry uses a fresh temporary directory and900s, no overwrite/install.

Next: verify downloaded artifact for13e2069/0.4.178; no public tag/release/publish. Dedicated
installer accepts only local build artifacts; this workspace has no build script, so do
not try apelin_project_build or fabricate an artifact ID. App install/runtime is blocked.
Before full S10: prove or fail-close conditional publication with competing writer; do not
paper over check→rename with a second hash/advisory lock. **Done in C1c (below): a swap-based
compare-and-swap, neither a lock nor a second hash.** Full B0/live model suite remains pending.

## C1b: revision-aware revert (13/12/2026)

The one open revert hole left by C1a closed, without touching the publication primitive.
`ProjectFileTools.revertFile` reads the target once, then calls the same
`requireUnchanged` a write or a patch uses, before it keeps a copy or commits: an optional
`expected_sha256` that is the **target file's** current hash (from an earlier result, not
the backup's) refuses the revert when the file changed since that hash was read; omit it
and the previous behaviour stands. The refusal happens before the copy is kept, so a
refused revert leaves neither the file nor the backup folder changed. `file_revert`'s
schema, its tool description and its argument doc say so; marker
`FORK-PERSONALISATION: revision-aware revert (Datkep92, 2026-12-13)` sits in both touched
source files. Package test `a write keeps what it replaced, and a revert puts it back` now
covers it: a stale hash is refused with the external bytes still on disk and no second
copy, and the same call with the matching hash restores.

Integration harness, same oracle `f452255…6ebcb`, same fixture sources, swiftc5.9.2 →
ldid → run, reproduction recorded both ways. Fixture = the production revert body either
as at 13e2069 or with the C1b check added beside it; production file
`caafbdff0601b8f3269748cda47a34a47b9acf48c90ef47f14151ef85338a604`.

| Run | Fixture ProjectFileTools | Pass | Failing cases |
|---|---|---|---|
| `Attachments/IDE-B0/integration-c1b-before-1797130191631249000/result.json` | `243c69cf…c4e1` (13e2069 body) | 15/21 | competing-writer-before-publication, stale-revert-revision |
| `Attachments/IDE-B0/integration-c1b-after-1797130209498969000/result.json` | `582bead2…f18e` (+ C1b) | 18/21 | competing-writer-before-publication |

So `stale-revert-revision` moves 0/3→3/3 and every other case keeps its result. The
competing writer injected immediately before publication still loses,3/3: C1b is a
revision guard on a tool call, **not** check→rename CAS, and this run does not touch it.

Gates on the changed tree: `Scripts/quick-check.sh --full` **11 pass, 0 fail, 1 skipped**
(the macOS-only translation gate). No install, no daemon restart, no tag, no release.

CI on `f1d59126d4261a52d40ae92a0c83b93ec1012c7c` (0.4.179/build363): run
`49058898278` **success**, all three jobs — Host tests, Parallel static checks, Build and
verify Debian packages. Host tests: 23 Swift Testing runs, 816 tests in 125 suites, none
failed, no ✘ marker. Artifact `16653358583 apelin-f1d59126d4…2c7c` downloaded and checked
against its own `SHA256SUMS`: every entry `OK`, including
`wiki.qaq.apelin_0.4.179_iphoneos-arm64.deb`
`66e2ce12a4f102e720f557de1b273e544412189dfb52fc49ccbf2c4622ea0d94` (arm64e
`300414f7992f7e2c60389751b49dc0d203e9afea2fa552c5de07307753f66b99`) and
`Apelin_0.4.179_dSYMs.zip`
`cbe3577345321f38822f1cd966a326e91c1f40ef24b9b80b4bcfcb8ed275e95e`; `dpkg-deb -f` reads
the package as `wiki.qaq.apelin 0.4.179 iphoneos-arm64`. The downloaded files were removed
after the check. Nothing was installed or launched, the daemon was not restarted, nothing
was tagged or published, so app runtime remains unverified and full C1 stayed open on
the competing-writer CAS until C1c.

## C1c: conditional publication (13/12/2026)

**The red case is the write primitive itself, not one particular other writer.** The oracle
injects the competing writer at `FixtureBarrier.beforePublish` (`Oracle.swift:28`, called from the
fixture's `ScopedRoot.swift:279`), which sits between the temporary file being written and the
name being published — after the read, after `requireUnchanged`, after the backup. Nothing above
that point can see the change, so an advisory lock or a second hash taken earlier is bypassed by
construction, and an in-process lock alone would not catch a writer outside Apelin anyway.
`commit(_:exclusive:)` ended in a plain `rename(2)`, which replaces the directory entry
unconditionally: the bytes already there were unlinked and the call reported success. That is why
the case stayed 0/3 through C1a and C1b, and why C1b's revision guard could not move it.

In production that window belongs to every writer sharing the project directory with the tools:
another Apelin session's tool call, a `shell_run` command or build script, git, or the user's own
editor. `ProjectFileTools` said so itself — its backup gate is "not an external-writer CAS
guarantee". Absolute prevention does not exist: an uncooperative writer can always write the
name. What can exist is a publication that never *loses* a revision silently.

`WriteTarget.commit(_:replacing:)` is that primitive.
`renameatx_np(…, RENAME_SWAP)` (`sys/stdio.h`, `__IOS_AVAILABLE(10.0)`) exchanges the staged file
with the name in one syscall; the displaced file is then read back from the temporary through
`holds(_:at:)` (size first, then the first differing byte) and compared with the bytes the caller
based the write on. When it is not that revision, a second swap puts it back exactly and the call
throws `PathPolicyError.conflict`. No moment exists between check and publication, no lock is
taken, no second hash is kept: the bytes that were in the way decide, and they are never
destroyed. A create whose name appeared meanwhile is refused by the existing `link(2)`
(`alreadyExists`).

Wired at every replacement the tools make: `file_write` (`replacing: before`), `file_patch`
(`replacing: originalBytes`), `file_revert` and `restoreChanges` (`replacing: current`), and
`project_environment_set` (`replacing: original`). Marker
`FORK-PERSONALISATION: publish only over the file that was read` in `ScopedRoot.swift` and beside
each call site.

### Evidence, first round (the old fixture oracle, 21 subcases)

| Run | Fixture | Pass | Failing cases |
|---|---|---|---|
| `Attachments/IDE-B0/integration-c1c-before-1797134174603241000/result.json` | unchanged (HEAD `066f23c`, C1b) | 18/21 | competing-writer-before-publication |
| `Attachments/IDE-B0/integration-c1c-after-final-1797134690626059000/result.json` | C1c | 21/21 | — |

Same oracle `f452255ca14da419b745fffc0518ef1feb9e804311b8868d44c07d6a5526ebcb` in both, so the
runs compare the same thing. Per case: B02 token-bytes-CRLF-mode-backup 3/3, B03
stale-precall-hash 3/3, **B03 competing-writer-before-publication 0/3 → 3/3**, B04
corrupt-index-blocks-all-replacements 3/3, B04 backup-directory-failure 3/3, B05
foreign-copy-refused 3/3, B05 stale-revert-revision 3/3. No other case moved. Compile 15.5 s,
sign 0.3 s, run 1.0 s (swiftc 5.9.2, SDK iphoneos16.4, ldid).

### C1c-1: the create path, and the CI run that caught it

That fixture oracle never created a file, so it could not see the create path at all — and the
first C1c commit (`c352847`, 0.4.180/364) got its `link(2)` result the wrong way round:
`guard linked != 0 else { throw … }` throws on **success**. CI run `49065186162` was red on Host
tests, `GitDirectoryWriteTests` reporting `.io("could not create store/notes.txt: No such file or
directory")` for writes whose files were in fact on disk.

The bug was reproduced natively before anything was changed, by compiling the same fixture with a
small probe instead of the oracle (`Attachments/IDE-B0/probe-create-1797136930614114000`): every
create reported `io("could not create …: No such file or directory")` while
`tree: ["HEAD", "a/b/c.txt", "made.txt", "store/notes.txt"]` showed the names had been written —
success reported as failure, which for `writeFile` over a file that appeared meanwhile also
turned the honest `alreadyExists` into an accidental pass.

Fix: one condition (`if linked != 0`), and the create path now has cases of its own. The oracle
moved into the repository — `Tests/IDEBaseline/IntegrationOracle.swift`, 10 cases × 3 trials — so
a case added is reviewable in git; `Scripts/ide-integration.py` compiles it normalized and takes
the rest of the fixture from the recorded directory.

| Run | Source | Pass | Failing cases |
|---|---|---|---|
| `Attachments/IDE-B0/integration-c1c2-before-1797137048637047000/result.json` | C1b (`--scopedroot c1b`) | 27/30 | competing-writer-before-publication |
| `Attachments/IDE-B0/integration-c1c2-buggy-1797137082737058000/result.json` | `c352847` as pushed | 24/30 | create-under-a-new-directory, createFile-makes-a-new-file |
| `Attachments/IDE-B0/integration-c1c2-after-1797137135434570000/result.json` | C1c fixed | 30/30 | — |

Oracle `41e53805b6aa71a6e72e0868061210f9865528c520d6802c218d770d60be2c48` in all three
(compiled copy `4bae54f8…`), so the three runs compare the same thing. The third run also passes
`--reference f1d5912`, which re-derives the recorded fixture's `ScopedRoot` from that revision and
asserts the two are identical. `createFile-refuses-a-name-that-is-there` passes on the buggy build
too, which is why the two failing cases — not the third — are what named the bug.

Package tests for CI (Swift 6.1; this device runs SwiftPM 5.9.2 and the package pins remote
dependencies, so the suite cannot be built here): `PublicationRaceTests` — a revision that
arrived first keeps its bytes and the call is refused, with no temporary left behind; of two
writers from one revision exactly one is published; a file that appeared while it was being
written is refused; and a file under a directory that was not there yet is created, with no
temporary left.

Gates on the tree: `Scripts/quick-check.sh --full` **11 pass, 0 fail, 1 skipped** (the
macOS-only translation gate, run twice); `Scripts/check-swift-parse.py` exit 0 on the three
changed sources and on both test files.

Still open after C1c, stated rather than papered over:
- A writer that writes **into the new file** after the swap (an append, or an in-place rewrite of
  the same inode) is a revision built on ours, not a lost one; nothing here orders those two.
- Trusted/anchored backup-directory identity (a backup directory symlinked to another project),
  concurrent index/prune durability, disk-full/interruption between the two swaps, the live
  B0/holdout, and the installed app all remain as they were.
- The iOS runtime is unproven: the harness runs the real `ScopedRoot` and tool bodies as a signed
  native program, not inside the app, and the new package tests run in CI. No install, no daemon
  restart, no tag, no release.
