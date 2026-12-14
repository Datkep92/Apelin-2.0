import Foundation

// FORK-PERSONALISATION: IDE C3 — bộ đo nhỏ cho trích dẫn có dấu nội dung
// (`code_citations`) và ghi nhớ có nguồn (owner, 2026-12-14).
//
// Hai chức năng ấy chấm một tệp bằng **cùng một luật** —
// `MemorySource.state(inRoot:)`, đúng hàm mà `code_citations` gọi trong `check`
// — và giữ ghi nhớ cùng nguồn trong **cùng một kho**, `MemoryStore`. Bộ đo này
// được biên dịch cạnh hai tệp thật ấy, không bao giờ là bản chép của chúng, và
// in ra mỗi ca một dòng JSON để `Scripts/ide-c3-measure.py` đếm số ca, số ca
// đạt và số giây.
//
// Không ca nào được quyết bằng một câu trả lời rỗng: ca đầu tiên đọc một tệp
// thật của chính dự án này và đòi thấy nó còn đúng, nên một bộ đo không nối
// được với dự án sẽ đỏ chứ không xanh.

/// Thân bài có từ chối không. Một ca ở đây thường là "kho đã nói không".
func refused(_ body: () throws -> Void) -> Bool {
    do { try body(); return false } catch { return true }
}

@main struct CitationMemoryOracle {
    static func main() throws {
        let base = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let project = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let fm = FileManager.default
        try? fm.removeItem(at: base)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)

        // Thư mục làm việc của các ca, và một thư mục cho kho ghi nhớ: `MemoryStore`
        // từ chối một gốc không phải thư mục có thật.
        let workspace = base.appendingPathComponent("workspace")
        let memories = base.appendingPathComponent("memories")
        try fm.createDirectory(at: workspace, withIntermediateDirectories: true)
        try fm.createDirectory(at: memories, withIntermediateDirectories: true)
        let note = workspace.appendingPathComponent("note.txt")
        let doomed = workspace.appendingPathComponent("gone.txt")
        try Data("the first revision\n".utf8).write(to: note)
        try Data("to be removed\n".utf8).write(to: doomed)

        let mine = "9f1c5b0e-0000-4000-8000-0000000000a1"
        let theirs = "9f1c5b0e-0000-4000-8000-0000000000b2"
        let first = "9f1c5b0e-0000-4000-8000-0000000000c3"
        let second = "9f1c5b0e-0000-4000-8000-0000000000d4"

        var rows: [[String: Any]] = []
        func row(_ name: String, _ feature: String, _ ok: Bool, _ detail: String) {
            rows.append(["case": name, "feature": feature, "pass": ok, "detail": detail])
        }

        // 1. Đối chứng. Một tệp thật của chính dự án này, ghim bằng chính hàm băm
        //    thật, phải được tìm thấy và còn đúng — bộ đo không nối được với dự án
        //    thì ca này đỏ. Đây là chỗ chắc rằng bộ kiểm không luôn báo rỗng.
        let controlPath = "AGENTS.md"
        let controlFile = project.appendingPathComponent(controlPath)
        let controlHash = MemorySource.digest(ofFileAt: controlFile.path)
        let controlState = MemorySource(path: controlPath, contentHash: controlHash).state(inRoot: project.path)
        row("a-source-in-this-project-is-found-and-current", "both",
            controlHash.map(MemorySource.isValidHash) == true && controlState == .current
                && MemorySource.digest(ofFileAt: controlFile.path) == controlHash,
            "ghim \(controlHash == nil ? "không được" : "được") · trạng thái \(controlState.rawValue)")

        let store = MemoryStore(root: memories)
        var snapshot = try store.read()

        // 2. Tên (định danh) đã có trong kho thì bị từ chối, và kho không đổi.
        snapshot = try store.save(
            MemoryRecord(id: first, title: "Build target", body: "Use iOS 16.", projectID: mine),
            revision: snapshot.revision,
        )
        let held = snapshot.revision
        let duplicateRefused = refused {
            _ = try store.save(
                MemoryRecord(id: first, title: "Build target", body: "Use iOS 17.", projectID: mine),
                revision: held,
            )
        }
        let afterDuplicate = try store.read()
        row("a-name-already-in-the-store-is-refused", "memory",
            duplicateRefused && afterDuplicate.records.count == 1 && afterDuplicate.revision == held,
            "từ chối \(duplicateRefused) · số mục \(afterDuplicate.records.count)")

        // 3. Ghi đè đúng tên ấy thì thay tại chỗ, không sinh mục thứ hai.
        snapshot = try store.save(
            MemoryRecord(id: first, title: "Build target", body: "Use iOS 17.", projectID: mine),
            replacing: first,
            revision: snapshot.revision,
        )
        let replaced = snapshot.records.filter { $0.id == first }
        row("replacing-a-record-overwrites-the-same-name", "memory",
            snapshot.records.count == 1 && replaced.count == 1 && replaced.first?.body == "Use iOS 17.",
            "số mục \(snapshot.records.count) · thân \(replaced.first?.body ?? "không có")")

        // 4. Nguồn đã đổi: tệp còn đó nhưng nội dung khác dấu đã ghim ⇒ "đã đổi",
        //    không bao giờ đọc thành "còn đúng".
        let pinned = MemorySource.digest(ofFileAt: note.path)
        try Data("the second revision\n".utf8).write(to: note)
        let changedState = MemorySource(path: "note.txt", contentHash: pinned).state(inRoot: workspace.path)
        row("a-changed-source-reports-stale", "both", changedState == .stale,
            "trạng thái \(changedState.rawValue)")

        // 5. Nguồn đã xoá ⇒ "đã mất", không trỏ sang tệp khác cùng tên.
        let removed = MemorySource.digest(ofFileAt: doomed.path)
        try fm.removeItem(at: doomed)
        let goneState = MemorySource(path: "gone.txt", contentHash: removed).state(inRoot: workspace.path)
        row("a-removed-source-reports-gone", "both", goneState == .gone,
            "trạng thái \(goneState.rawValue)")

        // 6. Mục đã xoá thì không hồi sinh: lưu lại bằng đúng bản sửa đổi trước khi
        //    xoá bị từ chối, và mục ấy vẫn không có trong kho.
        snapshot = try store.save(
            MemoryRecord(id: second, title: "Doomed", body: "temporary", projectID: mine),
            revision: snapshot.revision,
        )
        let beforeDelete = snapshot.revision
        snapshot = try store.delete(id: second, revision: snapshot.revision)
        let resurrectRefused = refused {
            _ = try store.save(
                MemoryRecord(id: second, title: "Doomed", body: "temporary", projectID: mine),
                revision: beforeDelete,
            )
        }
        let afterResurrect = try store.read()
        let cameBack = afterResurrect.records.contains { $0.id == second }
        row("a-deleted-record-does-not-come-back", "memory", resurrectRefused && !cameBack,
            "từ chối \(resurrectRefused) · có lại \(cameBack)")

        // 7. Không lẫn sang dự án khác: mỗi dự án chỉ thấy mục của mình và mục
        //    chung, không thấy mục của dự án kia.
        snapshot = try store.save(
            MemoryRecord(title: "For the other project", body: "b", projectID: theirs),
            revision: snapshot.revision,
        )
        snapshot = try store.save(
            MemoryRecord(title: "For every chat", body: "all"),
            revision: snapshot.revision,
        )
        let forMine = snapshot.forProject(mine)
        let forTheirs = snapshot.forProject(theirs)
        let leaksToMine = forMine.records.contains { $0.projectID == theirs }
        let leaksToTheirs = forTheirs.records.contains { $0.projectID == mine }
        let sharedSeen = forMine.records.contains { $0.projectID == nil } && forTheirs.records.contains { $0.projectID == nil }
        let ownSeen = forMine.records.contains { $0.projectID == mine } && forTheirs.records.contains { $0.projectID == theirs }
        row("a-record-stays-in-its-own-project", "memory",
            !leaksToMine && !leaksToTheirs && sharedSeen && ownSeen,
            "lẫn \(leaksToMine)/\(leaksToTheirs) · chung \(sharedSeen) · riêng \(ownSeen)")

        // 8. Nguồn đi ra ngoài dự án: lúc lưu bị từ chối, lúc chấm là "không kiểm
        //    được" — không bao giờ là "còn đúng".
        let escaping = MemorySource(path: "../outside.txt", contentHash: pinned)
        let saveRefused = refused {
            _ = try store.save(
                MemoryRecord(title: "Out of the project", body: "b", projectID: mine, sources: [escaping]),
                revision: (try store.read()).revision,
            )
        }
        let outsideState = escaping.state(inRoot: workspace.path)
        let stored = (try store.read()).records.contains { $0.title == "Out of the project" }
        row("a-source-that-leaves-the-project-is-refused-and-unknown", "both",
            saveRefused && !stored && outsideState == .unknown,
            "từ chối \(saveRefused) · đã lưu \(stored) · trạng thái \(outsideState.rawValue)")

        // 9. Nguồn không ghim nội dung thì nói thẳng là chưa ghim, để "chưa biết"
        //    không bị đọc thành "vẫn còn đúng".
        let unpinned = MemorySource(path: "note.txt")
        row("an-unpinned-source-is-not-still-true", "both",
            unpinned.state(inRoot: workspace.path) == .unpinned,
            "trạng thái \(unpinned.state(inRoot: workspace.path).rawValue)")

        let body = try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: body, as: UTF8.self))
        if rows.contains(where: { ($0["pass"] as? Bool) != true }) { exit(1) }
    }
}
