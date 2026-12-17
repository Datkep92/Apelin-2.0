// FORK-PERSONALISATION: IDE C5f — chọn đội theo nhiệm vụ (owner, 2026-12-17)
import Foundation

/// The team one task needs, decided from the task itself so nobody has to be
/// asked: read-and-write is always one role, checking is always somebody else,
/// and a challenge is added only when the work is big enough that arguing
/// against it can find something.
///
/// Pure: no disk, no clock, no network. The same task always asks for the same
/// team, and the team never grows past what the task can justify — every extra
/// expert costs time, and a job that finishes fast is worth more than one that
/// talks longer.
enum JobRouter {
    /// What one task asks for.
    struct Plan: Equatable, Sendable {
        /// The places the task has to read, in the caller's order, without
        /// repeats and without blanks.
        var areas: [String]
        /// Whether somebody other than the writer should argue against the
        /// change before it is accepted.
        var requiresChallenge: Bool
        /// The roles that must be filled.
        var roles: Set<ExpertRole>

        /// The roles in the order they run: the change, the objection, the
        /// check. Deciding is the person's, and comes after all three.
        var order: [ExpertRole] {
            requiresChallenge ? [.write, .challenge, .check] : [.write, .check]
        }
    }

    /// A task is worth a challenge when it reaches beyond one place or one file:
    /// below that the objection costs more than it can find.
    ///
    /// - Parameters:
    ///   - areas: the places the task has to read.
    ///   - files: how many files the change is expected to touch.
    static func plan(areas: [String], files: Int = 1) -> Plan {
        var seen = Set<String>()
        var kept: [String] = []
        for area in areas {
            let name = area.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name).inserted else { continue }
            kept.append(name)
        }
        let requiresChallenge = kept.count > 1 || files > 1
        var roles: Set<ExpertRole> = [.write, .check, .decide]
        if requiresChallenge {
            roles.insert(.challenge)
        }
        return Plan(areas: kept, requiresChallenge: requiresChallenge, roles: roles)
    }
}
