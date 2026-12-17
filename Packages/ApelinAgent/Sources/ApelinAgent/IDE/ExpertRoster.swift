// FORK-PERSONALISATION: IDE C5d — danh sach chuyen gia va chia vai viet/kiem/quyet dinh (owner, 2026-12-15)

/// The roles one job needs filled. `allCases` is also the fixed order in which
/// a roster names the roles nobody can fill.
enum ExpertRole: String, Equatable, Sendable, CaseIterable {
    /// Reads one area of the code and answers with sources; never writes. A
    /// job that must read several places needs one of these per place, so the
    /// number of experts follows the task instead of being fixed.
    case read
    case write
    case check
    case decide
}

/// One expert: a stable code, the roles they can fill, and the model they
/// currently use. It is a pure value — no disk, no network and no clock.
struct Expert: Equatable, Sendable {
    let code: String
    let roles: Set<ExpertRole>
    let model: String

    init(code: String, roles: Set<ExpertRole>, model: String) {
        self.code = code
        self.roles = roles
        self.model = model
    }
}

/// The people chosen for one job's three roles. Writing and checking are
/// always two different experts; deciding may be either of them or a third.
struct RoleAssignment: Equatable, Sendable {
    let writer: Expert
    let checker: Expert
    let decider: Expert
    /// The read-only experts, one per area the job had to read. Empty for a
    /// job that reads one place, and never the writer or the checker.
    var readers: [Expert] = []
}

/// Why a roster could not fill one job's roles. A refusal never changes the
/// roster: the caller must add experts itself.
enum ExpertRosterRefusal: Equatable, Sendable {
    /// No expert can fill one or more of the required roles. The roles are
    /// listed in `ExpertRole.allCases` order.
    case missingRoles([ExpertRole])
    /// Only one expert can write and the same one can check, so the two roles
    /// cannot go to different people. `code` names that expert.
    case singleWriterAndChecker(code: String)
}

/// The outcome of asking a roster to fill one job's roles.
enum ExpertRosterAssignmentResult: Equatable, Sendable {
    case assigned(RoleAssignment)
    case refused(ExpertRosterRefusal)
}

/// A team that can be asked to fill the write, check and decide roles of one
/// job. It is a pure value: the same roster always gives the same answer, with
/// no disk, network or clock.
struct ExpertRoster: Equatable, Sendable {
    let experts: [Expert]

    init(experts: [Expert]) {
        self.experts = experts
    }

    /// Fills one job's three roles, or says why it cannot.
    ///
    /// A missing role is checked first and names every role nobody can fill.
    /// Then a writer and a different checker are chosen; when only one expert
    /// can do both, the two roles cannot be split and the request is refused.
    /// - Parameters:
    ///   - roles: the roles this job needs filled. The plain write-and-check
    ///     job is the default; a job that reads several places adds `.read`.
    ///   - readingExperts: how many read-only experts to fill — one per area
    ///     the job must read. Zero keeps the team at its smallest.
    func assign(
        roles: Set<ExpertRole> = [.write, .check, .decide],
        readingExperts: Int = 0,
    ) -> ExpertRosterAssignmentResult {
        let required = readingExperts > 0 ? roles.union([.read]) : roles
        let missing = ExpertRole.allCases.filter { role in
            required.contains(role) && !experts.contains { $0.roles.contains(role) }
        }
        guard missing.isEmpty else { return .refused(.missingRoles(missing)) }

        let writers = experts.filter { $0.roles.contains(.write) }
        let checkers = experts.filter { $0.roles.contains(.check) }

        guard
            let writer = writers.first(where: { candidate in
                checkers.contains { $0.code != candidate.code }
            }),
            let checker = checkers.first(where: { $0.code != writer.code })
        else {
            // Both lists are non-empty (no missing role) but only one expert
            // can fill both, so no different pair exists.
            return .refused(.singleWriterAndChecker(code: writers.first?.code ?? ""))
        }

        guard let decider = experts.first(where: { $0.roles.contains(.decide) }) else {
            return .refused(.missingRoles([.decide]))
        }
        // Readers are never the writer or the checker: one expert answering
        // both a reading and a writing role would not be two opinions.
        let readers = experts.filter {
            $0.roles.contains(.read) && $0.code != writer.code && $0.code != checker.code
        }
        guard readers.count >= readingExperts else {
            return .refused(.missingRoles([.read]))
        }
        return .assigned(
            RoleAssignment(
                writer: writer,
                checker: checker,
                decider: decider,
                readers: Array(readers.prefix(readingExperts)),
            ),
        )
    }
}
