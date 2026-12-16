// FORK-PERSONALISATION: IDE C4c — bộ ca niêm phong cho lượt kiểm cuối (owner, 2026-12-16)
import Foundation

/// The cases one independent final check draws on, kept apart from the ones a
/// writer may run while repairing.
///
/// The roadmap's rule is blunt: the final set is sealed, its detail is never
/// shown to the writer, and a case that leaks through feedback is retired — it
/// may not decide anything again, and a fresh case has to take its place
/// before the next independent decision. Nothing here reads a disk, a clock or
/// the network: the same inputs always give the same answer, and no call grows
/// either set on its own.
struct SealedCases: Equatable, Sendable {
    /// One case, known by a name that survives across runs so a leaked one is
    /// recognised later.
    struct Case: Hashable, Sendable {
        let id: String

        init(_ id: String) {
            self.id = id
        }
    }

    /// Why a set could not be made, or a case could not be added.
    enum Refusal: Error, Equatable, Sendable {
        /// A check with nothing sealed cannot decide anything.
        case noSealedCase
        /// The name was shown to a writer already: it may not decide again.
        case retiredCase(String)
        /// The same name twice, or one name in both sets.
        case duplicateCase(String)
        /// A name that is only whitespace names nothing.
        case emptyCase
    }

    /// The cases a writer may run freely while repairing.
    private(set) var development: [Case]
    /// The cases only the final check runs. Never handed to a writer.
    private(set) var sealed: [Case]
    /// Names that reached a writer through feedback. A retired case never
    /// decides again, and never comes back.
    private(set) var retired: Set<String>

    init(development: [Case], sealed: [Case]) throws {
        let names = development.map(\.id) + sealed.map(\.id)
        if names.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            throw Refusal.emptyCase
        }
        if let repeated = Self.firstRepeat(names) {
            throw Refusal.duplicateCase(repeated)
        }
        if sealed.isEmpty {
            throw Refusal.noSealedCase
        }
        self.development = development
        self.sealed = sealed
        retired = []
    }

    /// The cases a writer may run now. The sealed ones are not among them.
    var revealable: [Case] {
        development
    }

    /// Whether an independent final decision may be taken. False once every
    /// sealed case has leaked: a check with nothing sealed decides nothing.
    var canDecide: Bool {
        !sealed.isEmpty
    }

    /// The cases of a sealed run that reached a writer, by name. Retiring twice
    /// is the same as retiring once, and a name this set never held is left
    /// alone: nothing is invented from a report.
    mutating func retire(_ ids: [String]) {
        for id in ids where sealed.contains(Case(id)) {
            sealed.removeAll { $0.id == id }
            retired.insert(id)
        }
    }

    /// Puts a fresh case into the sealed set. A name that leaked may not come
    /// back as a sealed case, and neither may a name already present.
    mutating func add(_ replacement: Case) throws {
        let id = replacement.id
        if id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw Refusal.emptyCase
        }
        if retired.contains(id) {
            throw Refusal.retiredCase(id)
        }
        if development.contains(replacement) || sealed.contains(replacement) {
            throw Refusal.duplicateCase(id)
        }
        sealed.append(replacement)
    }

    /// The first name that appears more than once, in the order the sets were
    /// given.
    private static func firstRepeat(_ names: [String]) -> String? {
        var seen = Set<String>()
        for name in names where !seen.insert(name).inserted {
            return name
        }
        return nil
    }
}
