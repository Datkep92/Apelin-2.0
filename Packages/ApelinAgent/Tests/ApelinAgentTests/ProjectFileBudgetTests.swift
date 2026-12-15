@testable import ApelinAgent
import Foundation
import Testing

/// The write tools ask the shared work budget before they touch a file, spend
/// one call on a write that succeeded, and return with a verification line the
/// existing `ChangeVerification` decided.
@Suite("File write budget and verification")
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
    func `a successful write returns a verification line decided by ChangeVerification`() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        let files = try tools(home, budget: FileWriteBudget(callLimit: 1))

        let written = try files.createFile(["path": "note.txt", "content": "hi\n"])
        let line = try #require(
            written.split(separator: "\n").first { $0.hasPrefix("Verification: ") }.map(String.init),
        )
        let expected = ChangeVerification.verify(
            files: ["note.txt"],
            evidence: ChangeEvidence(),
            checksPassed: true,
        )
        #expect(line.contains(expected.conclusion.rawValue))
        #expect(!expected.reasons.isEmpty)
        for reason in expected.reasons {
            #expect(line.contains(reason), "the line names the reason \"\(reason)\"")
        }
    }
}
