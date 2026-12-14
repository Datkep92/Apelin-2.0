import Foundation

// FORK-PERSONALISATION: IDE C4 — the diagnostics half of the independent
// regression harness (owner, 2026-12-14). It decides the two invariants C2b
// settled and the roadmap keeps: a diagnostic that belongs to older content is
// never placed on what is on disk now, and a crash frame with no matching
// image code never has a source inferred for it. `Scripts/ide-c4-harness.py`
// compiles it together with the production `DiagnosticItem.swift` and
// `FrameSource.swift` — the real rules, not copies — plus the two
// `ApelinProtocol` declarations they name, lifted out of `Project.swift`.
//
// What this cannot decide, because it lives in a view controller, is written
// down in `Documents/Plan/IDE-C4-harness.md` §5 as a case for the device:
// that the list marks a stale item at load, that a fresh one jumps to its
// line, and that a report with no matched image says so instead of guessing.

/// The diagnostics cases. `mutate:<case>` on the command line inverts that one
/// case's verdict, which is how the harness proves each case can go red at all.
@main struct DiagnosticsSafetyOracle {
    static func main() throws {
        let mutated = Set(CommandLine.arguments.dropFirst(2)
            .filter { $0.hasPrefix("mutate:") }
            .map { String($0.dropFirst("mutate:".count)) })
        var rows: [[String: Any]] = []
        func row(_ name: String, _ ok: Bool, _ detail: String = "") {
            rows.append(["case": name, "trial": 1,
                         "pass": mutated.contains(name) ? !ok : ok, "detail": detail])
        }
        func item(_ file: String?, _ revision: String?) -> DiagnosticItem {
            DiagnosticItem(ProjectDiagnostic(
                code: "swift.error",
                severity: .error,
                message: "use of undeclared identifier 'x'",
                file: file,
                line: 4,
                column: 2,
                revision: revision,
            ))
        }
        func match(_ path: String, _ files: Set<String>) -> String? {
            FrameSource.projectRelativePath(for: path) { files.contains($0) }
        }

        let located = item("Sources/a.swift", "sha256:aa")

        // 1. B06 — the file has moved on: the item is stale, and stale is not
        //    fresh, so no mark may be pinned onto the new content.
        let changed = located.staleness(currentRevision: "sha256:bb")
        row("stale-revision-is-never-fresh", changed == .stale && changed != .fresh,
            "\(changed)")

        // 2. A file that cannot be read says nothing, so it counts as stale:
        //    not knowing the current content is not permission to call it fresh.
        let unreadable = located.staleness(currentRevision: nil)
        row("unreadable-file-is-never-fresh", unreadable == .stale && unreadable != .fresh,
            "\(unreadable)")

        // 3. No revision on the item is `unknown`, and unknown is not fresh —
        //    it is not a warning about a shifted position either.
        let unknown = item("Sources/a.swift", nil).staleness(currentRevision: "sha256:aa")
        row("missing-revision-is-unknown-not-fresh", unknown == .unknown && unknown != .fresh,
            "\(unknown)")

        // 4. The control: only a matching hash is fresh, which is the one state
        //    that may carry a mark. Without this the three above could pass by
        //    answering stale to everything.
        let fresh = located.staleness(currentRevision: "sha256:aa")
        row("matching-revision-is-fresh", fresh == .fresh, "\(fresh)")

        // 5. B06 — nothing outside the project is opened: an absolute path, a
        //    path that climbs out, and an empty one answer no path at all, while
        //    a project-relative one is still offered.
        let outside = item("/usr/lib/libSystem.B.dylib", "sha256:aa")
        let climbing = item("../../etc/passwd", "sha256:aa")
        let empty = item("", "sha256:aa")
        let refused = !outside.canOpen && !climbing.canOpen && !empty.canOpen
            && outside.projectRelativePath == nil
            && climbing.projectRelativePath == nil
            && empty.projectRelativePath == nil
        row("diagnostic-outside-the-project-is-not-opened",
            refused && located.canOpen && located.projectRelativePath == "Sources/a.swift",
            "outside \(outside.projectRelativePath ?? "nil") climbing \(climbing.projectRelativePath ?? "nil")")

        // 6. B06 — a report whose dSYM did not match carries frames with no
        //    source path, and a library frame names one the project does not
        //    have. Neither may be turned into a project file: with no matching
        //    image code there is no source to open.
        let realFiles: Set<String> = ["Sources/a.swift"]
        let noSource = FrameSource.projectRelativePath(for: "") { realFiles.contains($0) } == nil
        let library = FrameSource.projectRelativePath(for: "/usr/lib/libSystem.B.dylib") { realFiles.contains($0) } == nil
        let elsewhere = FrameSource.relativePath(insideProject: "/usr/lib/x.swift", projectRoot: "/p") == nil
        let emptyInside = FrameSource.relativePath(insideProject: "", projectRoot: "/p") == nil
        let insideControl = FrameSource.relativePath(insideProject: "/p/Sources/a.swift", projectRoot: "/p")
            == "Sources/a.swift"
        row("frame-with-no-source-path-is-not-guessed",
            noSource && library && elsewhere && emptyInside && insideControl,
            "no path \(noSource) library \(library) outside root \(elsewhere)")

        // 7. B06 — two suffixes of a build machine's path are both files the
        //    project has, so the frame could be either. A guess would open the
        //    wrong source, so nothing is answered; a unique suffix still is.
        let ambiguousSet: Set<String> = ["Apelinkit/Sources/Apelinkit/ToolDiagnostics.swift",
                                         "Sources/Apelinkit/ToolDiagnostics.swift"]
        let at = "/x/Apelinkit/Sources/Apelinkit/ToolDiagnostics.swift"
        let unique = "Apelinkit/Sources/Apelinkit/ToolDiagnostics.swift"
        let ambiguousRefused = match(at, ambiguousSet) == nil
        let uniqueAnswered = match(at, [unique]) == unique
        row("ambiguous-frame-path-is-not-guessed", ambiguousRefused && uniqueAnswered,
            "ambiguous \(ambiguousRefused) unique \(uniqueAnswered)")

        // 8. B06 — a path that is not a regular file inside the project is no
        //    source: a trailing slash, a climb, a bare file name and a suffix
        //    the caller does not accept all answer nothing, even though the
        //    lookup accepts whatever it is asked. The shapes are refused by
        //    FrameSource itself, before any lookup; a real project file reached
        //    by a build machine's path is still offered, which is the control
        //    for the four above.
        let malformed = ["/x/Sources/A.swift/", "/x/../../etc/passwd", "A.swift", ""]
            .allSatisfy { FrameSource.projectRelativePath(for: $0) { _ in true } == nil }
        let notAFile = FrameSource.projectRelativePath(for: "/build/x/Sources/Dir.swift") { _ in false } == nil
        let offered = match("/build/x/Sources/a.swift", realFiles) == "Sources/a.swift"
        row("frame-path-that-is-not-a-project-file-is-refused",
            malformed && notAFile && offered,
            "malformed \(malformed) not a file \(notAFile) offered \(offered)")

        let body = try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: body, as: UTF8.self))
        if rows.contains(where: { ($0["pass"] as? Bool) != true }) { exit(1) }
    }
}
