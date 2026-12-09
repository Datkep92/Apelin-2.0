// FORK-PERSONALISATION: công cụ todo_update, danh sách việc còn lại (owner, 2026-12-10)
import struct ApelinProtocol.AgentTodoItem
import struct ApelinProtocol.AgentTodoList
import Foundation
import KWWKAI

/// `todo_update`'s arguments, read as the list they describe, and the line the
/// model is answered with. The list itself is the session's (`SessionTodo`):
/// these are only the translations at the tool's edge.
enum TodoArguments {
    /// The items, in the order sent. No items at all — the key absent, `null`
    /// or an empty list — is read as none, which the tool turns into clearing
    /// the list.
    static func items(in arguments: JSONValue) throws -> [AgentTodoItem] {
        guard case let .object(fields) = arguments else {
            throw ToolArgumentError("todo_update takes an object of items, or nothing to clear the list.")
        }
        let raw: [JSONValue]
        switch fields["items"] {
        case nil, .some(.null):
            raw = []
        case let .some(.array(list)):
            raw = list
        case .some:
            throw ToolArgumentError("items must be an array of items, each with text and, once it is done, done.")
        }
        return try raw.map { item in
            guard case let .object(fields) = item else {
                throw ToolArgumentError("Every item of the to-do list is an object with text and, once it is done, done.")
            }
            guard let text = string(fields["text"]), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ToolArgumentError("Every item of the to-do list needs text saying what is left to do.")
            }
            let done: Bool
            switch fields["done"] {
            case nil, .some(.null):
                done = false
            case let .some(.bool(value)):
                done = value
            case .some:
                throw ToolArgumentError("The item \"\(text)\" has a done that is not true or false.")
            }
            return AgentTodoItem(text: text, done: done)
        }
    }

    /// Whether these items are the whole list (`replace`, the default) or only
    /// what changed since the last write (`replace: false`, which adds the
    /// items the list does not hold and ticks the ones it does).
    static func replacesWholeList(in arguments: JSONValue) -> Bool {
        guard case let .object(fields) = arguments, case let .bool(value)? = fields["replace"] else {
            return true
        }
        return value
    }

    /// What the model reads back: the list as it now stands, one line an item,
    /// and, while work is left open, the one line that keeps it moving.
    static func answer(_ list: AgentTodoList, changed: Bool) -> String {
        var lines = ["\(changed ? "To-do list updated" : "To-do list written"): \(list.progressLine)"]
        for (index, item) in list.items.enumerated() {
            lines.append("\(item.done ? "[x]" : "[ ]") \(index + 1). \(item.text)")
        }
        if list.openCount > 0 {
            lines.append("Tick an item done with the same text and replace: false the moment it is finished, so the list still says what is left when this turn ends.")
        }
        return lines.joined(separator: "\n")
    }

    private static func string(_ value: JSONValue?) -> String? {
        guard case let .string(text)? = value else { return nil }
        return text
    }
}