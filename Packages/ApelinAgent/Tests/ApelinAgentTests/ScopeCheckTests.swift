// FORK-PERSONALISATION: IDE C4g — ca kiểm cho quyết định ngoài vùng giao (owner, 2026-12-16)
@testable import ApelinAgent
import Testing

/// A job is done only when the files it was not given still pass the project's
/// own check. An error the change broke is named; a file the check says nothing
/// about is counted as clean and said to be so.
@Suite("Scope check")
struct ScopeCheckTests {
    private let scope = ["Sources/A.swift", "Sources/B.swift", "Sources/C.swift"]

    @Test
    func `a change that leaves the other files clean passes`() {
        let verdict = ScopeCheck.decide(scope: scope, changed: ["Sources/A.swift"], errorsByFile: [:])
        #expect(verdict.decision == .passed(checked: 2))
        #expect(verdict.brokenOutside.isEmpty)
        #expect(verdict.notReported == ["Sources/B.swift", "Sources/C.swift"])
    }

    @Test
    func `an error in a file the writer was not given fails the run and is named`() {
        let verdict = ScopeCheck.decide(
            scope: scope,
            changed: ["./Sources/A.swift"],
            errorsByFile: ["Sources/A.swift": 1, "Sources/B.swift": 2],
        )
        // The changed file's own error is the caller's development check, not
        // this decision: only what lies outside the change counts here.
        #expect(verdict.decision == .failed(checked: 2, failed: ["Sources/B.swift"]))
        #expect(verdict.brokenOutside == ["Sources/B.swift"])
    }

    @Test
    func `a change covering the whole scope has nothing sealed and says so`() {
        let verdict = ScopeCheck.decide(scope: scope, changed: scope, errorsByFile: ["Sources/A.swift": 3])
        #expect(verdict.decision == .passed(checked: 0))
        #expect(verdict.brokenOutside.isEmpty)
        #expect(verdict.notes.isEmpty)
    }

    @Test
    func `two spellings of one file are one file`() {
        let verdict = ScopeCheck.decide(
            scope: ["./Sources//A.swift/", "Sources/B.swift"],
            changed: ["Sources/A.swift"],
            errorsByFile: [:],
        )
        #expect(verdict.decision == .passed(checked: 1))
        #expect(verdict.notReported == ["Sources/B.swift"])
    }

    @Test
    func `a changed file outside the check's scope is not sealed`() {
        let verdict = ScopeCheck.decide(
            scope: ["Sources/A.swift"],
            changed: ["Sources/A.swift", "Notes/readme.md"],
            errorsByFile: [:],
        )
        #expect(verdict.decision == .passed(checked: 0))
        #expect(verdict.brokenOutside.isEmpty)
    }
}
