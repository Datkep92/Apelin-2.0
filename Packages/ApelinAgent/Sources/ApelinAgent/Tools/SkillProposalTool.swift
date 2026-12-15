// FORK-PERSONALISATION: IDE C7b — công cụ đề nghị kỹ năng học được (owner, 2026-12-15).
//
// The second slice of C7. `SkillLearning` (C7a) holds the ledger; this is the
// tool a chat calls into it. A call is checked before anyone is asked — the
// same gate the ledger applies, plus the skills folder and the ledger's own
// tombstones — and comes back as the card that shows the whole proposal: its
// name, when to use it, its instructions, the evidence, the checks and the way
// to switch it off. With that card approved the proposal is committed to the
// ledger and its `SKILL.md` is written through `SkillTools`' checked write,
// **switched off**: nothing offers it to a chat until the user turns it on in
// Settings ▸ Skills. A declined call writes nothing at all.

import ApelinCore
import ApelinProtocol
import Foundation
import KWWKAgent
import KWWKAI

/// apelin_skill_propose: the skill a session wants to keep from work it met.
struct SkillProposalTool {
    /// The skills folder a proposal is saved into. The ledger sits beside it,
    /// at `skill-learning.json` in its parent.
    let directory: URL

    /// What the call answers once the card is approved.
    struct Saved: Encodable {
        var id: String
        var name: String
        var version: Int
        var state: String
        /// False: the skill is in the folder, switched off, awaiting the
        /// user's own switch in Settings ▸ Skills.
        var enabled: Bool
        var location: String?
        var note = "The skill is saved switched off: Settings ▸ Skills lists it, and nothing offers it to a chat until it is switched on there."
    }

    private var store: SkillLearningStore {
        SkillLearningStore(root: directory.deletingLastPathComponent())
    }

    // MARK: - Before anyone is asked

    /// The proposal the card shows, refused here when the ledger or the skills
    /// folder would refuse it afterwards.
    func change(_ arguments: JSONValue) throws -> SkillProposalApproval {
        let name = try arguments.requireString("name").trimmingCharacters(in: .whitespaces)
        if let problem = SkillTools.nameProblem(name) {
            throw ToolArgumentError("The skill's name \(problem).")
        }
        let whenToUse = try arguments.requireString("whenToUse").trimmingCharacters(in: .whitespacesAndNewlines)
        let instructions = try arguments.requireString("instructions").trimmingCharacters(in: .whitespacesAndNewlines)
        let evidence = try Self.evidence(arguments)
        let checks = (arguments.argStrings("checks") ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let offSwitch = (arguments.argNonEmptyString("offSwitch") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let approval = SkillProposalApproval(
            name: name,
            whenToUse: whenToUse,
            instructions: instructions,
            evidence: evidence,
            checks: checks,
            offSwitch: offSwitch,
            text: SkillLearningProposal.skillText(name: name, whenToUse: whenToUse, instructions: instructions),
        )
        // Every gate the ledger applies, applied now: a proposal the user is
        // asked about is one that can be saved as it stands.
        if let problem = proposal(for: approval).problems(existingSkillNames: existingSkillNames, builtInNames: builtInNames).first {
            throw ToolArgumentError(problem.description)
        }
        if let held = (try? store.read())?.entry(named: name) {
            throw ToolArgumentError(held.state == .rejected
                ? SkillLearningRefusal.tombstoned(name).description
                : SkillLearningRefusal.duplicate(name).description)
        }
        if FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path) {
            throw ToolArgumentError("The skills folder already holds \(name); apelin_skill_save changes an existing skill, and a proposal is a new name.")
        }
        return approval
    }

    // MARK: - After the card is approved

    /// Records the proposal, commits the text the user approved, and writes it
    /// switched off.
    func save(_ approval: SkillProposalApproval) throws -> Saved {
        var ledger = try store.read()
        let entry = try ledger.propose(
            proposal(for: approval),
            existingSkillNames: existingSkillNames,
            builtInNames: builtInNames,
        )
        let commit = try ledger.approve(entry.id, content: approval.text)
        // The file first, through the write apelin_skill_save uses, which
        // stages it and checks it as kwwk reads it: a write that fails leaves
        // no approved entry in the ledger.
        let location = try SkillTools(directory: directory).save(
            SkillChangeApproval(
                action: "save",
                name: approval.name,
                location: approval.name,
                replacing: false,
                text: approval.text,
            ),
        ).location
        // Switched off, so a proposal never reaches a chat on the model's
        // word: Settings ▸ Skills shows it, and the user's own switch is what
        // offers it next.
        var disabled = DisabledSkills.read(in: directory)
        disabled.insert(approval.name)
        try DisabledSkills.write(disabled, in: directory)
        try store.write(ledger)
        return Saved(
            id: commit.id,
            name: commit.name,
            version: commit.version,
            state: SkillProposalState.approved.rawValue,
            enabled: false,
            location: location,
        )
    }

    // MARK: - Pieces

    private var builtInNames: [String] {
        BuiltInSkills.all.map(\.name)
    }

    private var existingSkillNames: [String] {
        SkillCatalog.load(userDirectory: directory).skills.map(\.name)
    }

    /// The proposal a card and the ledger both come from, rebuilt from what
    /// the card holds: the same three fields, so the text saved is the text
    /// shown.
    private func proposal(for approval: SkillProposalApproval) -> SkillLearningProposal {
        SkillLearningProposal(
            name: approval.name,
            whenToUse: approval.whenToUse,
            instructions: approval.instructions,
            evidence: approval.evidence.map { evidence in
                SkillLearningEvidence(
                    task: evidence.task,
                    occurrences: evidence.occurrences,
                    caseIDs: evidence.caseIDs,
                    note: evidence.note,
                )
            },
            requiredPermissions: [],
            checks: approval.checks,
            offSwitch: approval.offSwitch,
            provenance: SkillLearningProvenance(
                roadmapItem: Self.roadmapItem,
                caseIDs: approval.evidence.flatMap(\.caseIDs),
                proposedBy: "agent",
            ),
        )
    }

    /// Where a proposal made in a chat comes from, as the ledger records it.
    static let roadmapItem = "learned from work"

    /// The call's `evidence`: one entry per occasion, each a task met in real
    /// work with how many times and the cases that record it.
    static func evidence(_ arguments: JSONValue) throws -> [SkillProposalEvidence] {
        guard case let .object(fields) = arguments, let given = fields["evidence"] else {
            throw ToolArgumentError("A proposal needs evidence: at least one entry naming the task met in real work and how often, as {\"task\": \"…\", \"occurrences\": 2, \"caseIDs\": [\"…\"]}.")
        }
        guard case let .array(items) = given else {
            throw ToolArgumentError("evidence must be a list of the tasks met in real work.")
        }
        return try items.map { item in
            guard case let .object(entry) = item, case let .string(task)? = entry["task"],
                  !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                throw ToolArgumentError("Every evidence entry names its task in one line.")
            }
            var occurrences = 1
            switch entry["occurrences"] {
            case let .int(value)?: occurrences = value
            case let .double(value)?: occurrences = Int(value)
            case let .string(value)?: occurrences = Int(value) ?? 1
            default: break
            }
            var caseIDs: [String] = []
            if case let .array(ids)? = entry["caseIDs"] {
                caseIDs = ids.compactMap { id -> String? in
                    if case let .string(value) = id {
                        return value
                    }
                    return nil
                }
            }
            var note: String?
            if case let .string(value)? = entry["note"], !value.isEmpty {
                note = value
            }
            return SkillProposalEvidence(task: task, occurrences: occurrences, caseIDs: caseIDs, note: note)
        }
    }
}
