// FORK-PERSONALISATION: công cụ todo_update, danh sách việc còn lại (owner, 2026-12-10)
@testable import ApelinAgent
import enum ApelinProtocol.AgentToolName
import enum ApelinProtocol.AgentTodoRules
import struct ApelinProtocol.AgentTodoItem
import struct ApelinProtocol.AgentTodoList
import struct ApelinProtocol.AgentTodoViolation
import Foundation
import KWWKAI
import Testing

/// What `todo_update` is sent, and the line the model reads back: the two
/// translations at the tool's edge, where a wrong argument is refused with
/// what to send instead.
@Suite("todo_update's arguments")
struct TodoArgumentsTests {
    @Test
    func `the items are read in the order sent, open until done is said`() throws {
        let items = try TodoArguments.items(in: [
            "items": [
                ["text": "Read the plan"],
                ["text": "Write the tests", "done": true],
                ["text": "Install and try it", "done": false],
            ],
        ])
        #expect(items.map(\.text) == ["Read the plan", "Write the tests", "Install and try it"])
        #expect(items.map(\.done) == [false, true, false])
        #expect(items[0].doneAt == nil)
    }

    @Test
    func `no items at all is the model forgetting the list, not a mistake`() throws {
        #expect(try TodoArguments.items(in: [:]).isEmpty)
        #expect(try TodoArguments.items(in: ["items": .null]).isEmpty)
        #expect(try TodoArguments.items(in: ["items": []]).isEmpty)
    }

    @Test
    func `what is not a to-do list is refused with what to send instead`() throws {
        let refused: [(JSONValue, String)] = [
            (["items": "one"], "must be an array"),
            (["items": [["done": true]]], "needs text"),
            (["items": [["text": "  "]]], "needs text"),
            (["items": [["text": ""]]], "needs text"),
            (["items": [["text": "A", "done": "yes"]]], "not true or false"),
            (["items": [["text": "A"], "B"]], "object with text"),
        ]
        for (arguments, expected) in refused {
            do {
                _ = try TodoArguments.items(in: arguments)
                Issue.record("\(arguments) should have been refused")
            } catch let error as ToolArgumentError {
                #expect(error.message.contains(expected), "\(error.message) should say \(expected)")
            } catch {
                Issue.record("refused with \(error), not a tool argument error")
            }
        }
    }

    @Test
    func `the whole list is written unless replace is false`() {
        #expect(TodoArguments.replacesWholeList(in: [:]))
        #expect(TodoArguments.replacesWholeList(in: ["replace": true]))
        #expect(!TodoArguments.replacesWholeList(in: ["replace": false]))
        // A replace that is not a bool is not read as one: the safe reading is
        // the whole list, which the tool then validates.
        #expect(TodoArguments.replacesWholeList(in: ["replace": "no"]))
    }

    @Test
    func `the answer says how many are done and what is left`() {
        let list = AgentTodoList(items: [
            AgentTodoItem(text: "Read the plan", done: true, doneAt: Date()),
            AgentTodoItem(text: "Install and try it"),
        ])
        let answer = TodoArguments.answer(list, changed: true)
        #expect(answer.contains("To-do list updated"))
        #expect(answer.contains("1/2 done, 1 left"))
        #expect(answer.contains("[x] 1. Read the plan"))
        #expect(answer.contains("[ ] 2. Install and try it"))
        // While work is left open the answer keeps the model moving; once
        // nothing is left it says nothing about ticking items.
        #expect(answer.contains("replace: false"))
        let done = AgentTodoList(items: [AgentTodoItem(text: "All of it", done: true, doneAt: Date())])
        #expect(!TodoArguments.answer(done, changed: true).contains("replace: false"))
        #expect(TodoArguments.answer(list, changed: false).contains("To-do list written"))
    }

    @Test
    func `the tool is offered with a schema that names its items and the replace flag`() {
        let tool = AgentToolName.todoUpdate
        #expect(!tool.summary.isEmpty)
        #expect(tool.summary.contains("replace: false"))
        #expect(tool.summary.contains("plan_update"), "the summary says which of the two this is")
        #expect(tool.risk == .writeProject)
        #expect(tool.changesNothing, "the list is the session's own record, nothing outside it changes")
        let fields = tool.parameters.objectValue?["properties"]?.objectValue
        #expect(fields?["items"] != nil)
        #expect(fields?["replace"] != nil)
    }
}

/// The session's to-do list: written whole or merged item by item, kept where
/// a conversation opened again reads the same items, and cleared on the
/// model's word.
@Suite("The session's to-do list")
struct SessionTodoTests {
    /// What the session wrote down, in the order it was written.
    final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var events: [AgentSessionEvent] = []
        private var saved: [AgentTodoList?] = []

        func record(_ event: AgentSessionEvent) {
            lock.lock()
            events.append(event)
            lock.unlock()
        }

        func save(_ list: AgentTodoList?) {
            lock.lock()
            saved.append(list)
            lock.unlock()
        }

        var all: [AgentSessionEvent] {
            lock.lock()
            defer { lock.unlock() }
            return events
        }

        /// The last event written, for reading what the app was told.
        var lastEvent: AgentSessionEvent? {
            lock.lock()
            defer { lock.unlock() }
            return events.last
        }

        var lists: [AgentTodoList?] {
            lock.lock()
            defer { lock.unlock() }
            return saved
        }
    }

    @Test
    func `it is written whole, and what was written comes back as it stood`() async throws {
        let log = Log()
        let todo = SessionTodo(record: { log.record($0) }, save: { log.save($0) })
        let written = try await todo.replace([AgentTodoItem(text: "  Ship 0.4.170 "), AgentTodoItem(text: "Then rest")])
        #expect(written.items.map(\.text) == ["Ship 0.4.170", "Then rest"])
        #expect(written.revision == 1)
        let second = try await todo.replace([AgentTodoItem(text: "Only this")])
        #expect(second.revision == 2)
        #expect(await todo.current()?.items.map(\.text) == ["Only this"])
        // A conversation opened again reads the list back, and the file beside
        // the transcript is written on every write.
        #expect(log.lists.count == 2)
        #expect(log.lists.last!!.items.map(\.text) == ["Only this"])
        guard case let .todoList(eventList)? = log.lastEvent else {
            Issue.record("the last event should be a to-do event, not \(String(describing: log.lastEvent))")
            return
        }
        #expect(eventList?.revision == 2)

        let reopened = SessionTodo(list: log.lists.last!, record: { _ in }, save: { _ in })
        let reopenedLine = await reopened.stateLine()
        let liveLine = await todo.stateLine()
        #expect(reopenedLine == liveLine)
    }

    @Test
    func `merging ticks one item done and leaves the rest as it was`() async throws {
        let log = Log()
        let todo = SessionTodo(record: { log.record($0) }, save: { log.save($0) })
        _ = try await todo.replace([AgentTodoItem(text: "Read"), AgentTodoItem(text: "Write")])
        let merged = try await todo.merge([
            AgentTodoItem(text: "Write", done: true),
            AgentTodoItem(text: "Install"),
        ])
        #expect(merged.items.map(\.text) == ["Read", "Write", "Install"], "the item it holds is moved, not added again")
        #expect(merged.items.map(\.done) == [false, true, false])
        #expect(merged.items[1].doneAt != nil, "the moment it was finished is kept")
        #expect(merged.openCount == 2)
        // Unticking takes the stamp with it.
        let unticked = try await todo.merge([AgentTodoItem(text: "Write", done: false)])
        #expect(unticked.items[1].doneAt == nil)
        #expect(unticked.doneCount == 0)
    }

    @Test
    func `it is cleared on the model's word, and the file goes with it`() async throws {
        let log = Log()
        let todo = SessionTodo(record: { log.record($0) }, save: { log.save($0) })
        _ = try await todo.replace([AgentTodoItem(text: "Something left")])
        #expect(await todo.clear())
        #expect(await todo.current() == nil)
        #expect(await todo.stateLine() == nil)
        #expect(log.lists.last! == nil, "a cleared list is gone, not an empty one")
        guard case let .todoList(eventList)? = log.lastEvent else {
            Issue.record("the last event should be a to-do event, not \(String(describing: log.lastEvent))")
            return
        }
        #expect(eventList == nil, "the null payload is how the app hears it is gone")
        #expect(await todo.clear() == false, "there is nothing left to clear")
    }

    @Test
    func `a broken list comes back with what to send instead`() async throws {
        let log = Log()
        let todo = SessionTodo(record: { log.record($0) }, save: { log.save($0) })
        do {
            _ = try await todo.replace([])
            Issue.record("an empty list is not a list")
        } catch let violation as AgentTodoViolation {
            #expect(violation.message.contains("at least one item"))
        }
        let tooMany = (0...AgentTodoRules.maximumItems).map { AgentTodoItem(text: "Item \($0)") }
        do {
            _ = try await todo.replace(tooMany)
            Issue.record("\((tooMany.count)) items is past the limit")
        } catch let violation as AgentTodoViolation {
            #expect(violation.message.contains("at most \(AgentTodoRules.maximumItems) items"))
        }
        let tooLong = AgentTodoItem(text: String(repeating: "a", count: AgentTodoRules.maximumTextCharacters + 1))
        do {
            _ = try await todo.replace([tooLong])
            Issue.record("an item past the character limit is not one line")
        } catch let violation as AgentTodoViolation {
            #expect(violation.message.contains("longer than \(AgentTodoRules.maximumTextCharacters)"))
        }
        // One text sent twice is one item, and a refused write leaves the list
        // it had alone.
        let written = try await todo.replace([AgentTodoItem(text: "Twice"), AgentTodoItem(text: "Twice")])
        #expect(written.items.count == 1)
        #expect(await todo.current()?.items.count == 1)
    }

    @Test
    func `the block in front of the model says which items are done and which are left`() async throws {
        let log = Log()
        let todo = SessionTodo(record: { log.record($0) }, save: { log.save($0) })
        _ = try await todo.replace([AgentTodoItem(text: "Read"), AgentTodoItem(text: "Write", done: true)])
        let line = await todo.stateLine()
        let block = try #require(line)
        #expect(block.contains("1/2 done, 1 left"))
        #expect(block.contains("[ ] 1. Read"))
        #expect(block.contains("[x] 2. Write"))
    }
}