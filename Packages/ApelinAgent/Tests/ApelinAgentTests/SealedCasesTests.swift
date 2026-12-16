// FORK-PERSONALISATION: IDE C4c — ca kiểm cho bộ ca niêm phong (owner, 2026-12-16)
@testable import ApelinAgent
import Testing

/// The sealed set a final check decides with: apart from what a writer may
/// run, retired the moment it leaks, and never revived from a leaked name.
@Suite("Sealed cases")
struct SealedCasesTests {
    private static func case_(_ id: String) -> SealedCases.Case {
        SealedCases.Case(id)
    }

    private static func made(
        development: [String] = ["dev-1", "dev-2"],
        sealed: [String] = ["final-1", "final-2"],
    ) throws -> SealedCases {
        try SealedCases(
            development: development.map(case_),
            sealed: sealed.map(case_),
        )
    }

    @Test
    func `a writer may run only the development cases`() throws {
        let cases = try Self.made()
        #expect(cases.revealable.map(\.id) == ["dev-1", "dev-2"])
        #expect(cases.sealed.map(\.id) == ["final-1", "final-2"])
        // The sealed ones are never among what a writer is handed.
        #expect(!cases.revealable.contains(Self.case_("final-1")))
        #expect(cases.canDecide)
        #expect(cases.retired.isEmpty)
    }

    @Test
    func `a leaked case is retired and may not come back`() throws {
        var cases = try Self.made()
        cases.retire(["final-1"])
        #expect(cases.sealed.map(\.id) == ["final-2"])
        #expect(cases.retired == ["final-1"])
        // The name that reached a writer cannot be sealed again.
        #expect(throws: SealedCases.Refusal.retiredCase("final-1")) {
            try cases.add(Self.case_("final-1"))
        }
        // A fresh name can take its place.
        try cases.add(Self.case_("final-3"))
        #expect(cases.sealed.map(\.id) == ["final-2", "final-3"])
    }

    @Test
    func `a check with nothing sealed decides nothing`() throws {
        var cases = try Self.made(sealed: ["final-1"])
        cases.retire(["final-1"])
        #expect(!cases.canDecide)
        #expect(cases.sealed.isEmpty)
        try cases.add(Self.case_("final-2"))
        #expect(cases.canDecide)
    }

    @Test
    func `a duplicate name is refused, in one set or across both`() {
        #expect(throws: SealedCases.Refusal.duplicateCase("final-1")) {
            try Self.made(sealed: ["final-1", "final-1"])
        }
        #expect(throws: SealedCases.Refusal.duplicateCase("same")) {
            try Self.made(development: ["same"], sealed: ["same"])
        }
        #expect(throws: SealedCases.Refusal.duplicateCase("dev-1")) {
            try Self.made(sealed: ["dev-1"])
        }
    }

    @Test
    func `an empty set or an empty name is refused`() {
        #expect(throws: SealedCases.Refusal.noSealedCase) {
            try Self.made(sealed: [])
        }
        #expect(throws: SealedCases.Refusal.emptyCase) {
            try Self.made(sealed: ["  "])
        }
    }

    @Test
    func `retiring twice is retiring once, and an unknown name changes nothing`() throws {
        var cases = try Self.made()
        cases.retire(["final-1", "final-1", "never-had-this"])
        var once = try Self.made()
        once.retire(["final-1"])
        #expect(cases == once)
        #expect(cases.retired == ["final-1"])
    }
}
