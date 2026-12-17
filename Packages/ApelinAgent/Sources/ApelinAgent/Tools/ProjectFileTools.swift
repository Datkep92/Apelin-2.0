import CryptoKit
import Foundation
import KWWKAI

// FORK-PERSONALISATION: IDE C5h — ngan sach va kiem chung ngay trong cong cu sua tep (owner, 2026-12-15)

/// Why a write was refused before it touched a file. The wording is short and
/// says plainly that the budget is spent, so a caller can tell a budget stop
/// from the tool's other refusals without guessing.
struct FileWriteBudgetExhaustedError: Error, LocalizedError {
    let refusal: WorkBudgetRefusal
    var errorDescription: String? {
        switch refusal {
        case .callsExhausted: return "budget exhausted: no calls left; nothing was written"
        case .timeExhausted: return "budget exhausted: the time allowance is used up; nothing was written"
        case .retriesExhausted: return "budget exhausted: no retries left; nothing was written"
        }
    }
}

/// The shared call budget the write tools spend. A struct write method cannot
/// hand a spent `WorkBudget` back to its caller, so this is a small reference:
/// the caller keeps it and sees `callsUsed` grow after each successful write.
/// `WorkBudget` stays the pure value that decides every answer.
final class FileWriteBudget: @unchecked Sendable {
    private var budget: WorkBudget

    init(_ budget: WorkBudget) {
        self.budget = budget
    }

    /// A plain call allowance, the only dimension the write tools spend.
    convenience init(callLimit: Int) {
        self.init(WorkBudget(callLimit: callLimit, retryLimit: 0, secondLimit: Int.max))
    }

    var callsUsed: Int { budget.callsUsed }
    var callLimit: Int { budget.callLimit }
    /// The write tools spend calls and time only, never retries, so the
    /// answer is the same refusal a write would get now. WorkBudget
    /// counts a retry limit of zero as exhausted, which the write tools
    /// never reach.
    var isExhausted: Bool { refusal() != nil }

    /// The refusal a write would get now, in the same dimension order
    /// `WorkBudget.spendCall()` uses, without spending the call.
    func refusal() -> WorkBudgetRefusal? {
        guard budget.callsUsed < budget.callLimit else { return .callsExhausted }
        guard budget.secondsElapsed < budget.secondLimit else { return .timeExhausted }
        return nil
    }

    @discardableResult
    func spendCall() -> WorkBudgetSpendResult {
        budget.spendCall()
    }
}

/// The file tools, implemented here against the project root as mobile.
/// Every path goes through `ScopedRoot`; nothing leaves the project. The
/// reads also run against a read-only root outside it (`ReadOnlyRoots`).
struct ProjectFileTools: Sendable {
    let root: ScopedRoot
    /// For a read-only root outside the project, the folder its paths are
    /// shown under, as the system prompt names it, so a result can be read
    /// again; nil for the project, whose paths are shown relative to it.
    var shownRoot: String?
    /// Required for replacement/edit/revert: nil allows reads and new-file creation only.
    /// Failure to retain a recovery copy refuses a replacement before mutation.
    var backups: FileBackups?
    /// FORK-PERSONALISATION: IDE C5h — ngan sach va kiem chung ngay trong cong cu sua tep (owner, 2026-12-15)
    /// The shared budget the write tools ask before writing and spend on a
    /// successful write. Nil leaves every other caller's behaviour as it was:
    /// only a caller that supplies a meter is bounded.
    var writeBudget: FileWriteBudget?

    /// As much of a file as one reply shows. It bounds the reply, not the
    /// file: a larger one is read a piece at a time and the window asked for
    /// is shown, so nothing is out of reach for being big.
    static let maxReadBytes = 512 * 1024
    /// As large as a message's attachment may be, so one sent can be looked
    /// at again.
    static let maxImageFileBytes = AgentSession.maximumAttachmentBytes
    static let maxGrepFileBytes = 2 * 1024 * 1024
    static let maxWalkEntries = 20000

    /// The hash a write reports and `expected_sha256` checks: the whole of a
    /// SHA-256 in hex, so a value copied out of one result is a value the
    /// next call takes.
    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Writes

    func writeFile(_ arguments: JSONValue) throws -> String {
        try askBudget()
        let path = try arguments.requireString("path")
        let content = try arguments.requireString("content")
        let target = try root.resolveForWrite(path)
        let relative = root.relative(target.finalPath)
        let existing = target.exists
        var before: Data? = Data()
        if existing {
            before = try? readData(target.finalPath, limit: FileBackups.maxBytes)
        }
        try requireUnchanged(arguments, path: relative, current: before)
        let backup = existing ? try keepBackup(before, path: relative) : ""
        // FORK-PERSONALISATION: publish over the bytes that were read, not over
        // whatever is there by then (Datkep92, 2026-12-13).
        try target.commit(Data(content.utf8), replacing: existing ? before : nil)
        spendBudget()
        let change = LineDiff.counts(old: before.map { String(decoding: $0, as: UTF8.self) } ?? "", new: content)
        let written = Data(content.utf8)
        return "\(target.exists ? "Replaced" : "Created") \(relative) (\(written.count) bytes, \(change))"
            + " sha256 \(Self.digest(written))\(backup)"
    }

    func createFile(_ arguments: JSONValue) throws -> String {
        try askBudget()
        let path = try arguments.requireString("path")
        let content = try arguments.requireString("content")
        let target = try root.resolveForWrite(path)
        if target.exists {
            throw PathPolicyError.alreadyExists(path)
        }
        try target.commit(Data(content.utf8), exclusive: true)
        spendBudget()
        let written = Data(content.utf8)
        let relative = root.relative(target.finalPath)
        return "Created \(relative) (\(written.count) bytes, \(LineDiff.counts(old: "", new: content)))"
            + " sha256 \(Self.digest(written))"
    }

    // FORK-PERSONALISATION: nhiều khối sửa trong một lần gọi file_edit (owner, 2026-12-18)
    /// One replacement of `file_edit`.
    struct Replacement {
        var oldText: String
        var newText: String
        var replaceAll: Bool
    }

    /// The most blocks one call may carry.
    static let maximumReplacements = 32

    /// The blocks a call asks for: `edits`, or the single `old_text` /
    /// `new_text` pair. Both at once is refused rather than guessed.
    static func replacements(_ arguments: JSONValue) throws -> [Replacement] {
        guard case let .object(object) = arguments, let given = object["edits"] else {
            return try [Replacement(
                oldText: arguments.requireString("old_text"),
                newText: arguments.requireString("new_text"),
                replaceAll: arguments.argBool("replace_all") ?? false,
            )]
        }
        guard case let .array(items) = given, !items.isEmpty else {
            throw ToolArgumentError("edits must be a list of {old_text, new_text}")
        }
        guard object["old_text"] == nil, object["new_text"] == nil, object["replace_all"] == nil else {
            throw ToolArgumentError("give edits, or old_text and new_text, not both")
        }
        guard items.count <= maximumReplacements else {
            throw ToolArgumentError("edits holds \(items.count) blocks; at most \(maximumReplacements)")
        }
        return try items.map { item in
            try Replacement(
                oldText: item.requireString("old_text"),
                newText: item.requireString("new_text"),
                replaceAll: item.argBool("replace_all") ?? false,
            )
        }
    }

    /// The text after every block, each applied to what the ones before it
    /// left. Any block that does not fit throws, so the caller writes all of
    /// them or none.
    static func applying(
        _ blocks: [Replacement],
        to original: String,
        path: String,
    ) throws -> (text: String, replaced: Int) {
        var text = original
        var replaced = 0
        for (index, block) in blocks.enumerated() {
            let name = blocks.count == 1 ? "old_text" : "edits[\(index)].old_text"
            guard !block.oldText.isEmpty else { throw ToolArgumentError("\(name) is empty") }
            let occurrences = text.components(separatedBy: block.oldText).count - 1
            guard occurrences > 0 else {
                throw ToolArgumentError("\(name) does not occur in \(path)\(blocks.count == 1 ? "" : "; nothing was written")")
            }
            if occurrences > 1, !block.replaceAll {
                throw ToolArgumentError(
                    "\(name) occurs \(occurrences) times in \(path); give more context or set replace_all",
                )
            }
            if block.replaceAll {
                text = text.replacingOccurrences(of: block.oldText, with: block.newText)
                replaced += occurrences
            } else if let range = text.range(of: block.oldText) {
                text = text.replacingCharacters(in: range, with: block.newText)
                replaced += 1
            }
        }
        return (text, replaced)
    }

    func patchFile(_ arguments: JSONValue) throws -> String {
        try askBudget()
        let path = try arguments.requireString("path")
        let blocks = try Self.replacements(arguments)

        let target = try root.resolveForWrite(path)
        guard target.exists else { throw PathPolicyError.notFound(path) }
        // FORK-PERSONALISATION: one snapshot for patch, digest and recovery (owner, 2026-12-13).
        let originalBytes = try readData(target.finalPath, limit: Self.maxReadBytes)
        if originalBytes.prefix(8192).contains(0) { throw ToolArgumentError("\(path) is a binary file") }
        guard let original = String(data: originalBytes, encoding: .utf8) else {
            throw ToolArgumentError("\(path) is not UTF-8 text")
        }
        let (updated, replaced) = try Self.applying(blocks, to: original, path: path)
        let relative = root.relative(target.finalPath)
        try requireUnchanged(arguments, path: relative, current: originalBytes)
        let backup = try keepBackup(originalBytes, path: relative)
        // FORK-PERSONALISATION: publish over the bytes the patch was made from
        // (Datkep92, 2026-12-13).
        try target.commit(Data(updated.utf8), replacing: originalBytes)
        spendBudget()
        let diff = LineDiff.unified(old: original, new: updated, path: relative)
        let change = LineDiff.counts(old: original, new: updated)
        let written = Data(updated.utf8)
        return "Patched \(relative) (\(replaced) replacement\(replaced > 1 ? "s" : ""), \(change))"
            + " sha256 \(Self.digest(written))\(backup)\n\(diff)"
    }

    /// FORK-PERSONALISATION: the change a file write would make, read before
    /// it is written (owner, 2026-12-09).
    /// The change `writeFile`, `createFile` or `patchFile` would make, for
    /// the card the user agrees to before anything is written: the same
    /// diff the call reports once it goes through, computed from the same
    /// file and the same arguments. Nil for every other tool, and for a call
    /// that would be refused before it wrote anything anyway — a path out of
    /// the project, a create whose file is already there, an edit whose
    /// `old_text` does not occur — because that refusal is the tool's own
    /// answer and not something to agree to. Reads only; writes nothing.
    func preview(for tool: InvocationFacts.Tool, arguments: JSONValue) -> FileChangeApproval? {
        guard let change = plannedChange(tool, arguments) else { return nil }
        return FileChangeApproval(
            path: change.path,
            action: change.action,
            counts: LineDiff.counts(old: change.old, new: change.new),
            diff: LineDiff.unified(old: change.old, new: change.new, path: change.path),
        )
    }

    /// What the three file tools would leave in the project, worked out the
    /// way each of them works it out, so the preview and the write cannot
    /// disagree: the file, whether it is created, replaced or edited, the
    /// text it has now and the text it would have.
    private func plannedChange(
        _ tool: InvocationFacts.Tool,
        _ arguments: JSONValue,
    ) -> (action: FileChangeApproval.Action, path: String, old: String, new: String)? {
        switch tool {
        case .local(.fileWrite), .local(.fileCreate):
            guard let path = arguments.argString("path"), let content = arguments.argString("content") else {
                return nil
            }
            // Without the walk for `.git` files elsewhere in the project: the
            // card does not change for one, the write refuses it anyway, and
            // the write's own resolution walks the project once.
            guard let target = try? root.resolveForWrite(path, findingGitPointers: false) else { return nil }
            let relative = root.relative(target.finalPath)
            guard target.exists else {
                // A create of a file that is already there writes nothing:
                // the tool answers that itself.
                return tool == .local(.fileCreate) ? nil : (.create, relative, "", content)
            }
            if tool == .local(.fileCreate) { return nil }
            return (.write, relative, fileText(target.finalPath), content)

        case .local(.fileEdit):
            guard let path = arguments.argString("path"), let blocks = try? Self.replacements(arguments) else {
                return nil
            }
            guard let target = try? root.resolveForWrite(path, findingGitPointers: false), target.exists,
                  let original = try? readText(target.finalPath),
                  // A block that does not fit: the tool refuses and writes
                  // nothing, so there is nothing to agree to.
                  let updated = try? Self.applying(blocks, to: original, path: path).text
            else { return nil }
            return (.edit, root.relative(target.finalPath), original, updated)

        default:
            return nil
        }
    }

    /// A file's text as a write reports it: the same bytes and the same
    /// limit, decoded even when it is not text. A file that cannot be read
    /// at all reads as empty, so a write over it is still shown — as every
    /// line added — instead of going through unasked.
    private func fileText(_ path: String) -> String {
        guard let data = try? readData(path, limit: FileBackups.maxBytes) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Restores one of the copies a write kept. Without `backup`, the newest
    /// copy of `path`; the file as it is now is kept first, so a revert is
    /// itself a step back.
    func revertFile(_ arguments: JSONValue) throws -> String {
        let path = try arguments.requireString("path")
        guard let backups else {
            throw ToolArgumentError("this session keeps no copies of project files")
        }
        let target = try root.resolveForWrite(path)
        guard target.exists else { throw PathPolicyError.notFound(path) }
        let relative = root.relative(target.finalPath)
        let found: (copy: FileBackups.Copy, data: Data)?
        if let name = arguments.argNonEmptyString("backup") {
            found = try backups.find(named: name, for: relative)
            guard found != nil else { throw ToolArgumentError("\(relative) has no copy named \(name)") }
        } else {
            found = try backups.newest(of: relative)
            guard found != nil else { throw ToolArgumentError("\(relative) has no saved copy; only a write or an edit keeps one") }
        }
        guard let (copy, data) = found else { throw ToolArgumentError("\(relative) has no saved copy") }
        let current = try? readData(target.finalPath, limit: FileBackups.maxBytes)
        // FORK-PERSONALISATION: revision-aware revert (Datkep92, 2026-12-13)
        try requireUnchanged(arguments, path: relative, current: current)
        let kept = try keepBackup(current, path: relative)
        // FORK-PERSONALISATION: a revert publishes over the bytes it just read
        // (Datkep92, 2026-12-13).
        try target.commit(data, replacing: current)
        let when = ISO8601DateFormatter().string(from: copy.savedAt)
        return "Restored \(relative) from \(copy.name) (saved \(when), \(data.count) bytes)"
            + " sha256 \(Self.digest(data))\(kept)"
    }

    /// Puts back the files the turn after `since` changed, using the oldest
    /// copy each change kept — the bytes the file had before that turn. One
    /// file may change many times; only its first copy is used. Files created
    /// in the turn have no copy and are left alone.
    func restoreChanges(since: Date) throws -> Int {
        guard let backups else { return 0 }
        let paths = try backups.readManifest()
        let changed = try backups.all().filter { $0.savedAt >= since.addingTimeInterval(-1) }
        var done: Set<String> = []
        var restored = 0
        for copy in changed.reversed() {
            guard let path = paths[copy.name], !done.contains(path) else { continue }
            let target = try root.resolveForWrite(path)
            guard target.exists else { continue }
            guard let current = try? readData(target.finalPath, limit: FileBackups.maxBytes) else { continue }
            try target.commit(try backups.load(copy), replacing: current)
            done.insert(path)
            restored += 1
        }
        return restored
    }

    /// The copies a path has, newest first: what `file_revert` would reach.
    func listBackups(_ arguments: JSONValue) throws -> String {
        let path = try arguments.requireString("path")
        guard let backups else {
            throw ToolArgumentError("this session keeps no copies of project files")
        }
        let relative = root.relative(try root.resolveForWrite(path).finalPath)
        let copies = try backups.copies(of: relative)
        guard !copies.isEmpty else {
            return "No saved copy of \(relative). A copy is kept each time file_write or file_edit replaces it, the newest \(FileBackups.limit) across the project."
        }
        let formatter = ISO8601DateFormatter()
        let lines = copies.prefix(20).map { copy in
            "\(copy.name)  \(copy.bytes) bytes  saved \(formatter.string(from: copy.savedAt))"
        }
        let more = copies.count > 20 ? "\n\(copies.count - 20) older copies not listed" : ""
        return "\(copies.count) saved \(copies.count == 1 ? "copy" : "copies") of \(relative), newest first:\n"
            + lines.joined(separator: "\n") + more
            + "\nfile_revert restores one, by name or the newest."
    }

    // MARK: - Writes: checks

    /// FORK-PERSONALISATION: IDE C5h — ngan sach va kiem chung ngay trong cong cu sua tep (owner, 2026-12-15)

    /// Asks the budget before a write. A refusal names the spent dimension and
    /// touches nothing: no path is resolved, no backup kept, no file changed.
    private func askBudget() throws {
        guard let writeBudget, let refusal = writeBudget.refusal() else { return }
        throw FileWriteBudgetExhaustedError(refusal: refusal)
    }

    /// One successful write spends one call, and only then.
    private func spendBudget() {
        writeBudget?.spendCall()
    }

    /// Refuses a write or a revert whose `expected_sha256` is not the file's
    /// content: the model read a revision that has changed since, and writing
    /// over it — or reverting over it — would lose what someone else wrote.
    private func requireUnchanged(_ arguments: JSONValue, path: String, current: Data?) throws {
        guard let expected = arguments.argNonEmptyString("expected_sha256") else { return }
        guard let current else {
            throw ToolArgumentError("\(path) is over \(FileBackups.maxBytes) bytes, so its sha256 is not checked; omit expected_sha256")
        }
        let actual = Self.digest(current)
        let wanted = expected.lowercased().trimmingCharacters(in: .whitespaces)
        guard actual == wanted else {
            throw ToolArgumentError("\(path) is not the file that hash describes (it is sha256 \(actual) now); read it again and retry")
        }
    }

    /// A replacement is refused when its current bytes cannot be recovered.
    /// This is a backup gate, not an external-writer CAS guarantee.
    private func keepBackup(_ data: Data?, path: String) throws -> String {
        guard let backups, let data else { throw FileBackupError.unavailable }
        guard let name = try backups.save(data, path: path) else { return " backup already current" }
        return " backup \(name)"
    }

    // MARK: - Reads

    /// What file_read says of a file it cannot show, too large or not text.
    static let unreadableHint = "file_read shows a PNG, JPEG, GIF, HEIC, WebP, TIFF or BMP image as a picture; "
        + "for a video, extract frames as image files first (ffmpeg through shell_run, where it is installed) and read those"

    func readFile(_ arguments: JSONValue) throws -> String {
        let path = try arguments.requireString("path")
        let real = try root.resolveExisting(path)
        let offset = max(1, arguments.argInt("offset") ?? 1)
        let limit = max(1, arguments.argInt("limit") ?? 2000)
        let window: FileWindow
        do {
            window = try readWindow(real, offset: offset, limit: limit)
        } catch let refusal as ToolArgumentError {
            throw ToolArgumentError("\(refusal.message); \(Self.unreadableHint)")
        }
        guard !window.lines.isEmpty else {
            guard window.bytesCut else { return "(\(path) has \(window.total ?? 0) lines)" }
            return "... one line of it is larger than the \(Self.maxReadBytes) bytes one reply shows; "
                + "grep it for what matters, or read it through shell_run\n"
        }
        var output = ""
        for (index, line) in window.lines.enumerated() {
            output += "\(window.firstLine + index)\t\(line)\n"
        }
        let next = window.firstLine + window.lines.count
        if window.bytesCut {
            output += "... one reply shows \(Self.maxReadBytes) bytes of it at most; continue with offset \(next)\n"
        } else if !window.ends {
            if let total = window.total {
                output += "... \(total - next + 1) more lines; continue with offset \(next)\n"
            } else {
                output += "... more lines; continue with offset \(next)\n"
            }
        }
        return output
    }

    /// The lines of one file a reply shows, and how far the file goes.
    private struct FileWindow {
        /// The lines shown, in order, and the number of the first of them.
        var lines: [String] = []
        var firstLine = 1
        /// The file's last line is one of them.
        var ends = false
        /// The byte budget ran out inside the window.
        var bytesCut = false
        /// Lines the file has: known when it was read to the end, and nil
        /// otherwise, which is any window that stopped early.
        var total: Int?
    }

    /// The window of a file, held whole while it is small enough and read a
    /// piece at a time when it is not, so a file of any size can be read.
    private func readWindow(_ canonical: String, offset: Int, limit: Int) throws -> FileWindow {
        let file = try openRegularFile(canonical)
        defer { close(file.descriptor) }
        if file.size <= Self.maxReadBytes {
            let (data, ends) = try readAll(file.descriptor, upTo: Self.maxReadBytes)
            if ends {
                if data.prefix(8192).contains(0) {
                    throw ToolArgumentError("\(shown(canonical)) is a binary file")
                }
                return window(of: data, offset: offset, limit: limit)
            }
        }
        return try streamedWindow(canonical, descriptor: file.descriptor, offset: offset, limit: limit)
    }

    /// The window of a file held whole, which knows where the file ends.
    private func window(of data: Data, offset: Int, limit: Int) -> FileWindow {
        let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
        var window = FileWindow()
        window.firstLine = offset
        window.total = lines.count
        window.ends = true
        guard offset <= lines.count else { return window }
        window.lines = Array(lines[(offset - 1) ..< min(lines.count, offset - 1 + limit)])
        window.ends = offset - 1 + window.lines.count == lines.count
        return window
    }

    /// The window of a file too large to hold whole: read a piece at a time,
    /// count the lines, and keep only the ones asked for, so the memory used
    /// is one piece and the window, never the file.
    private func streamedWindow(
        _ canonical: String,
        descriptor: Int32,
        offset: Int,
        limit: Int
    ) throws -> FileWindow {
        _ = lseek(descriptor, 0, SEEK_SET)
        var window = FileWindow()
        window.firstLine = offset
        var piece = [UInt8](repeating: 0, count: 64 * 1024)
        /// The line being read: kept only while it is a line the window
        /// shows, so the bytes of lines before the window are never held.
        var pending = [UInt8]()
        var lineNumber = 1
        var shownBytes = 0
        var first = true

        /// One finished line: keeps it when the window shows it, and answers
        /// false when the window is as full as it may be.
        func emit(_ line: [UInt8]) -> Bool {
            guard lineNumber >= offset else { return true }
            guard shownBytes + line.count <= Self.maxReadBytes else {
                window.bytesCut = true
                return false
            }
            window.lines.append(String(decoding: line, as: UTF8.self))
            shownBytes += line.count + 1
            return window.lines.count < limit
        }

        reading: while true {
            let count = try fill(descriptor, &piece)
            if count == 0 {
                // The end: what follows the last newline is a line too, and
                // read to the end the number of lines is known.
                _ = emit(pending)
                window.ends = true
                window.total = lineNumber
                break reading
            }
            if first {
                first = false
                if piece[0 ..< min(count, 8192)].contains(0) {
                    throw ToolArgumentError("\(shown(canonical)) is a binary file")
                }
            }
            for index in 0 ..< count {
                if piece[index] == 0x0A {
                    if !emit(pending) {
                        // Full at a line's end: reading one byte more says
                        // whether that line was the file's last.
                        let following = try fill(descriptor, &piece)
                        window.ends = following == 0
                        window.total = window.ends ? lineNumber : nil
                        break reading
                    }
                    pending.removeAll(keepingCapacity: true)
                    lineNumber += 1
                } else if lineNumber >= offset {
                    pending.append(piece[index])
                }
            }
        }
        return window
    }

    /// Up to `limit` bytes from a descriptor, and whether the file ended
    /// within them.
    private func readAll(_ descriptor: Int32, upTo limit: Int) throws -> (data: Data, ends: Bool) {
        var data = Data()
        var piece = [UInt8](repeating: 0, count: 64 * 1024)
        while data.count <= limit {
            let count = try fill(descriptor, &piece)
            if count == 0 { return (data, true) }
            data.append(contentsOf: piece[0 ..< count])
        }
        return (data, false)
    }

    /// One read into `piece`, answering how many bytes it holds; 0 at the end
    /// of the file. Only the bytes the file has are touched, which is what
    /// makes reading a large file cost one piece of memory.
    private func fill(_ descriptor: Int32, _ piece: inout [UInt8]) throws -> Int {
        let count = piece.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, $0.count) }
        guard count >= 0 else {
            throw PathPolicyError.io("could not read the file: \(String(cString: strerror(errno)))")
        }
        return count
    }

    /// An image file as file_read shows it, a picture; nil when the file is
    /// not one, and file_read reads it as text.
    func readImage(_ arguments: JSONValue) throws -> FileImage? {
        let path = try arguments.requireString("path")
        let real = try root.resolveExisting(path)
        let file = try openRegularFile(real)
        defer { close(file.descriptor) }
        let handle = FileHandle(fileDescriptor: file.descriptor, closeOnDealloc: false)
        let head = try handle.read(upToCount: FileImage.sniffedBytes) ?? Data()
        guard let format = FileImage.format(of: head) else { return nil }
        let name = shown(real)
        guard file.size <= Self.maxImageFileBytes else {
            throw ToolArgumentError(
                "\(name) is a \(format) image of \(file.size) bytes, over the \(Self.maxImageFileBytes)-byte limit",
            )
        }
        let data = head + handle.readDataToEndOfFile()
        if let image = try FileImage.read(data, frame: arguments.argInt("frame"), name: name) {
            return image
        }
        // Text that begins as an image does is read as text.
        guard !data.prefix(8192).contains(0) else {
            throw ToolArgumentError("\(name) begins as a \(format) image does, but it could not be decoded")
        }
        return nil
    }

    func list(_ arguments: JSONValue) throws -> String {
        let path = arguments.argString("path") ?? "."
        let depth = min(4, max(1, arguments.argInt("depth") ?? 1))
        let real = try root.resolveExisting(path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: real, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw PathPolicyError.notADirectory(path)
        }
        var lines: [String] = []
        walk(real, depth: depth, prefix: "") { entry, isDirectory, indent in
            lines.append("\(indent)\(entry)\(isDirectory ? "/" : "")")
            return lines.count < 2000
        }
        return lines.isEmpty ? "(empty)" : lines.joined(separator: "\n")
    }

    func find(_ arguments: JSONValue) throws -> String {
        let pattern = try arguments.requireString("pattern")
        let path = arguments.argString("path") ?? "."
        let maxResults = min(2000, max(1, arguments.argInt("max_results") ?? 200))
        let real = try root.resolveExisting(path)
        var results: [String] = []
        enumerateFiles(under: real) { file in
            if fnmatch(pattern, (file as NSString).lastPathComponent, 0) == 0 {
                results.append(shown(file))
            }
            return results.count < maxResults
        }
        return results.isEmpty ? "(no matches)" : results.joined(separator: "\n")
    }

    func grep(_ arguments: JSONValue) throws -> String {
        let pattern = try arguments.requireString("pattern")
        let path = arguments.argString("path") ?? "."
        let glob = arguments.argString("glob")
        let maxResults = min(1000, max(1, arguments.argInt("max_results") ?? 100))
        let options: NSRegularExpression.Options = (arguments.argBool("ignore_case") ?? false) ? [.caseInsensitive] : []
        let expression: NSRegularExpression
        do { expression = try NSRegularExpression(pattern: pattern, options: options) } catch {
            throw ToolArgumentError("invalid regular expression: \(pattern)")
        }
        let real = try root.resolveExisting(path)
        let context = min(5, max(0, arguments.argInt("context") ?? 0))
        var results: [String] = []
        var matched = 0

        func search(_ file: String) {
            if let glob, fnmatch(glob, (file as NSString).lastPathComponent, 0) != 0 {
                return
            }
            guard let text = try? readText(file, limit: Self.maxGrepFileBytes) else { return }
            let lines = text.components(separatedBy: "\n")
            // The last line already shown, so windows that touch are not
            // shown twice.
            var shownThrough = -1
            for (index, line) in lines.enumerated() {
                let range = NSRange(line.startIndex..., in: line)
                guard expression.firstMatch(in: line, range: range) != nil else { continue }
                let first = max(index - context, shownThrough + 1)
                let last = min(index + context, lines.count - 1)
                if first <= last {
                    for around in first ... last {
                        let text = lines[around]
                        let excerpt = text.count > 300 ? String(text.prefix(300)) + "…" : text
                        // `:` marks a match, `-` a line around one, as grep does.
                        let mark = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil ? "-" : ":"
                        results.append("\(shown(file))\(mark)\(around + 1)\(mark) \(excerpt)")
                    }
                    shownThrough = last
                }
                matched += 1
                if matched >= maxResults {
                    return
                }
            }
        }

        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: real, isDirectory: &isDirectory)
        if isDirectory.boolValue {
            enumerateFiles(under: real) { file in
                search(file)
                return matched < maxResults
            }
        } else {
            search(real)
        }
        return results.isEmpty ? "(no matches)" : results.joined(separator: "\n")
    }

    // MARK: - Helpers

    /// Reads UTF-8 text from a canonical path inside the root. Refuses
    /// binary files and files over the limit.
    func readText(_ canonical: String, limit: Int = maxReadBytes) throws -> String {
        let data = try readData(canonical, limit: limit)
        if data.prefix(8192).contains(0) {
            throw ToolArgumentError("\(shown(canonical)) is a binary file")
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// The bytes of a regular file at a canonical path inside the root,
    /// opened without following a link. Refuses files over the limit.
    func readData(_ canonical: String, limit: Int) throws -> Data {
        let file = try openRegularFile(canonical)
        defer { close(file.descriptor) }
        guard file.size <= limit else {
            throw ToolArgumentError(
                "\(shown(canonical)) is \(file.size) bytes, over the \(limit)-byte limit",
            )
        }
        // One byte past the limit, for a file that grew since fstat.
        let data = FileHandle(fileDescriptor: file.descriptor, closeOnDealloc: false).readData(ofLength: limit + 1)
        guard data.count <= limit else {
            throw ToolArgumentError("\(shown(canonical)) grew past the \(limit)-byte limit while it was read")
        }
        return data
    }

    /// Opens a canonical path inside the root, without following a link,
    /// when it is a regular file. The caller closes the descriptor.
    private func openRegularFile(_ canonical: String) throws -> (descriptor: Int32, size: Int) {
        guard root.contains(canonical) else { throw PathPolicyError.outsideRoot(canonical) }
        let fd = open(canonical, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            throw PathPolicyError.io("could not open \(shown(canonical)): \(String(cString: strerror(errno)))")
        }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            close(fd)
            throw PathPolicyError.notAFile(shown(canonical))
        }
        return (fd, Int(info.st_size))
    }

    /// `canonical` as results name it: relative to the project, or under
    /// `shownRoot`.
    private func shown(_ canonical: String) -> String {
        let relative = root.relative(canonical)
        guard let shownRoot else { return relative }
        return relative == "." ? shownRoot : (shownRoot as NSString).appendingPathComponent(relative)
    }

    /// Regular files below `directory`, without following links out of the
    /// root and skipping `.git` and build output.
    private func enumerateFiles(under directory: String, _ body: (String) -> Bool) {
        var visited = 0
        var stack = [directory]
        while let current = stack.popLast() {
            guard let entries = try? FileManager.default.contentsOfDirectory(atPath: current) else { continue }
            for entry in entries.sorted() {
                visited += 1
                if visited > Self.maxWalkEntries {
                    return
                }
                if entry == ".git" || entry == ".build" || entry == ".apelin" {
                    continue
                }
                let full = (current as NSString).appendingPathComponent(entry)
                var info = stat()
                guard lstat(full, &info) == 0 else { continue }
                switch info.st_mode & S_IFMT {
                case S_IFDIR: stack.append(full)
                case S_IFREG: if !body(full) {
                        return
                    }
                default: continue // links are not followed
                }
            }
        }
    }

    private func walk(_ directory: String, depth: Int, prefix: String, _ body: (String, Bool, String) -> Bool) {
        guard depth > 0, let entries = try? FileManager.default.contentsOfDirectory(atPath: directory) else { return }
        for entry in entries.sorted() {
            let full = (directory as NSString).appendingPathComponent(entry)
            var info = stat()
            guard lstat(full, &info) == 0 else { continue }
            let kind = info.st_mode & S_IFMT
            let isDirectory = kind == S_IFDIR
            let label = kind == S_IFLNK ? "\(entry) -> (link)" : entry
            if !body(label, isDirectory, prefix) {
                return
            }
            if isDirectory {
                walk(full, depth: depth - 1, prefix: prefix + "  ", body)
            }
        }
    }
}

/// A small line diff for `file_edit` results: the changed hunk with three
/// lines of context, in unified form.
enum LineDiff {
    /// Lines added and removed, as `+a -b`: the first line of every file
    /// tool's result ends with it, and the app reads it from there. Like
    /// `unified`, it counts the one span between the unchanged ends.
    static func counts(old: String, new: String) -> String {
        let a = lines(old)
        let b = lines(new)
        let (prefix, suffix) = span(a, b)
        return "+\(b.count - prefix - suffix) -\(a.count - prefix - suffix)"
    }

    /// How many lines the two versions share at the start, then at the end
    /// of what is left: the changed span lies between them.
    private static func span<T: Equatable>(_ a: [T], _ b: [T]) -> (prefix: Int, suffix: Int) {
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] {
            suffix += 1
        }
        return (prefix, suffix)
    }

    /// Lines of a file, without the empty one after a final newline.
    private static func lines(_ text: String) -> [Substring] {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        if lines.last == "" {
            lines.removeLast()
        }
        return lines
    }

    static func unified(old: String, new: String, path: String) -> String {
        let a = old.components(separatedBy: "\n")
        let b = new.components(separatedBy: "\n")
        let (prefix, suffix) = span(a, b)
        let context = 3
        let start = max(0, prefix - context)
        let aEnd = a.count - suffix
        let bEnd = b.count - suffix
        let aContextEnd = min(a.count, aEnd + context)
        var lines = [
            "--- a/\(path)",
            "+++ b/\(path)",
            "@@ -\(start + 1),\(aContextEnd - start) +\(start + 1),\(min(b.count, bEnd + context) - start) @@",
        ]
        for line in a[start ..< prefix] {
            lines.append(" \(line)")
        }
        for line in a[prefix ..< aEnd] {
            lines.append("-\(line)")
        }
        for line in b[prefix ..< bEnd] {
            lines.append("+\(line)")
        }
        for line in a[aEnd ..< aContextEnd] {
            lines.append(" \(line)")
        }
        if lines.count > 400 {
            return lines.prefix(400).joined(separator: "\n") + "\n… diff truncated"
        }
        return lines.joined(separator: "\n")
    }
}
