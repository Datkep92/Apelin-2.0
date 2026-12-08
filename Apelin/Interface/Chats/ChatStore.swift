import ApelinCore
import ApelinProtocol
import Foundation
import os

struct ChatRecord: Codable, Sendable {
    var summary: ChatSummary
    var draft = ComposerDraft()
    var sessionID: String?
    var task: TaskHandle?
    /// Only ever appended to (`take`): the runtime's transcript of them reads
    /// on from the ones it has read (`ChatTranscriptCache`).
    var events: [TaskEvent] = []
    /// Whether this record's `events` have been read from disk. Runtime flag;
    /// absent in older files (defaults to false, and `hasEventsOnDisk` checks
    /// the events file).
    var eventsLoaded: Bool = false
    /// How many events the append-only transcript holds, and a short fingerprint
    /// of its last one. Both stay in the small summary file so an ordinary save
    /// can add the new events instead of rewriting the whole transcript. Older
    /// files have neither and are converted once, on their next save.
    var eventsOnDisk: Int?
    var eventsTail: String?
    /// Byte length of the transcript when the two fields above were written.
    /// Checked against the file on every save: a summary that lags behind the
    /// file would make the next append start too early and write the same
    /// stretch of events a second time. Absent from older summaries.
    var eventsBytes: Int?
    /// Messages sent and not yet echoed by the host, oldest first: shown at
    /// once, and kept on disk until their `prompt` or `queued` event comes
    /// back, so a kill mid-send loses none. Absent from older files.
    var sending: [ComposerDraft]?
    /// Set while the task of a reopened session replays the history
    /// `events` already hold (`reopen(as:)`). Absent from older files.
    var replay: SessionReplay?
    /// The model this conversation runs on: nil for an older conversation,
    /// which takes the reader's current one. Added per-conversation model
    /// support; absent from older files.
    var modelSelection: ComposerModelSelection?
    /// Where an automatic retry after a failure another model or key can
    /// answer stands — a spent allowance, or a key the provider refused.
    /// Named `rateLimitRetry` in older files, whose state is dropped; absent
    /// from files older still.
    var retryState: ModelRetryState?
}

extension ChatRecord {
    private enum CodingKeys: String, CodingKey {
        case summary, draft, sessionID, task, events, eventsLoaded, eventsOnDisk, eventsTail, eventsBytes,
             sending, replay, modelSelection, retryState
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // The summary is what the sidebar lists: a file without a readable
        // one is no conversation, and `load` names it and reads the rest.
        summary = try container.decode(ChatSummary.self, forKey: .summary)
        // Everything else is read for what it is, and a value this build
        // cannot decode is dropped rather than failing the whole record: one
        // such value used to empty every conversation's list at launch.
        draft = Self.read(ComposerDraft.self, from: container, forKey: .draft) ?? ComposerDraft()
        sessionID = try container.decodeIfPresent(String.self, forKey: .sessionID)
        task = Self.read(TaskHandle.self, from: container, forKey: .task)
        // Kept strict: inline events are an older file's whole transcript, so
        // a record whose events do not read is left on disk untouched.
        events = try container.decodeIfPresent([TaskEvent].self, forKey: .events) ?? []
        eventsLoaded = try container.decodeIfPresent(Bool.self, forKey: .eventsLoaded) ?? false
        eventsOnDisk = try container.decodeIfPresent(Int.self, forKey: .eventsOnDisk)
        eventsTail = try container.decodeIfPresent(String.self, forKey: .eventsTail)
        eventsBytes = try container.decodeIfPresent(Int.self, forKey: .eventsBytes)
        sending = Self.read([ComposerDraft].self, from: container, forKey: .sending)
        replay = Self.read(SessionReplay.self, from: container, forKey: .replay)
        modelSelection = Self.read(ComposerModelSelection.self, from: container, forKey: .modelSelection)
        retryState = Self.read(ModelRetryState.self, from: container, forKey: .retryState)
    }

    /// The value under `key`, or nil when the file holds none or one this
    /// build cannot decode.
    private static func read<T: Decodable>(
        _ type: T.Type, from container: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys,
    ) -> T? {
        try? container.decodeIfPresent(T.self, forKey: key)
    }
}


/// An automatic retry after a failure another model or key can answer — a
/// model with a spent allowance, or a key the provider refused: the reader's
/// message sent again with the next candidate of `ModelCandidates.fallbackList`
/// — the same model on another configuration of the provider first, which is
/// another key — on its own down the walk's whole list once, one lap, and no
/// further until the reader's own Retry asks for the next lap (`ModelRetryPolicy`
/// `step`). Kept with the conversation so a relaunch remembers what is left of
/// the list and how many tries were spent.
struct ModelRetryState: Codable, Sendable, Equatable {
    /// Models left to try, in fallback order, the next one first: each is
    /// removed as it is sent. Empty means this walk has reached the end of the
    /// list — the reader's own Retry then goes round again from the key in
    /// hand (`ordered`), so the walk is a ring rather than a list that ends.
    var remaining: [ComposerModelSelection]
    /// The walk's own list as it was first built, the same candidates in the
    /// same order, and the key in hand as its first place (`ModelCandidates`
    /// `walkList`): what going round again is read from (`ring(from:)`), seated
    /// at the key in hand each time, and what bounds one automatic run, which
    /// is one lap of it. Absent from a state written before it was kept, and
    /// from a chain whose first list was empty.
    var ordered: [ComposerModelSelection]?
    /// The keys (by `ComposerModelSelection.retryKey`) that have already
    /// failed in this lap. They are never tried again, even after their
    /// cooldown — the reader's own Retry does not revive them, it starts the
    /// next lap (`lap(from:)`), which reads the list on from the key in hand
    /// and so comes back to that key last.
    var triedKeys: Set<String> = []
    /// The text sent again, taken from the message the error answered. Kept
    /// for a state written before the message was read from the
    /// conversation's own events, which is what a retry sends.
    var text: String
    /// How many retries were already sent for this run.
    var attempts = 0
    /// Set while the run the error came from is still going: the next model
    /// is sent when it ends. Absent from older files.
    var awaitingTurn: Bool?
    /// Set together with `awaitingTurn` when the retry that waits is the
    /// reader's own: the send that follows the wait counts as theirs again, so
    /// one message's automatic budget does not drop the tap they made. Absent
    /// from older files.
    var askedByReader: Bool?
    /// What the failure was, as far as its wording says
    /// (`ModelRetrySignal.kind(of:)`): it decides whether an automatic retry
    /// runs at all and how long the candidate that failed is left alone.
    /// Absent from older files, and from a state whose failure named nothing.
    var kind: ModelFailureKind?
    /// The candidates that failed, each until the moment it may be tried
    /// again, by `ComposerModelSelection.retryKey` (`ModelCandidates`). An
    /// automatic retry steps over one still waiting; the reader's own Retry
    /// takes it anyway, since they asked.
    var cooldowns: [String: Date]?
}

extension ModelRetryState {
    private enum CodingKeys: String, CodingKey {
        case remaining, ordered, triedKeys, text, attempts, awaitingTurn, askedByReader,
             kind, cooldowns
    }

    /// Reads what the file holds and no more: a value added by a later build
    /// (`triedKeys`) or one this build cannot name (`kind`) costs that value
    /// alone. A state written before `triedKeys` existed used to fail its
    /// whole record, and with it every conversation in the sidebar.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        remaining = ((try? container.decode([TolerantValue<ComposerModelSelection>].self, forKey: .remaining)) ?? [])
            .compactMap { $0.value }
        triedKeys = (try? container.decode(Set<String>.self, forKey: .triedKeys)) ?? []
        // A list absent from the file stays absent, rather than reading as an
        // empty one: the walk's own list is what the reader's Retry goes round
        // once every candidate is spent, and "no list kept" is not a list that
        // holds nothing.
        ordered = (try? container.decode([TolerantValue<ComposerModelSelection>].self, forKey: .ordered))
            .map { $0.compactMap { $0.value } }
        text = (try? container.decode(String.self, forKey: .text)) ?? ""
        attempts = (try? container.decode(Int.self, forKey: .attempts)) ?? 0
        awaitingTurn = try? container.decodeIfPresent(Bool.self, forKey: .awaitingTurn)
        askedByReader = try? container.decodeIfPresent(Bool.self, forKey: .askedByReader)
        kind = try? container.decodeIfPresent(ModelFailureKind.self, forKey: .kind)
        cooldowns = try? container.decodeIfPresent([String: Date].self, forKey: .cooldowns)
    }
}

/// One element of a list read on its own, so a value this build cannot decode
/// costs that element rather than the list that holds it.
struct TolerantValue<Wrapped: Decodable>: Decodable {
    let value: Wrapped?

    init(from decoder: Decoder) throws {
        value = try? Wrapped(from: decoder)
    }
}

/// The replay a reopened session's task starts with: every event of the
/// session again, renumbered and newly timed, before anything new. It ends
/// at the first user message or compaction the conversation has not seen:
/// Compact… reopens a stopped session too, with no message after it. It
/// also ends where the task does, when the task stops before getting that
/// far: its worker died, the host stopped, or a second open of the session
/// failed.
struct SessionReplay: Codable, Sendable {
    private static let userMessageKinds: Set<String> = ["prompt", "steer"]
    private static let compactionKind = "compactionStarted"

    /// How far the task has been read.
    var cursor = EventSeq.start
    /// The user messages still to come again: those with an id, and how many
    /// without one (a steer, or a message another conversation sent).
    private var messageIDs: Set<UUID> = []
    private var unnamedMessages = 0
    /// The compactions still to come again. Absent from older files, which
    /// have none.
    private var compactions: Int?

    /// The replay of a session whose history is `events`.
    init(of events: [TaskEvent]) {
        for event in events where Self.userMessageKinds.contains(event.kind) {
            if let id = ChatTranscript.userMessageID(of: event) {
                messageIDs.insert(id)
            } else {
                unnamedMessages += 1
            }
        }
        compactions = events.count { $0.kind == Self.compactionKind }
    }

    /// Whether `event` is still part of the replay, counting off the user
    /// message it repeats. The `state` a task ends with never is: the
    /// worker replays only the states an approval sets, so one that ends
    /// the task is this task's own end, and the turn ends on it as in a
    /// first task.
    mutating func replays(_ event: TaskEvent) -> Bool {
        if ChatTranscript.endsTask(event) {
            return false
        }
        if event.kind == Self.compactionKind {
            guard let remaining = compactions, remaining > 0 else { return false }
            compactions = remaining - 1
            return true
        }
        guard Self.userMessageKinds.contains(event.kind) else { return true }
        if let id = ChatTranscript.userMessageID(of: event) {
            return messageIDs.remove(id) != nil
        }
        guard unnamedMessages > 0 else { return false }
        unnamedMessages -= 1
        return true
    }
}

extension ChatRecord {
    /// `message` sent by the reader, shown at once from `sending` until the
    /// host echoes it, the composer emptied if it held that draft. Writing
    /// in a conversation is what moves it up the sidebar (`lastInteraction`).
    mutating func submit(_ message: ComposerDraft, at now: Date = Date()) {
        sending = (sending ?? []) + [message]
        if draft.id == message.id {
            draft = ComposerDraft()
        }
        summary.lastInteraction = now
        _ = summary.markRead()
    }

    /// Takes out of `sending` each message `events` echo, and returns it
    /// with the event that echoed it. A draft put back by
    /// `reclaimUnsent` that the host did take is emptied too, unless its
    /// text was changed since.
    mutating func takeEchoed(by events: [TaskEvent]) -> [(draft: ComposerDraft, event: TaskEvent)] {
        var echoed: [(draft: ComposerDraft, event: TaskEvent)] = []
        for event in events {
            guard let id = ChatTranscript.userMessageID(of: event) else { continue }
            if let index = sending?.firstIndex(where: { $0.id == id }), let draft = sending?.remove(at: index) {
                echoed.append((draft, event))
            }
            if draft.id == id, draft.text == event.payload?["text"]?.stringValue ?? "" {
                draft = ComposerDraft()
            }
        }
        if sending?.isEmpty == true {
            sending = nil
        }
        return echoed
    }

    /// A send that failed: the message leaves `sending`, and its draft
    /// returns if nothing was typed since and the host did not record it
    /// before failing (its event shows it then). Returns whether it did.
    mutating func takeBack(_ message: ComposerDraft) -> Bool {
        sending?.removeAll { $0.id == message.id }
        if sending?.isEmpty == true {
            sending = nil
        }
        let recorded = events.contains { ChatTranscript.userMessageID(of: $0) == message.id }
        guard !recorded, draft.text.isEmpty, draft.attachments.isEmpty else { return false }
        draft = message
        return true
    }

    /// The session is now `task`. One that is not the task `events` came
    /// from belongs to a reopened session, and starts by replaying the whole
    /// history under its own numbering; `events` already hold it, so `take`
    /// reads past that replay instead of showing it again. With no history
    /// there is nothing to read past: a first task's events are all new,
    /// an error before its first prompt included.
    mutating func reopen(as task: TaskHandle) {
        guard self.task != task else { return }
        self.task = task
        replay = events.isEmpty ? nil : SessionReplay(of: events)
    }

    /// Where reading the session's task goes on from.
    var cursor: EventSeq {
        replay?.cursor ?? events.last?.seq ?? .start
    }

    /// Adds the events of `batch` past the cursor, less a reopened task's
    /// replay, and returns them.
    mutating func take(_ batch: [TaskEvent]) -> [TaskEvent] {
        let fresh = batch.filter { $0.seq > cursor }
        guard var replay else {
            events += fresh
            return fresh
        }
        for (index, event) in fresh.enumerated() {
            guard replay.replays(event) else {
                self.replay = nil
                let taken = Array(fresh[index...])
                events += taken
                return taken
            }
            replay.cursor = event.seq
        }
        self.replay = replay
        return []
    }

    /// Where the end of the finished task `batch` answered for is, when this
    /// conversation read past it: the cursor is there, and its transcript
    /// still runs a turn (`isWorking`) though the task has ended. An earlier
    /// version read the `state` a reopened session's task ended with during
    /// its replay as part of the replay, and moved the cursor past it,
    /// where no attach brings it again. The host appends nothing after that
    /// `state`, so it is the task's last event, at `batch.lastSeq`. Nil
    /// when nothing is missing.
    func missedEnd(of batch: TaskEventBatch, isWorking: Bool) -> EventSeq? {
        guard isWorking, batch.finished, batch.lastSeq > .start, cursor >= batch.lastSeq else { return nil }
        return batch.lastSeq
    }

    /// Takes `end`, read again from the task, as the end `missedEnd` found
    /// at `seq`: that one event, once, which ends a replay still waiting.
    /// Nil, or anything but a `state` that ends the task at `seq`, is left
    /// out. Either way the row stops working, since the task has ended.
    /// Returns whether it took the event.
    @discardableResult
    mutating func takeMissedEnd(_ end: TaskEvent?, at seq: EventSeq) -> Bool {
        summary.isWorking = false
        guard let end, end.seq == seq, ChatTranscript.endsTask(end), events.last != end else { return false }
        replay = nil
        events.append(end)
        return true
    }

    /// After a relaunch, what is still in `sending` may never have reached
    /// the host, so it goes back to the draft, before anything typed after
    /// it. A lone message keeps its id: if the host did take it, sending it
    /// again is not a second message, and its echo empties the draft.
    mutating func reclaimUnsent() {
        _ = takeEchoed(by: events)
        guard let unsent = sending else { return }
        sending = nil
        let parts = (unsent + [draft]).filter { !$0.text.isEmpty || !$0.attachments.isEmpty }
        if parts.count == 1, let only = parts.first {
            draft = only
        } else {
            draft = ComposerDraft(text: parts.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n"),
                                  attachments: parts.flatMap(\.attachments))
        }
    }
}

/// One conversation this build cannot read is named here and left on disk as
/// it is: it is not a reason to lose the others.
private let chatStoreLog = Logger(subsystem: "wiki.qaq.apelin", category: "chat-store")

/// Serial disk writes keep a slow earlier save from replacing a newer transcript.
actor ChatStore {
    private let folder: DataFolder
    private var revisions: [UUID: Int] = [:]

    init(folder: DataFolder) {
        self.folder = folder
    }

    func load() throws -> [ChatRecord] {
        let directory = folder.root.appendingPathComponent("Chats")
        try folder.makeLevels(to: directory)
        guard let directoryPath = CanonicalPath.resolve(directory.path) else { throw CocoaError(.fileReadNoSuchFile) }
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" && UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil }
        var result: [ChatRecord] = []
        for url in urls {
            guard UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil,
                  let path = CanonicalPath.resolve(url.path),
                  CanonicalPath.isCanonical(path, inside: directoryPath)
            else { continue }
            do {
                var record = try JSONDecoder().decode(ChatRecord.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
                let id = record.summary.id
                let oldURL = Self.oldEventsURL(directory, id)
                let jsonlURL = Self.eventsURL(directory, id)
                // Migration from the old single-file format: move events out
                // into the append-only form, once, without reading any other
                // conversation's transcript at launch.
                if !record.events.isEmpty {
                    if !FileManager.default.fileExists(atPath: jsonlURL.path) {
                        try Self.writeJSONL(record.events, to: jsonlURL, append: false)
                        record.eventsOnDisk = record.events.count
                        record.eventsTail = record.events.last.flatMap(Self.fingerprint)
                        record.eventsBytes = Self.fileSize(jsonlURL)
                    }
                    try? FileManager.default.removeItem(at: oldURL)
                    record.events = []
                    record.eventsLoaded = false
                    let summaryData = try JSONEncoder().encode(record)
                    try summaryData.write(to: url, options: .atomic)
                } else if FileManager.default.fileExists(atPath: jsonlURL.path)
                            || FileManager.default.fileExists(atPath: oldURL.path) {
                    record.eventsLoaded = false
                } else {
                    record.eventsLoaded = true
                }
                result.append(record)
            } catch {
                // One file this build cannot read costs its own conversation,
                // never the list: it stays on disk as it is, named here, so
                // the reader can still be told which one and a later build or
                // a report can read it again.
                chatStoreLog.error("""
                    chat \(url.lastPathComponent, privacy: .public) not read: \
                    \(String(describing: error), privacy: .public)
                    """)
            }
        }
        return result
    }

    /// Where a save left the transcript, so the caller's copy can append next
    /// time instead of reading the whole file back to find out where it ends.
    struct TranscriptStamp: Equatable, Sendable {
        var eventsOnDisk: Int
        var eventsTail: String?
        var eventsBytes: Int
    }

    /// Answers where the transcript was left, or nil when the record's events
    /// are not in memory and the summary alone was written.
    @discardableResult
    func save(_ record: ChatRecord, revision: Int) throws -> TranscriptStamp? {
        let id = record.summary.id
        guard revision > (revisions[id] ?? -1) else { return nil }
        let directory = folder.root.appendingPathComponent("Chats")
        try folder.makeLevels(to: directory)
        let oldURL = Self.oldEventsURL(directory, id)
        let jsonlURL = Self.eventsURL(directory, id)
        var summaryRecord = record
        summaryRecord.events = []
        var stamp: TranscriptStamp?
        /// Whether this save left a file longer than the record on purpose
        /// (the interrupted-save case below). Its summary describes the file,
        /// not the record, and the caller gets no stamp for it.
        var keptLongerFile = false

        // A loaded transcript is append-only: only the events after the ones
        // already on disk are written. A rewind, a missing tail hash or a torn
        // last line falls back to one full rewrite; an ordinary streaming save
        // of a 17 MB conversation writes a few kilobytes instead.
        if record.eventsLoaded {
            if record.events.isEmpty {
                try? FileManager.default.removeItem(at: jsonlURL)
                try? FileManager.default.removeItem(at: oldURL)
                summaryRecord.eventsOnDisk = 0
                summaryRecord.eventsTail = nil
                summaryRecord.eventsBytes = 0
                stamp = TranscriptStamp(eventsOnDisk: 0, eventsTail: nil, eventsBytes: 0)
            } else {
                // The summary is a cache of the transcript, not the truth. A
                // save that appended events but failed before writing the
                // summary leaves its count and tail behind; appending from
                // that old count is what wrote a stretch of a conversation
                // twice. Checking the file's real byte length keeps an
                // ordinary save cheap and repairs a stale summary from this
                // one transcript before anything is appended.
                let jsonlExists = FileManager.default.fileExists(atPath: jsonlURL.path)
                let actualBytes = jsonlExists ? Self.fileSize(jsonlURL) : nil
                var onDisk = record.eventsOnDisk
                var tail = record.eventsTail
                var bytes = record.eventsBytes
                // A caller that carries no disk metadata at all is asking for
                // a fresh transcript (a rewind), so it replaces the file. A
                // caller with metadata that no longer matches the file is the
                // interrupted-save case: the extra events on disk are history
                // a shorter record must not erase.
                let supplied = record.eventsOnDisk != nil && tail != nil && bytes != nil
                var trusted = supplied && jsonlExists && actualBytes != nil && actualBytes == bytes
                // A matching byte length does not make the count right: a
                // summary left behind by an interrupted save can name fewer
                // events than the file it describes, and its tail is then not
                // the record's event at that position. Appending from that
                // count, or replacing the last line from it, writes a stretch
                // of the conversation twice, so the file is asked instead.
                if trusted, let onDisk = record.eventsOnDisk, onDisk > 0,
                   onDisk < record.events.count,
                   record.eventsTail != Self.fingerprint(record.events[onDisk - 1]) {
                    trusted = false
                }
                if !trusted {
                    if jsonlExists, let actualBytes, let diskEvents = try? Self.readJSONL(jsonlURL) {
                        onDisk = diskEvents.count
                        tail = diskEvents.last.flatMap(Self.fingerprint)
                        bytes = actualBytes
                    } else if let data = try? Data(contentsOf: oldURL),
                              let oldEvents = try? JSONDecoder().decode([TaskEvent].self, from: data) {
                        try Self.writeJSONL(oldEvents, to: jsonlURL, append: false)
                        onDisk = oldEvents.count
                        tail = oldEvents.last.flatMap(Self.fingerprint)
                        bytes = Self.fileSize(jsonlURL)
                    } else {
                        onDisk = 0
                        tail = nil
                        bytes = 0
                    }
                }
                let saved = onDisk ?? 0
                let sameTail = saved > 0 && saved <= record.events.count
                    && tail == Self.fingerprint(record.events[saved - 1])
                if sameTail && Self.jsonlIsWhole(jsonlURL) {
                    let suffix = Array(record.events[saved...])
                    if !suffix.isEmpty {
                        try Self.writeJSONL(suffix, to: jsonlURL, append: true)
                    }
                } else if trusted, saved > 0, saved <= record.events.count,
                          Self.replaceLastLine(Array(record.events[(saved - 1)...]), to: jsonlURL) {
                    // The last line was updated rather than another appended:
                    // a reply still being written rewrites its own event. Only
                    // that line is written, never the transcript — this is the
                    // save that used to rewrite a whole conversation per token.
                } else if !supplied || trusted || saved <= record.events.count {
                    // No metadata is a rewind and a trusted summary longer than
                    // this record is one too: the shorter record is the
                    // intention, so the whole transcript is replaced. When
                    // metadata was supplied but did not match the file, the
                    // events on disk are history a shorter record must not
                    // erase.
                    try Self.writeJSONL(record.events, to: jsonlURL, append: false)
                } else {
                    // The file holds events this record does not. Rewriting it
                    // from a shorter record would lose history: keep the file
                    // and let a later load bring the record up to date.
                    keptLongerFile = true
                    chatStoreLog.warning("""
                        chat \(id.uuidString, privacy: .public) kept its transcript: \
                        \(saved, privacy: .public) on disk, \
                        \(record.events.count, privacy: .public) in memory
                        """)
                }
                try? FileManager.default.removeItem(at: oldURL)
                // The summary must describe the file as this save left it. A
                // rewind that replaced a longer file otherwise leaves its old
                // count and its old byte length behind, and a later save reads
                // that stale stamp as a match and appends what the file holds.
                if keptLongerFile {
                    summaryRecord.eventsOnDisk = saved
                    summaryRecord.eventsTail = tail
                } else {
                    summaryRecord.eventsOnDisk = record.events.count
                    summaryRecord.eventsTail = record.events.last.flatMap(Self.fingerprint)
                }
                summaryRecord.eventsBytes = Self.fileSize(jsonlURL) ?? bytes
                // The caller's copy can append next time only while it still
                // holds every event the file holds. A file deliberately kept
                // longer than the record is left without a stamp: adopting its
                // count would let the next save call a shorter transcript
                // trusted and erase the history this one kept.
                if !keptLongerFile {
                    stamp = TranscriptStamp(
                        eventsOnDisk: record.events.count,
                        eventsTail: summaryRecord.eventsTail,
                        eventsBytes: summaryRecord.eventsBytes ?? 0,
                    )
                }
            }
        }
        let summaryData = try JSONEncoder().encode(summaryRecord)
        try summaryData.write(to: directory.appendingPathComponent(id.uuidString + ".json"), options: .atomic)
        revisions[id] = revision
        return stamp
    }

    func remove(_ id: UUID) throws {
        do {
            try FileManager.default.removeItem(
                at: folder.root.appendingPathComponent("Chats/" + id.uuidString + ".json"),
            )
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // Deleting before the first queued save is also a successful delete.
        }
        let directory = folder.root.appendingPathComponent("Chats")
        try? FileManager.default.removeItem(at: Self.oldEventsURL(directory, id))
        try? FileManager.default.removeItem(at: Self.eventsURL(directory, id))
        revisions[id] = Int.max
    }

    func loadEvents(for id: UUID) throws -> [TaskEvent] {
        let directory = folder.root.appendingPathComponent("Chats")
        let jsonlURL = Self.eventsURL(directory, id)
        let oldURL = Self.oldEventsURL(directory, id)
        if FileManager.default.fileExists(atPath: jsonlURL.path) {
            return try Self.readJSONL(jsonlURL)
        }
        guard FileManager.default.fileExists(atPath: oldURL.path) else { return [] }
        let data = try Data(contentsOf: oldURL)
        return try JSONDecoder().decode([TaskEvent].self, from: data)
    }

    /// The synchronous path the runtime uses while opening a chat on the main
    /// actor. It reads one conversation's transcript, never all of them.
    nonisolated func loadEventsSync(for id: UUID) -> [TaskEvent]? {
        let directory = folder.root.appendingPathComponent("Chats")
        let jsonlURL = Self.eventsURL(directory, id)
        if FileManager.default.fileExists(atPath: jsonlURL.path) {
            return try? Self.readJSONL(jsonlURL)
        }
        let oldURL = Self.oldEventsURL(directory, id)
        guard FileManager.default.fileExists(atPath: oldURL.path),
              let data = try? Data(contentsOf: oldURL)
        else { return nil }
        return try? JSONDecoder().decode([TaskEvent].self, from: data)
    }

    func hasEventsFile(for id: UUID) -> Bool {
        Self.hasEventsFile(folder.root.appendingPathComponent("Chats"), id)
    }

    nonisolated func hasEventsFileSync(for id: UUID) -> Bool {
        Self.hasEventsFile(folder.root.appendingPathComponent("Chats"), id)
    }

    func removeEvents(for id: UUID) throws {
        let directory = folder.root.appendingPathComponent("Chats")
        try? FileManager.default.removeItem(at: Self.oldEventsURL(directory, id))
        try? FileManager.default.removeItem(at: Self.eventsURL(directory, id))
    }

    private static func eventsURL(_ directory: URL, _ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".events.jsonl")
    }

    private static func oldEventsURL(_ directory: URL, _ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".events.json")
    }

    private static func hasEventsFile(_ directory: URL, _ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: eventsURL(directory, id).path)
            || FileManager.default.fileExists(atPath: oldEventsURL(directory, id).path)
    }

    /// One JSON object per line, in order. A last line without its newline was
    /// cut short by a crash and is left out; the next save rewrites the file.
    ///
    /// Read a chunk at a time: a long conversation's transcript is tens of
    /// megabytes, and reading it into one `Data` and again into a byte array
    /// held two more copies of it in memory for as long as the decoding took.
    private static func readJSONL(_ url: URL) throws -> [TaskEvent] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let chunkBytes = 1 << 20
        let decoder = JSONDecoder()
        var result: [TaskEvent] = []
        var pending = Data()
        while true {
            let chunk: Data?
            do { chunk = try handle.read(upToCount: chunkBytes) } catch { break }
            guard let chunk, !chunk.isEmpty else { break }
            pending.append(chunk)
            var start = pending.startIndex
            while let newline = pending[start...].firstIndex(of: 0x0A) {
                if let event = try? decoder.decode(TaskEvent.self, from: Data(pending[start..<newline])) {
                    result.append(event)
                }
                start = pending.index(after: newline)
            }
            // A line longer than a chunk is carried into the next read.
            pending = Data(pending[start...])
        }
        return result
    }

    /// Replaces the file's last line with `events`, reading back only the tail
    /// a line can occupy instead of the transcript. Answers false when the last
    /// line is longer than that window, so the caller rewrites the file.
    private static func replaceLastLine(
        _ events: [TaskEvent],
        to url: URL,
        window: Int = 4 << 20,
    ) -> Bool {
        guard !events.isEmpty, let handle = try? FileHandle(forUpdating: url) else { return false }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size > 0 else { return false }
        let from = size > UInt64(window) ? size - UInt64(window) : 0
        guard (try? handle.seek(toOffset: from)) != nil,
              let windowData = try? handle.read(upToCount: Int(size - from)),
              windowData.count == Int(size - from)
        else { return false }
        let bytes = [UInt8](windowData)
        // The file ends with a newline, so the line to replace starts after the
        // newline before it.
        let lineStart: Int
        if let previous = bytes.dropLast().lastIndex(of: 0x0A) {
            lineStart = previous + 1
        } else if from == 0 {
            lineStart = 0
        } else {
            return false
        }
        let encoder = JSONEncoder()
        var data = Data()
        for event in events {
            guard let line = try? encoder.encode(event) else { return false }
            data.append(line)
            data.append(0x0A)
        }
        let offset = from + UInt64(lineStart)
        guard (try? handle.truncate(atOffset: offset)) != nil,
              (try? handle.seek(toOffset: offset)) != nil,
              (try? handle.write(contentsOf: data)) != nil
        else { return false }
        return true
    }

    private static func writeJSONL(_ events: [TaskEvent], to url: URL, append: Bool) throws {
        let encoder = JSONEncoder()
        var data = Data()
        for event in events {
            data.append(try encoder.encode(event))
            data.append(0x0A)
        }
        if append && FileManager.default.fileExists(atPath: url.path) {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
        } else {
            try data.write(to: url, options: .atomic)
        }
    }

    /// The file's real length, read from its metadata: a save decides from this
    /// whether the small summary still describes the transcript on disk.
    private static func fileSize(_ url: URL) -> Int? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber
        else { return nil }
        return size.intValue
    }

    private static func jsonlIsWhole(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        guard size > 0, (try? handle.seek(toOffset: size - 1)) != nil else { return false }
        let tail: Data?
        do { tail = try handle.read(upToCount: 1) } catch { return false }
        guard let byte = tail?.first else { return false }
        return byte == 0x0A
    }

    /// A short, stable mark of one event: its sequence alone would miss an
    /// edited message, its whole payload is too much to keep in the summary.
    private static func fingerprint(_ event: TaskEvent) -> String? {
        guard let data = try? JSONEncoder().encode(event) else { return nil }
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in data {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}
// Appended during CI fix to ensure ComposerModelSelection is in a registered source file.

import ApelinProtocol
import Foundation

extension Notification.Name {
    static let composerModelSelectionChanged = Notification.Name("wiki.qaq.apelin.composerModelSelectionChanged")
}

/// The model every composer sends with, restored before the catalog loads.
/// Each control of the model row keeps a default of its own: this is the
/// model's, with the catalog's last word on what it offers; the reader's
/// effort and speed are `ComposerModelPreferences`, which only the reader's
/// pick changes. A model that does not offer them is sent the nearest it
/// does, and a later model that offers them gets them back.
struct ComposerModelSelection: Codable, Equatable {
    var provider: AgentProvider
    var model: String
    /// Which saved configuration of `provider` the model belongs to: nil
    /// for its first one, as before configurations had ids. Two Anthropic
    /// API keys pick their models apart through this.
    var profileID: String?
    /// The last catalog snapshot, so the effort control also restores offline.
    var supportedEfforts: [AgentReasoningEffort]
    /// The tiers the model offers, from the same snapshot; absent in a
    /// selection saved before there were any.
    var supportedTiers: [AgentServiceTier]?
    /// The levels are assumed, not listed: the model is one its provider's
    /// catalog says nothing about, so Apelin offers the ordinary OpenAI ones
    /// (`AgentReasoningEffort.assumedLevels`) and sends nothing until the
    /// reader picks. Absent in a selection saved before this existed.
    var effortsAssumed: Bool = false
    /// The effort sent: the reader's where the model offers it, else High,
    /// else its strongest; nil for a model that offers none.
    var effort: AgentReasoningEffort? {
        // An assumed model takes the reader's word alone: no field on the
        // wire until they pick a level, and none again when they pick
        // Default. Nothing here is a level the endpoint is guessed to take —
        // until the control is touched the request stays exactly what it was.
        if effortsAssumed {
            guard ComposerModelPreferences.effortPicked,
                  let chosen = ComposerModelPreferences.effort,
                  supportedEfforts.contains(chosen)
            else { return nil }
            return chosen
        }
        if let chosen = ComposerModelPreferences.effort, supportedEfforts.contains(chosen) {
            return chosen
        }
        return supportedEfforts.contains(.high) ? .high : supportedEfforts.last
    }

    /// The tier sent: the reader's where the model offers it, else the
    /// standard one (nil).
    var tier: AgentServiceTier? {
        ComposerModelPreferences.tier.flatMap { (supportedTiers ?? []).contains($0) ? $0 : nil }
    }

    static var current: Self? {
        get {
            guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
            return try? JSONDecoder().decode(Self.self, from: data)
        }
        set {
            ComposerModelPreferences.adoptLegacyPicks()
            UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
            NotificationCenter.default.post(name: .composerModelSelectionChanged, object: nil)
        }
    }

    fileprivate static let key = "composer.modelSelection"
}

extension ComposerModelSelection {
    private enum CodingKeys: String, CodingKey {
        case provider, model, profileID, supportedEfforts, supportedTiers, effortsAssumed
    }

    /// A snapshot a later build wrote an effort or a tier this one cannot name
    /// into costs that list, not the selection, and never the conversation
    /// that holds it. Without a provider or a model there is no selection.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        provider = try container.decode(AgentProvider.self, forKey: .provider)
        model = try container.decode(String.self, forKey: .model)
        profileID = try container.decodeIfPresent(String.self, forKey: .profileID)
        supportedEfforts = (try? container.decode([AgentReasoningEffort].self, forKey: .supportedEfforts)) ?? []
        supportedTiers = try? container.decodeIfPresent([AgentServiceTier].self, forKey: .supportedTiers)
        effortsAssumed = (try? container.decodeIfPresent(Bool.self, forKey: .effortsAssumed)) ?? false
    }
}

/// The reader's own picks on the effort and Speed controls, each kept
/// under its own key whatever model is chosen and whatever its catalog
/// lists, so a model that lacks one, or a catalog that briefly says
/// nothing, never takes it away.
enum ComposerModelPreferences {
    private static let effortKey = "composer.reasoningEffort"
    private static let tierKey = "composer.serviceTier"
    /// What `effortKey` holds for a reader who picked Default — send no
    /// level at all — so that pick is told apart from a key never written,
    /// which is what keeps an assumed model from quietly falling back to a
    /// guessed level.
    private static let defaultEffort = "default"
    /// What `tierKey` holds for a reader who picked Standard, so the pick
    /// is told apart from a key never written.
    private static let standardTier = "standard"

    /// Nil until the reader picks one, and nil again when they pick Default.
    static var effort: AgentReasoningEffort? {
        get {
            guard let saved = UserDefaults.standard.string(forKey: effortKey) else { return legacy?.effort }
            guard saved != defaultEffort else { return nil }
            return AgentReasoningEffort(rawValue: saved)
        }
        set {
            UserDefaults.standard.set(newValue?.rawValue ?? defaultEffort, forKey: effortKey)
            NotificationCenter.default.post(name: .composerModelSelectionChanged, object: nil)
        }
    }

    /// Whether the reader has picked on the effort control at all: false
    /// until a pick is saved, true once they chose Default as well. A model
    /// whose levels are assumed sends one only after a pick.
    static var effortPicked: Bool {
        UserDefaults.standard.object(forKey: effortKey) != nil
    }

    /// Nil is the standard tier.
    static var tier: AgentServiceTier? {
        get {
            guard let saved = UserDefaults.standard.string(forKey: tierKey) else { return legacy?.tier }
            return AgentServiceTier(rawValue: saved)
        }
        set {
            UserDefaults.standard.set(newValue?.rawValue ?? standardTier, forKey: tierKey)
            NotificationCenter.default.post(name: .composerModelSelectionChanged, object: nil)
        }
    }

    /// The picks a selection saved before these keys existed held itself;
    /// read until the selection is written again, which moves them here.
    private struct Legacy: Decodable {
        var effort: AgentReasoningEffort?
        var tier: AgentServiceTier?
    }

    private static var legacy: Legacy? {
        UserDefaults.standard.data(forKey: ComposerModelSelection.key)
            .flatMap { try? JSONDecoder().decode(Legacy.self, from: $0) }
    }

    /// Before a new selection replaces one that still holds the picks.
    fileprivate static func adoptLegacyPicks() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: effortKey) == nil || defaults.object(forKey: tierKey) == nil,
              let legacy
        else { return }
        if defaults.object(forKey: effortKey) == nil, let effort = legacy.effort {
            defaults.set(effort.rawValue, forKey: effortKey)
        }
        if defaults.object(forKey: tierKey) == nil {
            defaults.set(legacy.tier?.rawValue ?? standardTier, forKey: tierKey)
        }
    }
}
