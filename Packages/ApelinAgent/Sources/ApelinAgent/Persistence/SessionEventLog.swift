import Foundation
import KWWKAI
import struct ApelinProtocol.AgentAttachment
import struct ApelinProtocol.AgentPlan
// FORK-PERSONALISATION: công cụ todo_update, danh sách việc còn lại (owner, 2026-12-10)
import struct ApelinProtocol.AgentTodoList

public enum SessionStoreError: Error, Equatable, LocalizedError {
    case invalidSessionID(String)
    case corrupt(String)
    case io(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidSessionID(id): "'\(id)' is not a session id"
        case let .corrupt(detail): "session record is damaged: \(detail)"
        case let .io(detail): detail
        }
    }
}

/// What a session directory remembers besides its events. No credential is
/// ever part of it: the provider is named, the key lives in the
/// `CredentialSource`.
public struct SessionMetadata: Sendable, Hashable, Codable {
    public var id: String
    public var project: ProjectIdentity
    public var provider: ProviderConfiguration
    public var mode: ApprovalMode
    public var created: Date

    public init(
        id: String,
        project: ProjectIdentity,
        provider: ProviderConfiguration,
        mode: ApprovalMode,
        created: Date,
    ) {
        self.id = id
        self.project = project
        self.provider = provider
        self.mode = mode
        self.created = created
    }
}

/// The message a run that has not ended was started for, kept at `turn.json`
/// in the session directory while the run is in the middle of it, and removed
/// when the run ends. What it holds is a turn a stopped process left behind:
/// a conversation opening again sends it a second time — the same
/// `messageID`, so the app's row for it is the one it already shows — with
/// the attachments, which name their path in the workspace and are still
/// there.
public struct InterruptedTurn: Codable, Sendable, Hashable {
    public var messageID: UUID
    public var text: String
    /// The conversation of the project that sent it, if one did.
    public var from: String?
    /// The message this one retries, if it does.
    public var retryOf: UUID?
    public var attachments: [AgentAttachment]

    public init(
        messageID: UUID,
        text: String,
        from: String? = nil,
        retryOf: UUID? = nil,
        attachments: [AgentAttachment] = [],
    ) {
        self.messageID = messageID
        self.text = text
        self.from = from
        self.retryOf = retryOf
        self.attachments = attachments
    }
}

/// `~/Documents/wiki.qaq.apelin/sessions/<id>/`: `session.json`,
/// `events.jsonl` (one `SessionEventRecord` per line, sequence numbers from
/// 1, appended before delivery), `transcript.json` (the model
/// conversation, rewritten at the end of every run so a restarted
/// `apelin-agent` resumes it) and `turn.json` (the message a run is in the
/// middle of, written before the model is asked anything and removed when
/// the run ends, so what a stopped process left there is taken up again).
///
/// Streamed text is coalesced before it is written: a `textDelta` or
/// `thinkingDelta` joins the pending record of its kind, which is written
/// once it holds 512 bytes, 250 ms after its first delta, before any other
/// event, and on `close()`. Its record is the same event with longer text,
/// so the text, its order and every message's bounds are what they were,
/// and an older build reads the log as it always has. A process killed
/// mid-stream loses at most that pending record — under 512 bytes, under
/// 250 ms of streamed text —, never any other event: those are on disk
/// before `append` returns.
///
/// The event log is the only thing an app reattaches to: `attach(afterSeq:)`
/// replays from disk and continues live, with no gap and no duplicate, in
/// the file's order. The replay reads the file outside this actor, up to
/// where it ended at the attach; what is written from then on is held for
/// that subscriber and follows once the replay has read the rest, so an
/// append never waits for a replay.
public actor SessionEventLog {
    /// Where the session's files live: a `let` of `URL`, which is immutable
    /// and `Sendable`, so a caller can name the directory without hopping
    /// into the actor — a test writing a damaged `turn.json`, for one.
    public nonisolated let directory: URL
    /// What the log held when it was opened, read in the pass that found
    /// its end: what a session needs to carry on, so nothing reads the log
    /// again for it.
    let opened: Summary
    private let events: URL
    private var nextSeq: UInt64
    /// The bytes the whole lines take up: where the next one goes.
    private var length: UInt64
    private var handle: FileHandle?
    private var pending: PendingDelta?
    /// Writes the pending delta when its 250 ms are up.
    private var deadline: Task<Void, Never>?
    private var subscribers: [UUID: Subscriber] = [:]
    /// Lines decoded in full: by the opening scan, which decodes only the
    /// few `opened` needs, by every replay and by `records(afterSeq:)`.
    /// What a test holds an open to.
    private(set) var decodes: Int
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// A pending delta is written once it holds this many bytes of UTF-8…
    static let recordBytes = 512
    /// …or this long after its first delta.
    static let recordDeadline: Duration = .milliseconds(250)

    /// Streamed text not written yet: one kind's deltas, joined.
    private struct PendingDelta {
        var thinking: Bool
        var text: String
        /// When its first delta came: the record's date.
        var date: Date

        var event: AgentSessionEvent {
            thinking ? .thinkingDelta(text) : .textDelta(text)
        }
    }

    private final class Subscriber {
        let continuation: AsyncStream<SessionEventRecord>.Continuation
        /// While its replay reads the file: the records written since the
        /// attach, yielded once the replay has read the rest.
        var held: [SessionEventRecord]?
        var replay: Task<Void, Never>?

        init(_ continuation: AsyncStream<SessionEventRecord>.Continuation) {
            self.continuation = continuation
        }
    }

    /// Opens (creating if needed) the directory for `sessionID` under
    /// `sessionsRoot`, continuing the sequence after the last valid line.
    public init(sessionsRoot: URL, sessionID: String) throws {
        guard Self.isValidSessionID(sessionID) else { throw SessionStoreError.invalidSessionID(sessionID) }
        let directory = sessionsRoot.appendingPathComponent(sessionID, isDirectory: true)
        try Self.makeDirectory(sessionsRoot)
        try Self.makeDirectory(directory)
        let events = directory.appendingPathComponent("events.jsonl")
        if !FileManager.default.fileExists(atPath: events.path) {
            guard FileManager.default.createFile(atPath: events.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw SessionStoreError.io("could not create \(events.lastPathComponent)")
            }
        }
        let scan = try Self.scan(events)
        let handle = try FileHandle(forWritingTo: events)
        if scan.length < scan.size {
            // Drop a torn last line so the next record starts on its own line.
            try handle.truncate(atOffset: UInt64(scan.length))
        }
        _ = try handle.seekToEnd()
        self.directory = directory
        self.events = events
        self.handle = handle
        opened = scan.summary
        nextSeq = scan.summary.lastSeq + 1
        length = UInt64(scan.length)
        decodes = scan.decodes
    }

    /// Session ids are UUIDs, so one can never name a path.
    public static func isValidSessionID(_ id: String) -> Bool {
        UUID(uuidString: id) != nil
    }

    /// The last record written. A pending delta has no number until it is.
    public var lastSeq: UInt64 {
        nextSeq - 1
    }

    /// Writes the event, the pending delta first, then delivers it. A
    /// `textDelta` or `thinkingDelta` joins the pending record instead,
    /// written as the type's comment says. After `close()` nothing is.
    public func append(_ event: AgentSessionEvent) throws {
        guard handle != nil else { return }
        switch event {
        case let .textDelta(text):
            try join(text, thinking: false)
        case let .thinkingDelta(text):
            try join(text, thinking: true)
        default:
            try flush()
            try write(event, date: Date())
        }
    }

    /// Every record after `afterSeq` from disk, then live ones. It returns
    /// at once; the records already written are read outside this actor.
    public func attach(afterSeq: UInt64) throws -> AsyncStream<SessionEventRecord> {
        try attach(afterSeq: afterSeq, pausing: nil)
    }

    /// `pause`: awaited by the replay after each chunk it has yielded, so a
    /// test can append while one is under way; nil in the worker.
    func attach(
        afterSeq: UInt64,
        pausing pause: (@Sendable () async -> Void)?,
    ) throws -> AsyncStream<SessionEventRecord> {
        guard handle != nil else { throw SessionStoreError.io("the session's event log is closed") }
        let (stream, continuation) = AsyncStream<SessionEventRecord>.makeStream(bufferingPolicy: .unbounded)
        let id = UUID()
        let subscriber = Subscriber(continuation)
        subscribers[id] = subscriber
        continuation.onTermination = { [weak self] _ in
            Task { await self?.detach(id) }
        }
        if afterSeq < lastSeq {
            // Everything written so far lies before `length`; what is
            // written from now on is held until the replay has read that.
            subscriber.held = []
            let (events, length, lastSeq) = (events, length, lastSeq)
            subscriber.replay = Task.detached {
                let decodes = await Self.replay(
                    events,
                    length: length,
                    afterSeq: afterSeq,
                    lastSeq: lastSeq,
                    to: continuation,
                    pausing: pause,
                )
                await self.replayEnded(id, decodes: decodes)
            }
        }
        return stream
    }

    /// Every record after `afterSeq`, read at once with the pending delta
    /// written first: for tests and small logs. A damaged line anywhere but
    /// last is an error here.
    public func records(afterSeq: UInt64) throws -> [SessionEventRecord] {
        try flush()
        let read = try Self.readRecords(events)
        decodes += read.decodes
        return read.records.filter { $0.seq > afterSeq }
    }

    /// Drops every record after `afterSeq`, so a conversation can go back to
    /// a message and be answered again. The event numbers already written
    /// keep their places. Anything listening is ended: the app reattaches
    /// from the new end once the rewind answers.
    public func truncate(afterSeq: UInt64) throws {
        guard handle != nil else { throw SessionStoreError.io("the session's event log is closed") }
        try flush()
        let data = try Data(contentsOf: events)
        var cut = 0
        while cut < data.count {
            let rest = data[cut...]
            guard let newline = rest.firstIndex(of: 0x0A),
                  let record = try? Self.decoder.decode(SessionEventRecord.self, from: Data(rest[..<newline])),
                  record.seq <= afterSeq
            else { break }
            cut = newline + 1
        }
        try writeAtomically(Data(data[..<cut]), name: "events.jsonl")
        for subscriber in subscribers.values {
            subscriber.replay?.cancel()
            subscriber.continuation.finish()
        }
        subscribers.removeAll()
        try handle?.close()
        let handle = try FileHandle(forWritingTo: events)
        _ = try handle.seekToEnd()
        self.handle = handle
        length = UInt64(cut)
        nextSeq = afterSeq + 1
    }

    /// Writes the pending delta, ends every subscriber's stream and closes
    /// the file.
    public func close() {
        try? flush()
        for subscriber in subscribers.values {
            subscriber.replay?.cancel()
            subscriber.continuation.finish()
        }
        subscribers.removeAll()
        try? handle?.close()
        handle = nil
    }

    private func detach(_ id: UUID) {
        subscribers.removeValue(forKey: id)?.replay?.cancel()
    }

    /// The replay has yielded what the file held at the attach: the records
    /// written since follow, and the subscriber is live.
    private func replayEnded(_ id: UUID, decodes: Int) {
        self.decodes += decodes
        guard let subscriber = subscribers[id] else { return }
        for record in subscriber.held ?? [] {
            subscriber.continuation.yield(record)
        }
        subscriber.held = nil
        subscriber.replay = nil
    }

    // MARK: - Writing

    private func join(_ text: String, thinking: Bool) throws {
        if pending?.thinking == !thinking {
            try flush()
        }
        if pending == nil {
            pending = PendingDelta(thinking: thinking, text: "", date: Date())
        }
        pending?.text += text
        if (pending?.text.utf8.count ?? 0) >= Self.recordBytes {
            try flush()
        } else if deadline == nil {
            deadline = Task { [weak self] in
                do { try await Task.sleep(for: Self.recordDeadline) } catch { return }
                await self?.deadlinePassed()
            }
        }
    }

    /// A pending delta's 250 ms are up. A write that fails here is tried
    /// again by the next append, which reports it.
    private func deadlinePassed() {
        // a flush that came first cancelled this deadline
        guard !Task.isCancelled else { return }
        try? flush()
    }

    /// Writes the pending delta, if there is one.
    private func flush() throws {
        deadline?.cancel()
        deadline = nil
        guard let pending else { return }
        try write(pending.event, date: pending.date)
        self.pending = nil
    }

    private func write(_ event: AgentSessionEvent, date: Date) throws {
        guard let handle else { return }
        let record = SessionEventRecord(seq: nextSeq, date: date, event: event)
        var line = try encoder.encode(record)
        line.append(0x0A)
        do {
            try handle.write(contentsOf: line)
        } catch {
            // A line written in part would run into the next one.
            try? handle.truncate(atOffset: length)
            throw error
        }
        length += UInt64(line.count)
        nextSeq += 1
        for subscriber in subscribers.values {
            if subscriber.held == nil {
                subscriber.continuation.yield(record)
            } else {
                subscriber.held?.append(record)
            }
        }
    }

    // MARK: - Metadata and transcript

    public func writeMetadata(_ metadata: SessionMetadata) throws {
        try writeAtomically(encoder.encode(metadata), name: "session.json")
    }

    public func readMetadata() throws -> SessionMetadata? {
        let url = directory.appendingPathComponent("session.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Self.decoder.decode(SessionMetadata.self, from: Data(contentsOf: url))
    }

    public func writeTranscript(_ messages: [Message]) throws {
        try writeAtomically(encoder.encode(messages), name: "transcript.json")
    }

    public func readTranscript() throws -> [Message] {
        let url = directory.appendingPathComponent("transcript.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try Self.decoder.decode([Message].self, from: Data(contentsOf: url))
    }

    /// The plan the session is on, kept beside its transcript: it outlives a
    /// compaction, a model switch and a restart of Apelin, and the `plan`
    /// event in the log carries the same plan to the app's plan bar. A
    /// cleared plan is gone, not an empty one, so it is removed.
    public func writePlan(_ plan: AgentPlan?) throws {
        let url = directory.appendingPathComponent("plan.json")
        guard let plan else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try writeAtomically(encoder.encode(plan), name: "plan.json")
    }

    public func readPlan() throws -> AgentPlan? {
        let url = directory.appendingPathComponent("plan.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Self.decoder.decode(AgentPlan.self, from: Data(contentsOf: url))
    }

    // FORK-PERSONALISATION: công cụ todo_update, danh sách việc còn lại (owner, 2026-12-10)
    /// The to-do list the session is carrying, kept beside its transcript and
    /// its plan: it outlives a compaction, a model switch and a restart of
    /// Apelin, and the `todo` event in the log carries the same list to the
    /// app. A cleared list is gone, not an empty one, so it is removed.
    public func writeTodos(_ list: AgentTodoList?) throws {
        let url = directory.appendingPathComponent("todo.json")
        guard let list else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try writeAtomically(encoder.encode(list), name: "todo.json")
    }

    public func readTodos() throws -> AgentTodoList? {
        let url = directory.appendingPathComponent("todo.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Self.decoder.decode(AgentTodoList.self, from: Data(contentsOf: url))
    }

    /// Writes down the message the run about to start was asked for. It is
    /// written before the model is asked anything, and removed when the run
    /// ends, so a marker left when a process stops is a turn nothing finished.
    public func writeTurn(_ turn: InterruptedTurn) throws {
        try writeAtomically(encoder.encode(turn), name: "turn.json")
    }

    /// The turn a stopped process was in the middle of, if one was. A marker
    /// that does not read is not a turn — nothing can be taken up from it —
    /// so it is removed rather than left to fail at every open.
    public func readTurn() throws -> InterruptedTurn? {
        let url = directory.appendingPathComponent("turn.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try Self.decoder.decode(InterruptedTurn.self, from: Data(contentsOf: url))
        } catch {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }

    /// Removes the marker: the run ended, the app closed the conversation, or
    /// the history holds the message now and taking it up again would send it
    /// twice. Nothing here fails a caller — a marker that is not there is
    /// what was wanted.
    public func clearTurn() {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("turn.json"))
    }

    private func writeAtomically(_ data: Data, name: String) throws {
        let url = directory.appendingPathComponent(name)
        let temporary = directory.appendingPathComponent(".\(name).\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw SessionStoreError.io("could not write \(name)")
        }
        guard rename(temporary.path, url.path) == 0 else {
            unlink(temporary.path)
            throw SessionStoreError.io("could not replace \(name)")
        }
    }

    // MARK: - Helpers

    private static func makeDirectory(_ url: URL) throws {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) {
            guard isDirectory.boolValue else { throw SessionStoreError.io("\(url.lastPathComponent) is not a folder") }
            return
        }
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700],
        )
    }
}
