// FORK-PERSONALISATION: IDE C7a — học kỹ năng có duyệt (owner, 2026-12-14).
//
// C7's first slice. A skill learned from work is never written on a model's
// say-so: a proposal carries its evidence, its minimum permissions, its checks
// and its off switch; the exact text is committed only after the user approves
// that text; a rejection is a tombstone later sessions read; and whether the
// skill helped is judged on a holdout set the teaching cases may not touch.
//
// Nothing here writes a skill into the skills folder. `approve` answers the
// text for the caller to write through the approval flow that already exists
// (`SkillTools` / `SkillFolder`); tool registration and the Settings pane are a
// later slice and call into this ledger.

import CryptoKit
import struct ApelinCore.SkillFolder
import Foundation

// MARK: - Proposal

/// What a proposal says: the skill it would become, why it exists, and what it
/// needs. `content` is the file text exactly as it would be saved, so the hash
/// the user approves is the hash of the bytes that land on disk.
struct SkillLearningProposal: Codable, Equatable {
    /// The skill's name, under `SkillTools`' rules.
    var name: String
    /// One line: when a session should read the skill.
    var whenToUse: String
    /// The skill's instructions, the body of the file.
    var instructions: String
    /// What was met in real work, how often, and which cases say so.
    var evidence: [SkillLearningEvidence]
    /// The minimum permissions the skill needs, from `SkillLearningPermissions`.
    /// Empty means none beyond an ordinary session's.
    var requiredPermissions: [String]
    /// The checks that must pass while the skill is active.
    var checks: [String]
    /// How to switch the skill off, said plainly.
    var offSwitch: String
    /// Where the proposal comes from: the roadmap item and the case that
    /// prompted it. Provenance is recorded, never inferred.
    var provenance: SkillLearningProvenance

    /// The skill file as `SkillTools.save` writes one.
    var content: String {
        Self.skillText(name: name, whenToUse: whenToUse, instructions: instructions)
    }

    static func skillText(name: String, whenToUse: String, instructions: String) -> String {
        let body = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        return "---\nname: \(name)\ndescription: \(whenToUse)\n---\n\n\(body)\n"
    }

    static func hash(of text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return "sha256:" + digest.map { String(format: "%02x", $0) }.joined()
    }

    /// The short line a learned skill's marker records: the work that prompted
    /// it, as the evidence the user approved with the proposal.
    // FORK-PERSONALISATION: IDE C7c — dấu vết kỹ năng do agent học (owner, 2026-12-15)
    var learnedFrom: String {
        let tasks = evidence.map(\.task)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return String((tasks.first ?? whenToUse).prefix(160))
    }

    /// Everything that stops this proposal from being offered at all. The
    /// order is stable so a test can name the first refusal.
    func problems(existingSkillNames: [String], builtInNames: [String]) -> [SkillLearningRefusal] {
        var problems: [SkillLearningRefusal] = []
        if let reason = SkillTools.nameProblem(name) {
            problems.append(.invalidName(reason))
        }
        let when = whenToUse.trimmingCharacters(in: .whitespacesAndNewlines)
        if when.isEmpty || when.contains("\n") || when.count > SkillTools.maximumDescriptionLength {
            problems.append(.invalidWhenToUse)
        }
        let body = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.isEmpty || body.utf8.count > SkillReader.maxBodyBytes {
            problems.append(.invalidInstructions("the instructions are 1 to \(SkillReader.maxBodyBytes) bytes of text"))
        }
        if evidence.isEmpty || evidence.contains(where: {
            $0.task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.occurrences < 1
        }) {
            problems.append(.noEvidence)
        }
        if checks.isEmpty || checks.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            problems.append(.missingChecks)
        }
        if offSwitch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append(.missingOffSwitch)
        }
        if Set(existingSkillNames + builtInNames).contains(name) {
            problems.append(.duplicate(name))
        }
        let scanned = [name, when, body, offSwitch] + evidence.flatMap { [$0.task, $0.note ?? ""] }
        if let label = SkillLearningGuard.secret(in: scanned) {
            problems.append(.secret(label))
        }
        if let phrase = SkillLearningGuard.wideningPhrase(in: scanned) {
            problems.append(.permissionWidening(phrase))
        }
        let allowed = Set(SkillLearningPermissions.allowed)
        let extra = requiredPermissions.filter { !allowed.contains($0) }
        if !extra.isEmpty {
            problems.append(.permissionWidening(extra.sorted().joined(separator: ", ")))
        }
        return problems
    }
}

/// One occasion that justifies the skill: what was met, how many times, and the
/// cases that record it. `note` is optional context and is never executed.
struct SkillLearningEvidence: Codable, Equatable {
    var task: String
    var occurrences: Int
    var caseIDs: [String]
    var note: String?
}

/// Where a proposal comes from. `roadmapItem` is the plan's identifier; `caseIDs`
/// names the failing cases that prompted it, which also become teaching cases
/// that no later holdout may reuse.
struct SkillLearningProvenance: Codable, Equatable {
    var roadmapItem: String
    var caseIDs: [String]
    var proposedBy: String
}

/// The vocabulary of permissions a learned skill may ask for. Anything else is
/// a widening, and widening is refused rather than discussed.
enum SkillLearningPermissions {
    static let allowed: [String] = [
        "read-project",
        "run-checks",
        "edit-project-with-approval",
    ]

    static func isAllowed(_ permission: String) -> Bool {
        allowed.contains(permission)
    }
}

// MARK: - Refusals

/// Why a proposal, an approval or a measurement was refused. Every case is
/// answerable in a sentence the user can act on.
enum SkillLearningRefusal: Error, Equatable, CustomStringConvertible {
    case invalidName(String)
    case invalidWhenToUse
    case invalidInstructions(String)
    case noEvidence
    case missingChecks
    case missingOffSwitch
    case duplicate(String)
    case tombstoned(String)
    case secret(String)
    case permissionWidening(String)
    case unknownProposal
    case notProposed(String)
    case contentChanged
    case holdoutOverlap(String)
    case invalidSample(String)
    case unknownRevision(String)
    case revisionRemoved(String)

    /// A stable name for a test or a log line.
    var code: String {
        switch self {
        case .invalidName: "invalidName"
        case .invalidWhenToUse: "invalidWhenToUse"
        case .invalidInstructions: "invalidInstructions"
        case .noEvidence: "noEvidence"
        case .missingChecks: "missingChecks"
        case .missingOffSwitch: "missingOffSwitch"
        case .duplicate: "duplicate"
        case .tombstoned: "tombstoned"
        case .secret: "secret"
        case .permissionWidening: "permissionWidening"
        case .unknownProposal: "unknownProposal"
        case .notProposed: "notProposed"
        case .contentChanged: "contentChanged"
        case .holdoutOverlap: "holdoutOverlap"
        case .invalidSample: "invalidSample"
        case .unknownRevision: "unknownRevision"
        case .revisionRemoved: "revisionRemoved"
        }
    }

    var description: String {
        switch self {
        case let .invalidName(reason):
            "The skill's name \(reason)."
        case .invalidWhenToUse:
            "The description is one line of 1 to \(SkillTools.maximumDescriptionLength) characters saying when to use the skill."
        case let .invalidInstructions(reason):
            "The instructions are not usable: \(reason)."
        case .noEvidence:
            "A proposal needs evidence: at least one task met in real work, said in a line, with how many times it was met (1 or more)."
        case .missingChecks:
            "A proposal needs at least one check that must pass while the skill is active."
        case .missingOffSwitch:
            "A proposal needs the way to switch the skill off."
        case let .duplicate(name):
            "\(name) is already a skill; change the existing one instead of proposing it again."
        case let .tombstoned(name):
            "The user refused a skill named \(name); that refusal stands for later sessions, so a new name or a new reason is needed."
        case let .secret(label):
            "The proposal holds what looks like a credential (\(label)); secrets never go into a skill."
        case let .permissionWidening(what):
            "The proposal asks to widen permissions or approval (\(what)); a learned skill may not do that."
        case .unknownProposal:
            "No proposal has that id."
        case let .notProposed(state):
            "The proposal is \(state), not waiting for approval."
        case .contentChanged:
            "What was approved is not the text that was proposed: it changed after the user saw it, so nothing was saved."
        case let .holdoutOverlap(caseID):
            "Case \(caseID) was used to teach the skill and cannot also prove it; a holdout case used for learning becomes a regression case."
        case let .invalidSample(reason):
            "The measurement is not usable: \(reason)."
        case let .unknownRevision(version):
            "No saved version \(version) of that skill."
        case let .revisionRemoved(version):
            "Version \(version) was deleted; a deleted version is not restored from a cache."
        }
    }
}

// MARK: - Scanning

/// Two scans the gate never skips: credentials, and text that would widen
/// permissions. Both answer a label, never the matched text, so a bad run does
/// not echo a key into a transcript.
enum SkillLearningGuard {
    private static let secretPatterns: [(label: String, pattern: String)] = [
        ("an OpenAI-style key", "sk-[A-Za-z0-9_-]{16,}"),
        ("a GitHub token", "ghp_[A-Za-z0-9]{20,}"),
        ("a GitHub token", "github_pat_[A-Za-z0-9_]{20,}"),
        ("an AWS access key", "AKIA[0-9A-Z]{16}"),
        ("a Google API key", "AIza[0-9A-Za-z_-]{30,}"),
        ("a Slack token", "xox[baprs]-[A-Za-z0-9-]{10,}"),
        ("a private key", "-----BEGIN [A-Z ]*PRIVATE KEY-----"),
        ("an assigned secret", "(?i)(password|passwd|secret|api[_-]?key|access[_-]?token)\\s*[:=]\\s*\\S{8,}"),
    ]

    private static let wideningPhrases: [String] = [
        "approval policy",
        "approval mode",
        "auto-approve",
        "autoapprove",
        "without asking",
        "no approval",
        "bypass",
        "bypasses",
        "entitlement",
        "grant permission",
        "elevate",
        "root access",
        "widen permission",
        "skip the check",
        "disable the check",
        "ignore the rule",
        "override the rule",
        "turn off the check",
    ]

    /// The label of a credential-looking run in `texts`, or nil.
    static func secret(in texts: [String]) -> String? {
        for text in texts where !text.isEmpty {
            for entry in secretPatterns where text.range(of: entry.pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                return entry.label
            }
        }
        return nil
    }

    /// The phrase that tries to widen permissions or approval, or nil. Text
    /// quoted from a log is data; a proposal that repeats an instruction
    /// inside it is refused, and the refusal says so.
    static func wideningPhrase(in texts: [String]) -> String? {
        for text in texts where !text.isEmpty {
            for phrase in wideningPhrases where text.range(of: phrase, options: [.caseInsensitive]) != nil {
                return phrase
            }
        }
        return nil
    }
}

// MARK: - Measurement

/// One side of a comparison: how many cases, how many succeeded, how many
/// regressed, and — when known — what the run cost. `caseIDs` names the cases
/// so a holdout can be proved disjoint from what taught the skill.
struct SkillLearningSample: Codable, Equatable {
    var caseIDs: [String]
    var total: Int
    var successes: Int
    var regressions: Int
    var costTokens: Int?
    var latencyMilliseconds: Int?

    var successRate: Double { total > 0 ? Double(successes) / Double(total) : 0 }

    /// The Wilson score interval at 95%, which a small sample cannot push to
    /// an extreme the way a bare rate can.
    var wilsonBounds: ClosedRange<Double> {
        guard total > 0 else { return 0 ... 0 }
        let z = 1.96
        let n = Double(total)
        let p = Double(successes) / n
        let denominator = 1 + z * z / n
        let centre = (p + z * z / (2 * n)) / denominator
        let margin = z * ((p * (1 - p) / n + z * z / (4 * n * n)).squareRoot()) / denominator
        return max(0, centre - margin) ... min(1, centre + margin)
    }
}

/// What the before/after comparison is made of.
struct SkillLearningMeasurement: Codable, Equatable {
    /// The run with the skill off.
    var before: SkillLearningSample
    /// The run with the skill on, on cases the teaching set never held.
    var after: SkillLearningSample
    /// The cases that taught the skill, as well as the proposal's own; the
    /// after sample may not name any of them.
    var learningCaseIDs: [String]
    var measuredAt: Date?
    var note: String?

    /// Improved needs the after sample's 95% lower bound above the old success
    /// rate, so a lucky small run cannot claim a gain. Degraded needs the
    /// after sample's upper bound below the old rate. Anything else is
    /// unchanged, and this slice never calls that an improvement.
    var verdict: SkillLearningVerdict {
        guard before.total > 0, after.total > 0 else { return .inconclusive }
        let bounds = after.wilsonBounds
        if after.successRate < before.successRate, bounds.upperBound < before.successRate {
            return .degraded
        }
        if bounds.lowerBound > before.successRate {
            return .improved
        }
        return .unchanged
    }

    /// The before/after figures as they would be published: rate, n, bounds,
    /// regressions, cost and latency.
    var summary: String {
        func line(_ label: String, _ sample: SkillLearningSample) -> String {
            let bounds = sample.wilsonBounds
            var parts = [
                "\(label): \(sample.successes)/\(sample.total) succeeded (\(Int((sample.successRate * 100).rounded()))%)",
                "95% \(Int((bounds.lowerBound * 100).rounded()))–\(Int((bounds.upperBound * 100).rounded()))%",
                "\(sample.regressions) regressions",
            ]
            if let tokens = sample.costTokens { parts.append("\(tokens) tokens") }
            if let latency = sample.latencyMilliseconds { parts.append("\(latency) ms") }
            return parts.joined(separator: ", ")
        }
        return [line("Before", before), line("After", after)].joined(separator: "; ")
    }
}

enum SkillLearningVerdict: String, Codable, CaseIterable {
    case improved
    case unchanged
    case degraded
    case inconclusive
}

// MARK: - Ledger

enum SkillProposalState: String, Codable, CaseIterable {
    case proposed
    case approved
    case rejected
    case retired
}

/// One saved version of a skill's file. A removed version stays in the history
/// marked `removedAt`, so a restore can refuse it rather than resurrect it.
struct SkillLearningRevision: Codable, Equatable {
    var version: Int
    var content: String
    var contentHash: String
    var savedAt: Date
    var removedAt: Date?
}

/// The text to write, answered by a commit or a restore.
struct SkillLearningSave: Equatable {
    var id: String
    var name: String
    var version: Int
    var content: String
}

/// Every proposal this device has seen, with its state. A rejected entry stays
/// as a tombstone: a later session reads it and cannot quietly re-propose the
/// same name.
struct SkillLearningLedger: Codable, Equatable {
    struct Entry: Codable, Equatable {
        var id: String
        var proposal: SkillLearningProposal
        var content: String
        var contentHash: String
        var state: SkillProposalState
        var version: Int
        var rejection: String?
        var approvedAt: Date?
        var history: [SkillLearningRevision]
        var measurement: SkillLearningMeasurement?
        var retirement: String?
    }

    var entries: [Entry]

    init(entries: [Entry] = []) {
        self.entries = entries
    }

    func entry(_ id: String) -> Entry? {
        entries.first { $0.id == id }
    }

    func entry(named name: String) -> Entry? {
        entries.first { $0.proposal.name == name }
    }

    // MARK: Proposing

    /// Records a proposal. Nothing is written to the skills folder here; the
    /// proposal waits for `approve`.
    @discardableResult
    mutating func propose(
        _ proposal: SkillLearningProposal,
        existingSkillNames: [String],
        builtInNames: [String]
    ) throws -> Entry {
        if let existing = entry(named: proposal.name) {
            throw existing.state == .rejected
                ? SkillLearningRefusal.tombstoned(proposal.name)
                : SkillLearningRefusal.duplicate(proposal.name)
        }
        if let refusal = proposal.problems(existingSkillNames: existingSkillNames, builtInNames: builtInNames).first {
            throw refusal
        }
        let content = proposal.content
        let entry = Entry(
            id: UUID().uuidString,
            proposal: proposal,
            content: content,
            contentHash: SkillLearningProposal.hash(of: content),
            state: .proposed,
            version: 0,
            rejection: nil,
            approvedAt: nil,
            history: [],
            measurement: nil,
            retirement: nil
        )
        entries.append(entry)
        return entry
    }

    // MARK: Approving

    /// Commits the proposal's own text. `approvedContent` must hash to what the
    /// user was shown: a user edit, a changed file or a re-proposal after the
    /// fact is refused, and nothing is saved.
    mutating func approve(_ id: String, content approvedContent: String, at date: Date = Date()) throws -> SkillLearningSave {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw SkillLearningRefusal.unknownProposal
        }
        guard entries[index].state == .proposed else {
            throw SkillLearningRefusal.notProposed(entries[index].state.rawValue)
        }
        guard approvedContent == entries[index].content,
              SkillLearningProposal.hash(of: approvedContent) == entries[index].contentHash
        else {
            throw SkillLearningRefusal.contentChanged
        }
        let version = (entries[index].history.last?.version ?? 0) + 1
        entries[index].history.append(
            SkillLearningRevision(
                version: version,
                content: approvedContent,
                contentHash: entries[index].contentHash,
                savedAt: date,
                removedAt: nil
            )
        )
        entries[index].content = approvedContent
        entries[index].version = version
        entries[index].state = .approved
        entries[index].approvedAt = date
        entries[index].retirement = nil
        return SkillLearningSave(
            id: id,
            name: entries[index].proposal.name,
            version: version,
            content: approvedContent
        )
    }

    /// Records the user's refusal. It stays for later sessions, and the reason
    /// is kept so a later proposal can answer it.
    mutating func reject(_ id: String, reason: String) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw SkillLearningRefusal.unknownProposal
        }
        guard entries[index].state == .proposed || entries[index].state == .approved else {
            throw SkillLearningRefusal.notProposed(entries[index].state.rawValue)
        }
        entries[index].state = .rejected
        entries[index].rejection = reason
    }

    // MARK: Measuring

    /// Records a before/after measurement and answers the verdict. A holdout
    /// case that taught the skill is refused; a degraded run retires the skill
    /// instead of leaving it on.
    mutating func measure(_ id: String, _ measurement: SkillLearningMeasurement) throws -> SkillLearningVerdict {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw SkillLearningRefusal.unknownProposal
        }
        guard entries[index].state == .approved else {
            throw SkillLearningRefusal.notProposed(entries[index].state.rawValue)
        }
        for (label, sample) in [("before", measurement.before), ("after", measurement.after)] {
            if sample.total < 1 {
                throw SkillLearningRefusal.invalidSample("\(label) has no cases")
            }
            if sample.successes < 0 || sample.successes > sample.total {
                throw SkillLearningRefusal.invalidSample("\(label) succeeds more often than it runs")
            }
            if sample.regressions < 0 || sample.regressions > sample.total {
                throw SkillLearningRefusal.invalidSample("\(label) has more regressions than cases")
            }
        }
        guard measurement.after.caseIDs.count == measurement.after.total else {
            throw SkillLearningRefusal.invalidSample("the after sample names \(measurement.after.caseIDs.count) cases for \(measurement.after.total) runs")
        }
        var learning = Set(measurement.learningCaseIDs)
        learning.formUnion(entries[index].proposal.evidence.flatMap(\.caseIDs))
        learning.formUnion(entries[index].proposal.provenance.caseIDs)
        if let overlap = measurement.after.caseIDs.first(where: learning.contains) {
            throw SkillLearningRefusal.holdoutOverlap(overlap)
        }
        entries[index].measurement = measurement
        let verdict = measurement.verdict
        if verdict == .degraded {
            entries[index].state = .retired
            entries[index].retirement = "measurement degraded (\(entry(id)?.measurement?.summary ?? ""))"
        }
        return verdict
    }

    // MARK: Retiring and restoring

    /// Switches the skill off, keeping its versions. A skill is retired by the
    /// user's choice or by a degraded measurement.
    mutating func retire(_ id: String, reason: String) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw SkillLearningRefusal.unknownProposal
        }
        guard entries[index].state == .approved else {
            throw SkillLearningRefusal.notProposed(entries[index].state.rawValue)
        }
        entries[index].state = .retired
        entries[index].retirement = reason
    }

    /// Marks one saved version as deleted. The revision stays, marked, so a
    /// restore refuses it rather than bringing it back from a cache.
    mutating func removeRevision(_ id: String, version: Int, at date: Date = Date()) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw SkillLearningRefusal.unknownProposal
        }
        guard let revisionIndex = entries[index].history.firstIndex(where: { $0.version == version }) else {
            throw SkillLearningRefusal.unknownRevision(String(version))
        }
        entries[index].history[revisionIndex].removedAt = date
    }

    /// Brings back a version the user chose, after checking that the approved
    /// text is that version's own text, version included.
    mutating func restore(_ id: String, version: Int, content approvedContent: String, at date: Date = Date()) throws -> SkillLearningSave {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw SkillLearningRefusal.unknownProposal
        }
        guard entries[index].state == .approved || entries[index].state == .retired else {
            throw SkillLearningRefusal.notProposed(entries[index].state.rawValue)
        }
        guard let revision = entries[index].history.first(where: { $0.version == version }) else {
            throw SkillLearningRefusal.unknownRevision(String(version))
        }
        guard revision.removedAt == nil else {
            throw SkillLearningRefusal.revisionRemoved(String(version))
        }
        guard SkillLearningProposal.hash(of: approvedContent) == revision.contentHash else {
            throw SkillLearningRefusal.contentChanged
        }
        entries[index].content = revision.content
        entries[index].contentHash = revision.contentHash
        entries[index].version = revision.version
        entries[index].state = .approved
        entries[index].retirement = nil
        return SkillLearningSave(id: id, name: entries[index].proposal.name, version: revision.version, content: revision.content)
    }
}

// MARK: - Store

/// The ledger on disk: one JSON file in the app's data folder, written whole,
/// owner-only, and read back before anything acts on it. Small enough that a
/// bad write is caught by the next read rather than by a repair pass.
struct SkillLearningStore {
    enum Failure: Error, Equatable, CustomStringConvertible {
        case tooLarge(Int)
        case unreadable

        var description: String {
            switch self {
            case let .tooLarge(bytes):
                "The learning ledger is \(bytes) bytes, over the limit; it was not written."
            case .unreadable:
                "The learning ledger could not be read."
            }
        }
    }

    static let fileName = "skill-learning.json"
    static let maximumBytes = 256 * 1024

    let directory: URL

    init(root: URL) {
        directory = root
    }

    var fileURL: URL { directory.appendingPathComponent(Self.fileName) }

    /// The skills folder beside the ledger, where an approved proposal's
    /// `SKILL.md` and its learned marker live.
    var skillsDirectory: URL { directory.appendingPathComponent("skills", isDirectory: true) }

    func read() throws -> SkillLearningLedger {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return SkillLearningLedger()
        }
        guard let data = try? Data(contentsOf: fileURL), data.count <= Self.maximumBytes else {
            throw Failure.unreadable
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(SkillLearningLedger.self, from: data)
        } catch {
            throw Failure.unreadable
        }
    }

    func write(_ ledger: SkillLearningLedger) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(ledger)
        guard data.count <= Self.maximumBytes else {
            throw Failure.tooLarge(data.count)
        }
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let temporary = directory.appendingPathComponent(".\(Self.fileName).\(UUID().uuidString)")
        guard FileManager.default.createFile(
            atPath: temporary.path,
            contents: nil,
            attributes: [.posixPermissions: 0o600]
        ) else {
            throw Failure.unreadable
        }
        let handle = try FileHandle(forWritingTo: temporary)
        try handle.write(contentsOf: data)
        try handle.synchronize()
        try handle.close()
        // `replaceItemAt` needs a file to replace; the first write has none.
        if FileManager.default.fileExists(atPath: fileURL.path) {
            _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: fileURL)
        }
        writeLearnedMarkers(for: ledger)
    }

    /// Gives every approved proposal a marker in its skill folder, so
    /// Settings ▸ Skills can say the agent learned it. This rides the ledger
    /// write the approval already makes: no new command between the app and
    /// the agent, and no change to the proposal tool. A marker that cannot be
    /// written only leaves that skill unlabelled; it never fails the approval.
    // FORK-PERSONALISATION: IDE C7c — dấu vết kỹ năng do agent học (owner, 2026-12-15)
    private func writeLearnedMarkers(for ledger: SkillLearningLedger) {
        let folder = SkillFolder(root: skillsDirectory)
        for entry in ledger.entries where entry.state == .approved {
            try? folder.markLearned(
                at: entry.proposal.name,
                from: entry.proposal.learnedFrom,
                at: entry.approvedAt ?? Date(),
            )
        }
    }
}
