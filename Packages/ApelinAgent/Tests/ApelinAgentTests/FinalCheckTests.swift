// FORK-PERSONALISATION: IDE C4d — ca kiểm cho lượt kiểm cuối (owner, 2026-12-16)
@testable import ApelinAgent
import Testing

/// The final check: only the sealed cases decide, a failure refuses the run,
/// and a set with nothing sealed decides nothing at all.
@Suite("Final check")
struct FinalCheckTests {
    private static func made(
        development: [String] = ["dev-1"],
        sealed: [String] = ["final-1", "final-2"],
    ) throws -> SealedCases {
        try SealedCases(
            development: development.map(SealedCases.Case.init),
            sealed: sealed.map(SealedCases.Case.init),
        )
    }

    @Test
    func `every sealed case passing decides passed`() throws {
        let cases = try Self.made()
        var seen: [String] = []
        let decision = FinalCheck.run(cases) { sealed in
            seen.append(sealed.id)
            return true
        }
        #expect(decision == .passed(checked: 2))
        #expect(seen == ["final-1", "final-2"])
    }

    @Test
    func `the development cases never reach the final check`() throws {
        let cases = try Self.made(development: ["dev-1", "dev-2", "dev-3"])
        var seen = Set<String>()
        _ = FinalCheck.run(cases) { sealed in
            seen.insert(sealed.id)
            return true
        }
        #expect(seen == ["final-1", "final-2"])
    }

    @Test
    func `one failing sealed case refuses the run and names it`() throws {
        let cases = try Self.made()
        let decision = FinalCheck.run(cases) { $0.id != "final-2" }
        // Every case is run, so both the pass and the failure are seen.
        #expect(decision == .failed(checked: 2, failed: ["final-2"]))
    }

    @Test
    func `a case that leaked is retired and no longer judges`() throws {
        var cases = try Self.made()
        cases.retire(["final-1"])
        var seen: [String] = []
        let decision = FinalCheck.run(cases) { sealed in
            seen.append(sealed.id)
            return true
        }
        #expect(decision == .passed(checked: 1))
        #expect(seen == ["final-2"])
    }

    @Test
    func `a set with nothing sealed left decides nothing`() throws {
        var cases = try Self.made(sealed: ["final-1"])
        cases.retire(["final-1"])
        #expect(FinalCheck.run(cases) { _ in true } == .undecided(.noSealedCase))
        // And a check that would have failed does not turn it into a failure:
        // undecided is not a verdict about the work.
        #expect(FinalCheck.run(cases) { _ in false } == .undecided(.noSealedCase))
    }
}
