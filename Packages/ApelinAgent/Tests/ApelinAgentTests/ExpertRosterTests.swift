@testable import ApelinAgent
import Testing

@Suite("Expert roster")
struct ExpertRosterTests {
    private func expert(
        _ code: String,
        _ roles: Set<ExpertRole>,
        model: String = "test-model"
    ) -> Expert {
        Expert(code: code, roles: roles, model: model)
    }

    @Test
    func `a full roster assigns the roles with a different writer and checker`() {
        let roster = ExpertRoster(experts: [
            expert("ana", [.write, .check]),
            expert("binh", [.check]),
            expert("chi", [.decide]),
        ])

        guard case let .assigned(assignment) = roster.assign() else {
            Issue.record("expected the roles to be assigned")
            return
        }
        #expect(assignment.writer.code == "ana")
        #expect(assignment.checker.code == "binh")
        #expect(assignment.decider.code == "chi")
        #expect(assignment.writer.code != assignment.checker.code)
    }

    @Test
    func `a single expert who can write and check is refused`() {
        let roster = ExpertRoster(experts: [
            expert("ana", [.write, .check, .decide]),
        ])

        #expect(
            roster.assign()
                == .refused(.singleWriterAndChecker(code: "ana"))
        )
    }

    @Test
    func `a missing decide role is refused and named`() {
        let roster = ExpertRoster(experts: [
            expert("ana", [.write]),
            expert("binh", [.check]),
        ])

        #expect(roster.assign() == .refused(.missingRoles([.decide])))
    }

    @Test
    func `an empty roster is refused with every role missing`() {
        let roster = ExpertRoster(experts: [])

        #expect(
            roster.assign()
                == .refused(.missingRoles([.write, .check, .decide]))
        )
    }

    @Test
    func `the decider may be the writer when only the writer can decide`() {
        let roster = ExpertRoster(experts: [
            expert("ana", [.write, .decide], model: "fast"),
            expert("binh", [.check], model: "careful"),
        ])

        guard case let .assigned(assignment) = roster.assign() else {
            Issue.record("expected the roles to be assigned")
            return
        }
        #expect(assignment.writer.code == "ana")
        #expect(assignment.checker.code == "binh")
        #expect(assignment.decider.code == "ana")
        #expect(assignment.writer.model == "fast")
        #expect(assignment.checker.model == "careful")
    }

    @Test
    func `several missing roles are all named in fixed order`() {
        let roster = ExpertRoster(experts: [
            expert("ana", [.write]),
        ])

        #expect(
            roster.assign()
                == .refused(.missingRoles([.check, .decide]))
        )
    }
}
