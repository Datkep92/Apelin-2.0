// FORK-PERSONALISATION: IDE C5f — so vai theo nhiem vu (owner, 2026-12-17)
import Foundation

/// How many experts a job needs, decided from how many places it must read.
///
/// A task that touches one place needs the plain pair: one writer and one
/// checker. A task that has to read two or three places first needs a
/// read-only expert for each — the team follows the task, and never grows
/// beyond what the task can justify. Pure: no disk, no clock, no network.
enum JobRouter {
    /// What one job asks for.
    struct Plan: Equatable, Sendable {
        /// The places to read, in the order the caller named them, without
        /// repeats and without blanks.
        var areas: [String]
        /// One read-only expert per area, capped at `maximumReaders`.
        var readingExperts: Int
        /// The roles that must be filled.
        var roles: Set<ExpertRole>

        /// Whether this plan needs any read-only expert at all.
        var readsBeforeWriting: Bool {
            readingExperts > 0
        }
    }

    /// The most read-only experts one job may take. Beyond a few areas the
    /// reading costs more than it saves, and the device runs so many experts at
    /// once and no more.
    static let maximumReaders = 3

    /// The team one task needs.
    ///
    /// - Parameter areas: the places the task has to read, as the caller names
    ///   them. Repeats and blank names are dropped and the order is kept, so the
    ///   same task always asks for the same team.
    static func plan(areas: [String]) -> Plan {
        var seen = Set<String>()
        var kept: [String] = []
        for area in areas {
            let name = area.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name).inserted else { continue }
            kept.append(name)
        }
        let readers = min(kept.count, maximumReaders)
        var roles: Set<ExpertRole> = [.write, .check, .decide]
        if readers > 0 {
            roles.insert(.read)
        }
        return Plan(areas: kept, readingExperts: readers, roles: roles)
    }
}
