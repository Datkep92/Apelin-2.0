// FORK-PERSONALISATION: IDE C5e — nhat ky phan cong chuyen gia (owner, 2026-12-15)
@testable import ApelinAgent
import Testing

@Suite("Expert dispatch record")
struct ExpertDispatchRecordTests {
    /// A single passed dispatch gives that expert a rate of one in one.
    @Test func `one passed dispatch gives a rate of one in one`() {
        let log = ExpertDispatchLog([
            ExpertDispatchRecord(task: "build", role: "builder", expert: "ana", outcome: .passed),
        ])
        #expect(log.attempts(expert: "ana") == 1)
        #expect(log.passes(expert: "ana") == 1)
        #expect(log.passRate(expert: "ana") == 1.0)
    }

    /// Two dispatches, one passed and one failed, give a rate of one half.
    @Test func `one pass and one fail give a rate of one half`() {
        let log = ExpertDispatchLog([
            ExpertDispatchRecord(task: "build", role: "builder", expert: "bo", outcome: .passed),
            ExpertDispatchRecord(task: "test", role: "tester", expert: "bo", outcome: .failed),
        ])
        #expect(log.attempts(expert: "bo") == 2)
        #expect(log.passes(expert: "bo") == 1)
        #expect(log.passRate(expert: "bo") == 0.5)
    }

    /// An expert never handed work has an undefined rate: neither 0 nor 1.
    @Test func `an expert with no dispatches has an undefined rate`() {
        let log = ExpertDispatchLog([
            ExpertDispatchRecord(task: "build", role: "builder", expert: "ana", outcome: .passed),
        ])
        #expect(log.attempts(expert: "cy") == 0)
        #expect(log.passes(expert: "cy") == 0)
        #expect(log.passRate(expert: "cy") == nil)
    }

    /// Filtering by role returns exactly the dispatches done in that role.
    @Test func `filtering by role returns the right number of tasks`() {
        let log = ExpertDispatchLog([
            ExpertDispatchRecord(task: "build", role: "builder", expert: "ana", outcome: .passed),
            ExpertDispatchRecord(task: "test", role: "tester", expert: "bo", outcome: .failed),
            ExpertDispatchRecord(task: "ship", role: "builder", expert: "cy", outcome: .passed),
        ])
        #expect(log.dispatches(inRole: "builder").count == 2)
        #expect(log.dispatches(inRole: "tester").count == 1)
        #expect(log.dispatches(inRole: "none").isEmpty)
        #expect(log.dispatches(inRole: "builder").map(\.task) == ["build", "ship"])
    }
}
