// FORK-PERSONALISATION: IDE C5f — ca kiểm số vai theo nhiệm vụ (owner, 2026-12-17)
@testable import ApelinAgent
import Testing

/// The team follows the task: a job that reads one place keeps the plain pair,
/// a job that reads several takes one read-only expert per place, and the team
/// never grows past what the task can justify.
@Suite("Job router")
struct JobRouterTests {
    @Test
    func `a job that reads one place keeps the plain pair`() {
        let plan = JobRouter.plan(areas: [])
        #expect(plan.readingExperts == 0)
        #expect(plan.roles == [.write, .check, .decide])
        #expect(!plan.readsBeforeWriting)
        #expect(plan.areas.isEmpty)
    }

    @Test
    func `one reader per area, with repeats and blanks dropped`() {
        let plan = JobRouter.plan(areas: ["Apelin/Interface", "  ", "Apelin/Interface", "Packages/ApelinAgent"])
        #expect(plan.areas == ["Apelin/Interface", "Packages/ApelinAgent"])
        #expect(plan.readingExperts == 2)
        #expect(plan.roles.contains(.read))
        #expect(plan.readsBeforeWriting)
    }

    @Test
    func `no more than three readers, however many areas are named`() {
        #expect(JobRouter.plan(areas: ["a", "b", "c", "d", "e"]).readingExperts == JobRouter.maximumReaders)
        #expect(JobRouter.plan(areas: ["a", "b", "c"]).readingExperts == 3)
    }
}

/// The roster fills the read-only roles only when the job asks for them, and a
/// reader is never the writer or the checker.
@Suite("Reader roles")
struct ReaderRoleTests {
    private func roster(readers: Int) -> ExpertRoster {
        let base = JobRoster.roster(writer: "model-a")
        let extra = (0 ..< readers).map { index in
            Expert(code: "reader-\(index)", roles: [.read], model: "model-r\(index)")
        }
        return ExpertRoster(experts: base.experts + extra)
    }

    @Test
    func `a plain job keeps the smallest team even when readers exist`() {
        guard case let .assigned(assignment) = roster(readers: 2).assign() else {
            Issue.record("expected an assignment")
            return
        }
        #expect(assignment.readers.isEmpty)
    }

    @Test
    func `a job that reads two places gets two readers, apart from writer and checker`() throws {
        guard case let .assigned(assignment) = roster(readers: 2).assign(readingExperts: 2) else {
            Issue.record("expected an assignment")
            return
        }
        #expect(assignment.readers.count == 2)
        let codes = Set(assignment.readers.map(\.code))
        #expect(codes == ["reader-0", "reader-1"])
        #expect(!codes.contains(assignment.writer.code))
        #expect(!codes.contains(assignment.checker.code))
    }

    @Test
    func `asking for a reader that nobody can fill is refused and named`() {
        #expect(roster(readers: 0).assign(readingExperts: 1) == .refused(.missingRoles([.read])))
        // Two asked for, one available: still refused, not filled with one.
        #expect(roster(readers: 1).assign(readingExperts: 2) == .refused(.missingRoles([.read])))
    }
}
