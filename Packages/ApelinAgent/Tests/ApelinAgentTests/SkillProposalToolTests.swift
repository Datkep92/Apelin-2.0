// FORK-PERSONALISATION: IDE C7b — bài kiểm công cụ đề nghị kỹ năng (owner, 2026-12-15).
//
// apelin_skill_propose: a skill learned from work, asked about with the whole
// proposal on the card, saved switched off — never offered to a chat on the
// model's word — and recorded in the learning ledger C7a keeps.

@testable import ApelinAgent
import enum ApelinProtocol.AgentToolName
import enum ApelinProtocol.DisabledSkills
import Foundation
import KWWKAgent
import KWWKAI
import Testing

@Suite("Skill proposal tool")
struct SkillProposalToolTests {
    private static let instructions = "# Release notes\nSymptom first, one bullet per change."

    private static func proposal(
        name: String = "phone-release-notes",
        instructions: String = SkillProposalToolTests.instructions,
        evidence: [JSONValue] = [.object([
            "task": "wrote a release's notes by hand twice",
            "occurrences": .int(2),
            "caseIDs": .array([.string("case-7")]),
        ])],
        checks: [String] = ["Every bullet names the symptom the user met."],
    ) -> JSONValue {
        [
            "name": .string(name),
            "whenToUse": "Use when writing a release's notes from a phone.",
            "instructions": .string(instructions),
            "evidence": .array(evidence),
            "checks": .array(checks.map { .string($0) }),
            "offSwitch": "Switch it off in Settings ▸ Skills.",
        ]
    }

    private static func text(_ result: AgentToolResult) -> String {
        result.content.compactMap {
            if case let .text(content) = $0 {
                content.text
            } else {
                nil
            }
        }
        .joined()
    }

    private func skillFile(_ harness: DigestApprovalTests.Harness, _ name: String) -> String? {
        let url = harness.home.dataRoot.skills.appendingPathComponent(name).appendingPathComponent("SKILL.md")
        return (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) }
    }

    private func ledger(_ harness: DigestApprovalTests.Harness) throws -> SkillLearningLedger {
        try SkillLearningStore(root: harness.home.dataRoot.url).read()
    }

    @Test(.timeLimit(.minutes(1)))
    func `a proposal asks with all of it, and is saved switched off`() async throws {
        let harness = try DigestApprovalTests.Harness(skills: true)
        defer { harness.home.remove() }

        let (saved, asked) = try await harness.run(.skillPropose, Self.proposal())
        #expect(asked.count == 1)
        guard case let .skillProposal(card)? = asked.first?.detail else {
            Issue.record("the card names the proposal")
            return
        }
        #expect(card.name == "phone-release-notes")
        #expect(card.whenToUse == "Use when writing a release's notes from a phone.")
        #expect(card.instructions.contains("Symptom first"))
        #expect(card.evidence.count == 1 && card.evidence.first?.occurrences == 2)
        #expect(card.evidence.first?.caseIDs == ["case-7"])
        #expect(card.checks == ["Every bullet names the symptom the user met."])
        #expect(card.offSwitch == "Switch it off in Settings ▸ Skills.")
        #expect(card.text == "---\nname: phone-release-notes\ndescription: Use when writing a release's notes from a phone.\n---\n\n# Release notes\nSymptom first, one bullet per change.\n")
        #expect(asked.first?.allowsSessionScope == false, "never granted for the session")

        // The text the user read is the text on disk, and nothing offers it.
        #expect(skillFile(harness, "phone-release-notes") == card.text)
        #expect(DisabledSkills.read(in: harness.home.dataRoot.skills).contains("phone-release-notes"))
        let catalog = SkillCatalog.load(userDirectory: harness.home.dataRoot.skills)
        #expect(catalog.diagnostics.isEmpty)
        #expect(catalog.skills.contains { $0.name == "phone-release-notes" && $0.isUserSkill && !$0.isEnabled })
        #expect(Self.text(saved).contains("\"enabled\" : false"))

        // The ledger keeps it, approved, as one version of the approved text.
        let entry = try #require(try ledger(harness).entry(named: "phone-release-notes"))
        #expect(entry.state == .approved)
        #expect(entry.version == 1)
        #expect(entry.content == card.text)
        #expect(entry.contentHash == SkillLearningProposal.hash(of: card.text))
        #expect(entry.proposal.evidence.first?.caseIDs == ["case-7"])
    }

    @Test(.timeLimit(.minutes(1)))
    func `a declined proposal writes neither the skill nor the ledger`() async throws {
        let harness = try DigestApprovalTests.Harness(skills: true)
        defer { harness.home.remove() }
        await #expect(throws: ToolDeniedError.self) {
            _ = try await harness.run(.skillPropose, Self.proposal(), answering: .deny(reason: nil))
        }
        #expect(skillFile(harness, "phone-release-notes") == nil)
        #expect(try ledger(harness).entries.isEmpty)
    }

    @Test(.timeLimit(.minutes(1)))
    func `a proposal without evidence, checks or with a secret is refused before anyone is asked`() async throws {
        let harness = try DigestApprovalTests.Harness(skills: true)
        defer { harness.home.remove() }

        await #expect(throws: ToolArgumentError.self) {
            _ = try await harness.run(.skillPropose, Self.proposal(evidence: []))
        }
        await #expect(throws: ToolArgumentError.self) {
            _ = try await harness.run(.skillPropose, Self.proposal(checks: []))
        }
        await #expect(throws: ToolArgumentError.self) {
            _ = try await harness.run(.skillPropose, Self.proposal(instructions: "Use the key sk-abcdefghijklmnopqrstuvwx when posting."))
        }
        #expect(try ledger(harness).entries.isEmpty)
        #expect(skillFile(harness, "phone-release-notes") == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func `a proposal is never made twice, and its own folder is not proposed again`() async throws {
        let harness = try DigestApprovalTests.Harness(skills: true)
        defer { harness.home.remove() }
        _ = try await harness.run(.skillPropose, Self.proposal())

        await #expect(throws: ToolArgumentError.self) {
            _ = try await harness.run(.skillPropose, Self.proposal())
        }
        #expect(try ledger(harness).entries.count == 1, "one entry, not two")
    }
}
