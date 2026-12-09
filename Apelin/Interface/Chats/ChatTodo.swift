// FORK-PERSONALISATION: thẻ "Việc còn lại" (danh sách việc của phiên) (owner, 2026-12-10)
import ApelinCore
import ApelinProtocol
import Foundation

/// The session's to-do list — work that outlives the turn — as the events
/// carry it and the words the card draws for it. Kept apart from the plan bar:
/// a plan is the bar of the run under way, a to-do item is a thing to remember
/// across turns (`SessionTodo`, `ChatTodoCard`).
enum ChatTodo {
    /// The list the events end on: the last `todo` event with a payload is it;
    /// a later one without means the conversation has none; nil means it never
    /// had one.
    static func latest(in events: [TaskEvent]) -> AgentTodoList? {
        for event in events.reversed() where isTodoEvent(event) {
            return (try? event.payload?.decode(AgentTodoList.self)) ?? nil
        }
        return nil
    }

    /// Whether `event` carries the list: what a reader follows to know when to
    /// draw the card again.
    static func isTodoEvent(_ event: TaskEvent) -> Bool {
        event.kind == AgentTodoList.eventKind
    }

    /// The three characters an item is drawn with: checked once it is done.
    /// `AgentTodoList` writes the same marks into the model's prompt.
    static func mark(_ done: Bool) -> String {
        done ? "[x]" : "[ ]"
    }

    /// What an item's state is called, for a reader: the value a row is read
    /// with.
    static func state(_ done: Bool) -> String {
        done ? String(localized: "Done") : String(localized: "Not done")
    }

    /// The line the card draws, and the value the reader hears on it: how far
    /// the list has got and how much is still to do. The model writes the item
    /// texts; the app writes the rest.
    static func line(for list: AgentTodoList) -> String {
        // Each count is one value, so a key has a single argument: its specifier
        // is written by the compiler alone, with no position to guess at.
        let fraction = "\(list.doneCount)/\(list.items.count)"
        let left = "\(list.openCount)"
        let done = String(localized: "\(fraction) done")
        let remaining = String(localized: "\(left) left")
        return "\(done) · \(remaining)"
    }
}
