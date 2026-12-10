// Lakr233's Inhouse Code, from FlowDown.
// I CAN DO WHAT THE FUCK I WANT.
//
// FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)

import Foundation

/// Undo and redo for the composer's box: the typed text and the attachments
/// together, on one timeline per conversation.
///
/// A conversation's timeline is kept under the identity of the draft that
/// conversation keeps (`ComposerDraft.id`), so switching conversations
/// switches timelines and nothing typed in one conversation is ever undone
/// into another. The timeline lives in memory only: it is not saved with the
/// draft, so a relaunch starts each conversation with nothing to undo.
///
/// Typing runs into one step between pauses, so one undo takes back a burst
/// of typing rather than a single letter. Every attachment change is its own
/// step, so a pasted image or a removed file comes back on one undo.
final class ComposerHistory {
    /// The box as it stood: the text exactly as typed, and the attachments.
    struct Snapshot: Equatable {
        var text: String
        var attachments: [ComposerAttachment]

        /// By text and by which attachments, never by their bytes: an
        /// attachment is changed only by being replaced, and comparing the
        /// megabytes a photo carries on every keystroke would cost more than
        /// the undo is worth.
        static func == (lhs: Snapshot, rhs: Snapshot) -> Bool {
            lhs.text == rhs.text
                && lhs.attachments.count == rhs.attachments.count
                && zip(lhs.attachments, rhs.attachments).allSatisfy { $0.0.id == $0.1.id }
        }
    }

    /// A pause longer than this between two changes ends a typing step.
    private let stepGap: CFTimeInterval = 0.6
    /// Most steps kept for one conversation, and most conversations kept.
    private let maxSteps = 100
    private let maxConversations = 24

    private struct Timeline {
        var done: [Snapshot] = []
        var undone: [Snapshot] = []
        var current = Snapshot(text: "", attachments: [])
        var lastChange: CFTimeInterval = 0
        var lastTouched: CFTimeInterval = 0
    }

    private var timelines: [UUID: Timeline] = [:]
    private var key: UUID?
    private var timeline = Timeline()

    var canUndo: Bool {
        !timeline.done.isEmpty
    }

    var canRedo: Bool {
        !timeline.undone.isEmpty
    }

    /// The conversation on screen is `id`, and its box now holds `state`.
    /// Called with the draft a conversation shows: it selects that
    /// conversation's timeline, or starts one, with `state` as where undo
    /// begins — nothing before it in this visit is undoable.
    func enter(_ id: UUID, state: Snapshot) {
        if id == key {
            // The same conversation's box was set again — a send that failed
            // putting the draft back, an edit-and-run. Its earlier timeline no
            // longer describes the box, so it starts over here.
            if timeline.current != state {
                startOver(with: state)
            }
            timeline.lastTouched = Self.now
            return
        }
        if let key {
            timelines[key] = timeline
        }
        key = id
        if var stored = timelines[id] {
            if stored.current != state {
                stored.done.removeAll()
                stored.undone.removeAll()
                stored.current = state
                stored.lastChange = 0
            }
            stored.lastTouched = Self.now
            timeline = stored
        } else {
            var fresh = Timeline()
            fresh.current = state
            fresh.lastTouched = Self.now
            timeline = fresh
        }
        prune()
    }

    /// The box changed to `state`, in conversation `id`. Answers whether the
    /// timeline took a step — whether there is now something to undo or redo
    /// that there was not. A change equal to the last one recorded is
    /// nothing, and so is a keystroke that runs into the step before it.
    @discardableResult
    func record(_ id: UUID, state: Snapshot) -> Bool {
        guard id == key else {
            enter(id, state: state)
            return true
        }
        guard state != timeline.current else { return false }
        let now = Self.now
        let attachmentsChanged = !Self.sameAttachments(state.attachments, timeline.current.attachments)
        var stepped = false
        if attachmentsChanged || now - timeline.lastChange > stepGap {
            timeline.done.append(timeline.current)
            if timeline.done.count > maxSteps {
                timeline.done.removeFirst(timeline.done.count - maxSteps)
            }
            stepped = true
        }
        timeline.undone.removeAll()
        timeline.current = state
        timeline.lastChange = now
        timeline.lastTouched = now
        return stepped
    }

    /// One step back: the box as it stood before the last change, or nil when
    /// there is none.
    func undo() -> Snapshot? {
        guard let previous = timeline.done.popLast() else { return nil }
        timeline.undone.append(timeline.current)
        timeline.current = previous
        timeline.lastChange = 0
        timeline.lastTouched = Self.now
        return previous
    }

    /// One step forward again, after an undo, or nil when there is none.
    func redo() -> Snapshot? {
        guard let next = timeline.undone.popLast() else { return nil }
        timeline.done.append(timeline.current)
        timeline.current = next
        timeline.lastChange = 0
        timeline.lastTouched = Self.now
        return next
    }

    private func startOver(with state: Snapshot) {
        timeline.done.removeAll()
        timeline.undone.removeAll()
        timeline.current = state
        timeline.lastChange = 0
    }

    private static func sameAttachments(_ lhs: [ComposerAttachment], _ rhs: [ComposerAttachment]) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { $0.0.id == $0.1.id }
    }

    private static var now: CFTimeInterval {
        CFAbsoluteTimeGetCurrent()
    }

    /// Keeps the conversations with work left: the idle ones beyond the cap
    /// are let go, oldest first, never the one on screen.
    private func prune() {
        guard timelines.count > maxConversations else { return }
        let doomed = timelines
            .filter { $0.key != key }
            .sorted { $0.value.lastTouched < $1.value.lastTouched }
            .prefix(timelines.count - maxConversations)
            .map { $0.key }
        for id in doomed {
            timelines[id] = nil
        }
    }
}
