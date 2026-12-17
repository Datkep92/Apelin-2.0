@testable import ApelinAgent
import Foundation
import Testing

/// The write tools ask the shared work budget before they touch a file, spend
/// one call on a write that succeeded, and are followed by a syntax check.
@Suite("File write budget and syntax check")
struct ProjectFileBudgetTests {
    private func tools(
        _ home: TemporaryHome,
        budget: FileWriteBudget? = nil,
    ) throws -> ProjectFileTools {
        var files = try ProjectFileTools(
            root: ScopedRoot(home.projectURL),
            backups: FileBackups(directory: FileBackups.directory(for: home.project.name, dataRoot: home.dataRoot)),
        )
        files.writeBudget = budget
        return files
    }

    @Test
    func `a write with budget left goes through and spends one call`() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        let budget = FileWriteBudget(callLimit: 2)
        let files = try tools(home, budget: budget)

        #expect(budget.callsUsed == 0)
        let written = try files.writeFile(["path": "a.txt", "content": "one\n"])
        #expect(written.hasPrefix("Created a.txt (4 bytes"))
        #expect(try home.read("a.txt") == "one\n")
        #expect(budget.callsUsed == 1, "one successful write spends exactly one call")
        #expect(!budget.isExhausted)
    }

    @Test
    func `a write past the budget refuses with a clear reason and writes nothing`() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        let budget = FileWriteBudget(callLimit: 1)
        let files = try tools(home, budget: budget)
        _ = try files.writeFile(["path": "a.txt", "content": "one\n"])
        #expect(budget.callsUsed == 1)

        do {
            _ = try files.writeFile(["path": "a.txt", "content": "two\n"])
            Issue.record("the write past the budget should have been refused")
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? ""
            #expect(message.localizedCaseInsensitiveContains("budget"))
            #expect(message.localizedCaseInsensitiveContains("exhausted"))
            #expect(message.contains("nothing was written"))
        }
        #expect(try home.read("a.txt") == "one\n", "the refused write left the file as it was")
        #expect(budget.callsUsed == 1, "a refusal spends no call")
    }

    @Test
    func `a budget with no calls creates no file`() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        let budget = FileWriteBudget(callLimit: 0)
        let files = try tools(home, budget: budget)

        #expect(throws: (any Error).self) {
            _ = try files.createFile(["path": "new.txt", "content": "new\n"])
        }
        let created = home.projectURL.appendingPathComponent("new.txt")
        #expect(!FileManager.default.fileExists(atPath: created.path))
        #expect(budget.callsUsed == 0)
    }

    @Test
    func `an edit asks and spends the budget too`() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.write("a.txt", "one\n")
        let budget = FileWriteBudget(callLimit: 1)
        let files = try tools(home, budget: budget)

        let edited = try files.patchFile(["path": "a.txt", "old_text": "one", "new_text": "two"])
        #expect(edited.hasPrefix("Patched a.txt"))
        #expect(try home.read("a.txt") == "two\n")
        #expect(budget.callsUsed == 1)

        do {
            _ = try files.patchFile(["path": "a.txt", "old_text": "two", "new_text": "three"])
            Issue.record("the edit past the budget should have been refused")
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? ""
            #expect(message.localizedCaseInsensitiveContains("budget"))
            #expect(message.localizedCaseInsensitiveContains("exhausted"))
        }
        #expect(try home.read("a.txt") == "two\n", "the refused edit left the file as it was")
        #expect(budget.callsUsed == 1)
    }

    @Test
    func `the syntax check reads JSON here and leaves sources to a compiler`() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.write("good.json", "{\"a\": 1}")
        try home.write("bad.json", "{\"a\": ")
        try home.write("Hook.m", "int a;\n")
        try home.write("notes.txt", "hi\n")
        let check = try SyntaxCheck(root: ScopedRoot(home.projectURL))

        #expect(check.plan(for: "good.json") == .answer("Syntax: ok"))
        if case let .answer(line) = check.plan(for: "bad.json") {
            #expect(line.hasPrefix("Syntax: error"))
        } else {
            Issue.record("bad.json should be answered without a compiler")
        }
        if case let .compile(argv) = check.plan(for: "Hook.m") {
            #expect(argv.first == "clang")
            #expect(argv.contains("-fsyntax-only"))
            #expect(argv.last == "Hook.m")
        } else {
            Issue.record("Hook.m goes to clang")
        }
        #expect(check.plan(for: "notes.txt") == .skip)
    }

    @Test
    func `only the compiler's own errors count against a file`() {
        func response(_ code: Int32, _ stderr: String) -> RunCodeResponse {
            RunCodeResponse(exitCode: code, stdout: "", stderr: stderr)
        }
        #expect(SyntaxCheck.verdict(response(0, ""), path: "a.m").hasPrefix("Syntax: ok"))
        #expect(SyntaxCheck.verdict(response(1, "a.m:1:5: error: expected ';'"), path: "a.m").hasPrefix("Syntax: 1 error(s)"))
        #expect(SyntaxCheck.verdict(response(1, "a.m:1:9: fatal error: 'x.h' file not found"), path: "a.m").contains("not checked"))
        #expect(SyntaxCheck.verdict(response(132, ""), path: "a.m").contains("not checked"))
    }
}
