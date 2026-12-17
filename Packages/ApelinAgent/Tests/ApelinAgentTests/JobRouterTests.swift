// FORK-PERSONALISATION: IDE C5f — ca kiểm chọn đội theo nhiệm vụ (owner, 2026-12-17)
@testable import ApelinAgent
import Testing

/// Read-and-write is one role, checking is another, and a challenge is added
/// only when the work is big enough for it to find something.
@Suite("Job router")
struct JobRouterTests {
    @Test
    func `a one-file task in one place keeps the smallest team`() {
        let plan = JobRouter.plan(areas: ["Apelin/Interface"], files: 1)
        #expect(!plan.requiresChallenge)
        #expect(plan.roles == [.write, .check, .decide])
        #expect(plan.order == [.write, .check])
    }

    @Test
    func `a task that reaches two places is worth a challenge`() {
        let plan = JobRouter.plan(areas: ["Apelin/Interface", "Packages/ApelinAgent"], files: 1)
        #expect(plan.requiresChallenge)
        #expect(plan.roles.contains(.challenge))
        #expect(plan.order == [.write, .challenge, .check])
    }

    @Test
    func `a task that touches several files is worth a challenge too`() {
        #expect(JobRouter.plan(areas: ["Apelin"], files: 3).requiresChallenge)
        #expect(!JobRouter.plan(areas: [], files: 1).requiresChallenge)
    }

    @Test
    func `repeats and blank areas are dropped without dropping the challenge`() {
        let plan = JobRouter.plan(areas: ["Apelin", "  ", "Apelin"], files: 1)
        #expect(plan.areas == ["Apelin"])
        #expect(!plan.requiresChallenge)
    }
}

/// A challenger is somebody else than the writer and the checker, and a job
/// that asks for one it cannot get is refused, not filled with the writer.
@Suite("Challenge role")
struct ChallengeRoleTests {
    private func roster(withChallenger: Bool) -> ExpertRoster {
        let base = JobRoster.roster(writer: "model-a")
        guard withChallenger else { return base }
        let extra = Expert(code: "challenger", roles: [.challenge], model: "model-c")
        return ExpertRoster(experts: base.experts + [extra])
    }

    @Test
    func `the smallest team needs no challenger`() {
        guard case let .assigned(assignment) = roster(withChallenger: true).assign() else {
            Issue.record("expected an assignment")
            return
        }
        #expect(assignment.challenger == nil)
    }

    @Test
    func `a job that asks for a challenge gets somebody else`() {
        guard case let .assigned(assignment) = roster(withChallenger: true).assign(roles: [.write, .check, .challenge, .decide]) else {
            Issue.record("expected an assignment")
            return
        }
        let challenger = assignment.challenger
        #expect(challenger?.code == "challenger")
        #expect(challenger?.code != assignment.writer.code)
        #expect(challenger?.code != assignment.checker.code)
    }

    @Test
    func `asking for a challenge nobody can make is refused and named`() {
        #expect(
            roster(withChallenger: false).assign(roles: [.write, .check, .challenge, .decide])
                == .refused(.missingRoles([.challenge])),
        )
    }
}
