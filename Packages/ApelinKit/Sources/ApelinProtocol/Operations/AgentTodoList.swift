// FORK-PERSONALISATION: công cụ todo_update, danh sách việc còn lại (owner, 2026-12-10)
import Foundation

/// One item of the assistant's to-do list: what is left to do, whether it is
/// done, and when it was marked done. Unlike a plan step it carries no
/// status of its own and no evidence: a to-do item is a thing to remember
/// across turns, not a step of the work running now.
public struct AgentTodoItem: Codable, Sendable, Hashable {
    public var text: String
    public var done: Bool
    /// When the item was marked done, or nil while it is still open.
    public var doneAt: Date?

    public init(text: String, done: Bool = false, doneAt: Date? = nil) {
        self.text = text
        self.done = done
        self.doneAt = doneAt
    }
}

/// A broken to-do list rule, with the sentence the model is told instead.
public struct AgentTodoViolation: Error, Sendable, Hashable {
    public var message: String

    public init(message: String) {
        self.message = message
    }
}

/// What a to-do list may hold: enough items to cover work beyond this turn,
/// short enough that the block put in every prompt stays small.
public enum AgentTodoRules {
    public static let maximumItems = 60
    public static let maximumTextCharacters = 200

    /// `items` with each text trimmed, a done item stamped, and the duplicates
    /// of one text collapsed into the first. A list that breaks a rule is
    /// refused with the reason to send instead.
    public static func validate(_ items: [AgentTodoItem]) throws -> [AgentTodoItem] {
        guard items.count <= maximumItems else {
            throw AgentTodoViolation(message: "The to-do list holds at most \(maximumItems) items (\(items.count) sent). Drop what is stale or done long ago, then send the list again.")
        }
        var seen: Set<String> = []
        var result: [AgentTodoItem] = []
        for raw in items {
            let text = raw.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                throw AgentTodoViolation(message: "Every item of the to-do list needs text saying what is left to do.")
            }
            guard text.count <= maximumTextCharacters else {
                throw AgentTodoViolation(message: "The item \"\(text.prefix(40))…\" is longer than \(maximumTextCharacters) characters: keep each item to one line.")
            }
            guard seen.insert(text).inserted else { continue }
            var item = raw
            item.text = text
            if item.done {
                if item.doneAt == nil { item.doneAt = Date() }
            } else {
                item.doneAt = nil
            }
            result.append(item)
        }
        return result
    }
}

/// The list of work that outlives the turn: what the user asked for and what
/// is still left, kept apart from the plan, which is the bar of the run under
/// way. It lives in the session's event log, so a compaction, a model switch,
/// a restart of Apelin or a conversation opened again reads the same items
/// back.
public struct AgentTodoList: Codable, Sendable, Hashable {
    /// The kind of the session event that carries the list to the app
    /// (`todo`), whose payload is this type. A null payload means the list is
    /// gone.
    public static let eventKind = "todo"

    public var items: [AgentTodoItem]
    /// How many times the list was written: the app draws the last `todo`
    /// event in the log, so this records the writing, not which list stands.
    public var revision: Int
    public var updatedAt: Date

    public init(items: [AgentTodoItem], revision: Int = 1, updatedAt: Date = Date()) {
        self.items = items
        self.revision = revision
        self.updatedAt = updatedAt
    }

    public var openItems: [AgentTodoItem] {
        items.filter { !$0.done }
    }

    public var doneCount: Int {
        items.filter(\.done).count
    }

    public var openCount: Int {
        openItems.count
    }

    public var progressLine: String {
        "\(doneCount)/\(items.count) done, \(openCount) left"
    }

    /// What `<system-state>` carries: the items and which are done, so the
    /// turn after a compaction or a reopened conversation knows what is left
    /// without asking the user again.
    public var promptBlock: String {
        var lines = ["- To-do list (\(progressLine)):"]
        for (index, item) in items.enumerated() {
            var line = "  \(item.done ? "[x]" : "[ ]") \(index + 1). \(item.text)"
            if let doneAt = item.doneAt, item.done {
                line += " (done \(Self.formatter.string(from: doneAt)))"
            }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}