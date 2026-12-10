import ApelinCore
import Foundation

// FORK-PERSONALISATION: tìm toàn văn trong lịch sử các phiên đã lưu (owner, 2026-12-10)
/// Every session the device has saved, looked through for the words the
/// reader is after. The conversations the app holds a row for are only part of
/// what is on disk: `~/Documents/wiki.qaq.apelin/sessions/<id>/` keeps a
/// session's `events.jsonl` whatever became of its row, so the search reads
/// the store itself rather than the rows.
///
/// A session's log is read a chunk at a time and the reading stops at the
/// first line that holds the words, so a history of hundreds of megabytes is
/// never held in memory and a search that has answered does no more work. What
/// one session holds is one result, the place its log first says the words.
enum SessionHistorySearch {
    /// One saved session as a search lists it: the directory it lives in, the
    /// id its folder is named by, and when its log was last written — what the
    /// results come in order of.
    struct Session: Sendable {
        var id: String
        var directory: URL
        var date: Date
    }

    /// Where a session holds the words.
    struct Hit: Sendable {
        var session: Session
        /// The session's project, from its own `session.json`.
        var projectName: String?
        /// What names the session: the log's own title, else the opening of
        /// its first prompt. Empty for a session that named itself with
        /// neither.
        var title: String
        /// The line the words sit in, cut and marked at both ends
        /// (`TextSearch.line`): what the row shows under the name.
        var line: String
    }

    /// The most results a search answers, however many sessions hold the
    /// words: reading stops once it has them, so a common word in a long
    /// history cannot make the list unbounded.
    static let resultCap = 200

    /// The keys a session's name is read for, in the order such an event
    /// carries them: the words a message holds, an error's message, a notice's
    /// body, a tool call's arguments and result. `_0` is an enum case's single
    /// unlabelled value, which wraps several of them.
    private static let textKeys = ["text", "message", "body", "output", "arguments", "_0", "content"]

    /// The bytes read from a log at a time. A line longer than this is carried
    /// into the next read rather than cut.
    private static let chunkBytes = 1 << 20

    /// Every session under `root`, the newest log first. A folder that is not
    /// a session id, a session with no log and an empty one are left out:
    /// there is nothing in them to find.
    static func sessions(under root: URL) -> [Session] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles],
        ) else { return [] }
        var found: [Session] = []
        for directory in entries {
            guard UUID(uuidString: directory.lastPathComponent) != nil else { continue }
            let log = directory.appendingPathComponent("events.jsonl")
            guard let values = try? log.resourceValues(forKeys: keys),
                  let size = values.fileSize, size > 0
            else { continue }
            found.append(
                Session(
                    id: directory.lastPathComponent,
                    directory: directory,
                    date: values.contentModificationDate ?? .distantPast,
                ),
            )
        }
        return found.sorted { $0.date > $1.date }
    }

    /// The first place `session`'s log holds `query`, nil when it holds it
    /// nowhere. Blocking: it reads the log. Call it off the main thread.
    ///
    /// The oldest match answers first, as `TextSearch.line` promises. While
    /// reading, the two events that name a session are taken as they go by, so
    /// a result found further down is still named.
    static func hit(_ query: String, in session: Session) -> Hit? {
        let needle = TextSearch.folding(query)
        guard !needle.isEmpty else { return nil }
        let log = session.directory.appendingPathComponent("events.jsonl")
        guard let handle = try? FileHandle(forReadingFrom: log) else { return nil }
        defer { try? handle.close() }

        let decoder = JSONDecoder()
        var title: String?
        var prompt: String?
        var pending = Data()

        /// The words of `line`, when they answer; also takes the session's
        /// name from the line when it is one that carries it.
        func read(_ line: Data) -> String? {
            guard let text = String(data: line, encoding: .utf8) else { return nil }
            let names = text.contains("\"promptSubmitted\"") || text.contains("\"titleUpdated\"")
            let holds = names ? false : holdsWords(text, query: query, needle: needle)
            guard names || holds else { return nil }
            guard let record = try? decoder.decode(RawRecord.self, from: line),
                  case let .object(fields) = record.event,
                  let (kind, payload) = fields.first
            else { return nil }
            let words = self.words(of: payload)
            switch kind {
            case "titleUpdated":
                if let words, let first = firstLine(words) { title = first }
            case "promptSubmitted":
                if prompt == nil, let words, let first = firstLine(words) { prompt = first }
            default:
                break
            }
            guard holds || holdsWords(text, query: query, needle: needle), let words else { return nil }
            return TextSearch.line(of: words, holding: query)
        }

        while true {
            if Task.isCancelled { return nil }
            let chunk: Data?
            do { chunk = try handle.read(upToCount: chunkBytes) } catch { return nil }
            guard let chunk, !chunk.isEmpty else { break }
            pending.append(chunk)
            var start = pending.startIndex
            while let newline = pending[start...].firstIndex(of: 0x0A) {
                if let line = read(Data(pending[start..<newline])) {
                    return Hit(
                        session: session,
                        projectName: projectName(of: session.directory),
                        title: title ?? prompt ?? "",
                        line: line,
                    )
                }
                start = pending.index(after: newline)
            }
            pending = Data(pending[start...])
        }
        return nil
    }

    /// Where `query` is looked for, as one result after another, read off the
    /// main thread and stopped at `cap` answers. Ending the sequence stops the
    /// reading: the caller cancels by leaving the loop.
    static func stream(_ query: String, root: URL, cap: Int = resultCap) -> AsyncStream<Hit> {
        AsyncStream { continuation in
            let work = Task.detached(priority: .utility) {
                // A pause before the reading starts, as the sidebar's own
                // content search waits: a reading is not free.
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else {
                    continuation.finish()
                    return
                }
                var found = 0
                for session in sessions(under: root) {
                    if Task.isCancelled { break }
                    guard let hit = hit(query, in: session) else { continue }
                    continuation.yield(hit)
                    found += 1
                    if found >= cap { break }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }

    // MARK: - Reading a line

    /// One line of `events.jsonl`, of which only the event is read: the line's
    /// date and sequence number say nothing a search needs.
    private struct RawRecord: Decodable {
        var event: JSONValue
    }

    /// Whether `text` holds `query`, folded the way `TextSearch` folds. The
    /// fold is only written when the line itself carries a `đ`: that letter is
    /// the one `.diacriticInsensitive` does not fold, and folding every line
    /// would copy a whole history to fold letters none of it has.
    private static func holdsWords(_ text: String, query: String, needle: String) -> Bool {
        if text.contains("đ") || text.contains("Đ") {
            return TextSearch.folding(text).range(of: needle, options: TextSearch.options) != nil
        }
        return text.range(of: query, options: TextSearch.options) != nil
    }

    /// The words an event carries, in the order a reader would look for them.
    /// A case whose single value wraps a record is unwrapped (`_0`), so a tool
    /// call's arguments and a tool result's output are found like a message's
    /// text. Nil for an event that carries no words at all.
    private static func words(of value: JSONValue) -> String? {
        switch value {
        case let .string(text):
            return text
        case let .object(fields):
            for key in textKeys {
                if let nested = fields[key], let text = words(of: nested) { return text }
            }
            return nil
        case let .array(items):
            for item in items {
                if let text = words(of: item) { return text }
            }
            return nil
        default:
            return nil
        }
    }

    /// The first line of `text`, trimmed and cut to a title's length: what
    /// names a session that named itself with a message. Nil when there is
    /// nothing but space on it.
    private static func firstLine(_ text: String) -> String? {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(80))
    }

    /// The session's project, from the small `session.json` beside its log.
    private static func projectName(of directory: URL) -> String? {
        let url = directory.appendingPathComponent("session.json")
        guard let data = try? Data(contentsOf: url),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data),
              case let .object(fields) = value,
              let project = fields["project"],
              case let .object(fields) = project
        else { return nil }
        return fields["name"]?.stringValue
    }
}
