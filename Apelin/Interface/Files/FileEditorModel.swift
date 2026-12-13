import Foundation

// FORK-PERSONALISATION: the IDE's one-file editor — a draft with a revision, a
// real line diff against the file on disk, and a change count (owner,
// 2026-12-13). Foundation only, no UIKit, so a plain swiftc run proves it on
// the device.

/// A line diff in unified form: the "real diff" the editor shows between the
/// file on disk and the draft. Whole-file LCS when the two are small enough, a
/// single changed span otherwise; either way a hunk carries three lines of
/// context, so what is shown is the change, not the whole file.
enum EditorDiff {
    /// A cheap ceiling on the LCS table: past it a single changed span is
    /// shown, which is honest and instant rather than slow.
    static let lcsBudget = 4_000_000

    static func unified(old: String, new: String, path: String, context: Int = 3) -> String {
        guard old != new else { return "" }
        let a = lines(old)
        let b = lines(new)
        let header = ["--- a/\(path)", "+++ b/\(path)"]
        guard a.count * b.count <= lcsBudget else {
            return (header + singleSpan(a, b, context: context)).joined(separator: "\n")
        }
        return (header + hunks(rows(a, b), context: context)).joined(separator: "\n")
    }

    /// Lines added and removed, as `+a -b`, for the editor's header.
    static func counts(old: String, new: String) -> String {
        let a = lines(old)
        let b = lines(new)
        let (prefix, suffix) = span(a, b)
        return "+\(b.count - prefix - suffix) -\(a.count - prefix - suffix)"
    }

    private enum Op { case equal, delete, insert }

    private struct Row {
        var op: Op
        var text: String
    }

    /// Lines of a text, the empty one after a final newline left out.
    static func lines(_ text: String) -> [String] {
        var result = text.components(separatedBy: "\n")
        if result.last == "" { result.removeLast() }
        return result
    }

    private static func span<T: Equatable>(_ a: [T], _ b: [T]) -> (prefix: Int, suffix: Int) {
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix,
              a[a.count - 1 - suffix] == b[b.count - 1 - suffix]
        {
            suffix += 1
        }
        return (prefix, suffix)
    }

    /// The whole edit as a flat list of equal/delete/insert rows, by LCS.
    private static func rows(_ a: [String], _ b: [String]) -> [Row] {
        let n = a.count
        let m = b.count
        var dp = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        if n > 0, m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    dp[i][j] = a[i] == b[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }
        var result: [Row] = []
        var i = 0
        var j = 0
        while i < n, j < m {
            if a[i] == b[j] {
                result.append(Row(op: .equal, text: a[i]))
                i += 1
                j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                result.append(Row(op: .delete, text: a[i]))
                i += 1
            } else {
                result.append(Row(op: .insert, text: b[j]))
                j += 1
            }
        }
        while i < n {
            result.append(Row(op: .delete, text: a[i]))
            i += 1
        }
        while j < m {
            result.append(Row(op: .insert, text: b[j]))
            j += 1
        }
        return result
    }

    /// Groups the changed rows into hunks, each padded by `context` equal rows
    /// either side, two changes in one hunk when their gap is small.
    private static func hunks(_ body: [Row], context: Int) -> [String] {
        guard let first = body.firstIndex(where: { $0.op != .equal }) else { return [] }
        var ranges: [ClosedRange<Int>] = []
        var start = first
        var end = first
        for index in body.indices where body[index].op != .equal {
            if index - end - 1 <= 2 * context {
                end = index
            } else {
                ranges.append(start ... end)
                start = index
                end = index
            }
        }
        ranges.append(start ... end)

        var output: [String] = []
        for range in ranges {
            let from = max(0, range.lowerBound - context)
            let to = min(body.count - 1, range.upperBound + context)
            let slice = body[from ... to]
            let oldStart = 1 + body[0 ..< from].filter { $0.op != .insert }.count
            let newStart = 1 + body[0 ..< from].filter { $0.op != .delete }.count
            let oldCount = slice.filter { $0.op != .insert }.count
            let newCount = slice.filter { $0.op != .delete }.count
            output.append("@@ -\(oldStart),\(oldCount) +\(newStart),\(newCount) @@")
            for row in slice {
                switch row.op {
                case .equal: output.append(" \(row.text)")
                case .delete: output.append("-\(row.text)")
                case .insert: output.append("+\(row.text)")
                }
            }
        }
        return output
    }

    /// The fallback for a very large pair: one hunk around the changed span.
    private static func singleSpan(_ a: [String], _ b: [String], context: Int) -> [String] {
        let (prefix, suffix) = span(a, b)
        let start = max(0, prefix - context)
        let oldEnd = a.count - suffix
        let newEnd = b.count - suffix
        let oldTail = min(a.count, oldEnd + context)
        let newTail = min(b.count, newEnd + context)
        var output = ["@@ -\(start + 1),\(oldTail - start) +\(start + 1),\(newTail - start) @@"]
        for line in a[start ..< prefix] { output.append(" \(line)") }
        for line in a[prefix ..< oldEnd] { output.append("-\(line)") }
        for line in b[prefix ..< newEnd] { output.append("+\(line)") }
        for line in a[oldEnd ..< oldTail] { output.append(" \(line)") }
        return output
    }
}

/// The editor's draft of one file: what it opened, at which revision, and what
/// the user has typed since. `opened` is the file exactly as it was when the
/// grant was made, so a discard puts the draft back to disk without writing.
struct FileEditorDraft {
    let path: String
    /// The revision the draft was opened at — the server's content hash, kept
    /// so the save refuses a file that changed since (C1's conflict rule).
    private(set) var revision: String
    /// The contents on disk when the file opened.
    private(set) var opened: String
    /// The edit in progress.
    var text: String

    init(path: String, revision: String, opened: String) {
        self.path = path
        self.revision = revision
        self.opened = opened
        self.text = opened
    }

    /// True once the draft differs from the file on disk.
    var isDirty: Bool { text != opened }

    /// `+a -b` for the changed span; empty when nothing changed.
    var changeSummary: String { isDirty ? EditorDiff.counts(old: opened, new: text) : "" }

    /// The real diff between disk and draft; empty when nothing changed.
    func diff() -> String { EditorDiff.unified(old: opened, new: text, path: path) }

    /// Puts the draft back to disk. A draft undo, never a write: the file on
    /// disk is untouched.
    mutating func discardChanges() { text = opened }

    /// The draft is now what is on disk (a save went through), at a new
    /// revision.
    mutating func saved(revision: String) {
        opened = text
        self.revision = revision
    }

    /// The disk content under the draft was replaced from outside (a reload).
    mutating func reloaded(revision: String, text: String) {
        opened = text
        self.text = text
        self.revision = revision
    }

    /// The 1-based line the caret sits on, for a caret offset in `text`'s
    /// UTF-16 length (what a `UITextView` measures in).
    func line(atUTF16 offset: Int) -> Int {
        let cap = min(max(0, offset), text.utf16.count)
        var line = 1
        var count = 0
        for unit in text.utf16 {
            if count >= cap { break }
            if unit == 0x0A { line += 1 }
            count += 1
        }
        return line
    }

    /// The UTF-16 offset of the first character of `line` (1-based), or nil
    /// when the line is past the end.
    func offset(ofLine line: Int) -> Int? {
        guard line >= 1 else { return nil }
        if line == 1 { return 0 }
        var current = 1
        var offset = 0
        for unit in text.utf16 {
            offset += 1
            if unit == 0x0A {
                current += 1
                if current == line { return offset }
            }
        }
        return nil
    }
}
