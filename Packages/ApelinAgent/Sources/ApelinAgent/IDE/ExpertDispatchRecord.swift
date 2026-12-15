// FORK-PERSONALISATION: IDE C5e — nhat ky phan cong chuyen gia (owner, 2026-12-15)
import Foundation

/// One dispatch of a piece of work to an expert, with the outcome kept so a
/// later reader can tell how reliable that expert has been. A pure value:
/// building or reading one touches no disk and makes no network call.
struct ExpertDispatchRecord: Codable, Equatable, Sendable {
    /// Whether the work met its bar in the end.
    enum Outcome: String, Codable, Sendable, CaseIterable {
        case passed
        case failed
    }

    /// The work that was handed out.
    var task: String
    /// The role the work was done in.
    var role: String
    /// The expert the work was handed to.
    var expert: String
    /// The final result: passed or not.
    var outcome: Outcome

    init(task: String, role: String, expert: String, outcome: Outcome) {
        self.task = task
        self.role = role
        self.expert = expert
        self.outcome = outcome
    }
}

/// A queryable list of dispatches. Every query is a pure fold over the records
/// held in memory; nothing is read from disk and no network call is made.
struct ExpertDispatchLog: Codable, Equatable, Sendable {
    var records: [ExpertDispatchRecord]

    init(_ records: [ExpertDispatchRecord] = []) {
        self.records = records
    }

    /// The dispatches done in a role, in the order they were recorded.
    func dispatches(inRole role: String) -> [ExpertDispatchRecord] {
        records.filter { $0.role == role }
    }

    /// How many times an expert was handed work.
    func attempts(expert: String) -> Int {
        records.filter { $0.expert == expert }.count
    }

    /// How many of an expert's dispatches passed.
    func passes(expert: String) -> Int {
        records.filter { $0.expert == expert && $0.outcome == .passed }.count
    }

    /// An expert's pass rate, or nil when they were never handed work: an
    /// undefined rate is neither 0 nor 1.
    func passRate(expert: String) -> Double? {
        let total = attempts(expert: expert)
        guard total > 0 else { return nil }
        return Double(passes(expert: expert)) / Double(total)
    }
}
