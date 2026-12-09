// FORK-PERSONALISATION: công cụ todo_update, danh sách việc còn lại (owner, 2026-12-10)
import ApelinProtocol
import Foundation

/// The session's to-do list, and the only place one is written: work that
/// outlives the turn under way, kept apart from the plan bar (`SessionPlan`),
/// which is the bar of the run running now. The model reaches it through
/// `todo_update`; it leaves a `todo` event in the session's log beside
/// `todo.json`, so a compaction, a model switch, a restart of Apelin or a
/// conversation opened again reads the same items back.
///
/// Two ways to write it, which is what the tool's `replace` flag chooses:
///
/// - `replace` (the default) sends the whole list, how one is first written
///   and how it is tidied when several things are done at once.
/// - `merge` sends only what changed: an item whose text the list already
///   holds is updated — that is how one is ticked done — and one it does not
///   hold is added at the end.
public actor SessionTodo {
    private var list: AgentTodoList?
    private let record: @Sendable (AgentSessionEvent) async -> Void
    /// Where the list is kept so a restart reads it back; the session writes
    /// it beside its transcript.
    private let save: @Sendable (AgentTodoList?) async -> Void

    public init(
        list: AgentTodoList? = nil,
        record: @escaping @Sendable (AgentSessionEvent) async -> Void,
        save: @escaping @Sendable (AgentTodoList?) async -> Void = { _ in },
    ) {
        self.list = list
        self.record = record
        self.save = save
    }

    public func current() -> AgentTodoList? {
        list
    }

    /// What `<system-state>` carries, or nil when there is no list.
    public func stateLine() -> String? {
        list?.promptBlock
    }

    /// Writes the list whole: the model's `replace` form.
    public func replace(_ items: [AgentTodoItem]) async throws -> AgentTodoList {
        try await write(items)
    }

    /// Adds the items the list does not hold and moves the ones it does: one
    /// item ticked done without the rest of the list being restated.
    public func merge(_ items: [AgentTodoItem]) async throws -> AgentTodoList {
        var next = list?.items ?? []
        for item in items {
            let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let index = next.firstIndex(where: { $0.text == text }) {
                var updated = next[index]
                updated.done = item.done
                if item.done {
                    updated.doneAt = updated.doneAt ?? Date()
                } else {
                    updated.doneAt = nil
                }
                next[index] = updated
            } else {
                next.append(item)
            }
        }
        return try await write(next)
    }

    /// Forgets the list on the model's own word: a `todo_update` sent with no
    /// items. Answers whether there was a list to clear.
    @discardableResult
    public func clear() async -> Bool {
        guard list != nil else { return false }
        list = nil
        await save(nil)
        await record(.todoList(nil))
        return true
    }

    /// The one place the list is written: the rules, the revision, the file
    /// beside the transcript, and the `todo` event the app follows.
    private func write(_ items: [AgentTodoItem]) async throws -> AgentTodoList {
        let items = try AgentTodoRules.validate(items)
        guard !items.isEmpty else {
            throw AgentTodoViolation(message: "A to-do list needs at least one item. Send no items at all to clear it instead.")
        }
        let next = AgentTodoList(
            items: items,
            revision: (list?.revision ?? 0) + 1,
            updatedAt: Date(),
        )
        list = next
        await save(next)
        await record(.todoList(next))
        return next
    }
}