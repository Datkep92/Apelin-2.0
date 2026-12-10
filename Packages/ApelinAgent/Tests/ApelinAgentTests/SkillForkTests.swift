// FORK-PERSONALISATION: kỹ năng chạy trong ngữ cảnh tách (`context: fork`) (owner, 2026-12-10)
@testable import ApelinAgent
import enum ApelinProtocol.AgentToolName
import Foundation
import KWWKAgent
import KWWKAI
import Testing

/// A skill whose frontmatter declares `context: fork` runs in a separate
/// context: its body never enters the conversation (`apelin_skill_read`
/// answers a one-line pointer), and the work is handed to the read-only
/// helper with `apelin_explore`'s `skill` argument, which loads the body only
/// into the helper's own prompt. A skill with no such line behaves as before.
struct SkillForkTests {
    /// Writes a skill whose frontmatter may carry extra lines after
    /// `description`, `context: fork` among them.
    private func writeSkill(
        _ home: TemporaryHome,
        folder: String,
        name: String,
        body: String,
        frontmatterExtra: String = "",
    ) throws {
        let directory = home.dataRoot.skills.appendingPathComponent(folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let skill = "---\nname: \(name)\ndescription: Use for \(name) work.\(frontmatterExtra)\n---\n\(body)\n"
        try skill.write(to: directory.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    }

    private func runner(_ home: TemporaryHome) throws -> ToolRunner {
        try ToolRunner(sessionID: UUID().uuidString, project: home.project, root: ScopedRoot(home.projectURL),
                       policy: ApprovalPolicy(mode: .confirm), backend: MockBackend(), digests: MockDigestLedger(),
                       gate: ApprovalGate { _ in }, skills: home.dataRoot.skills)
    }

    private func text(_ result: AgentToolResult) -> String {
        result.content.compactMap {
            if case let .text(content) = $0 {
                content.text
            } else {
                nil
            }
        }
        .joined()
    }

    // MARK: - The frontmatter line

    @Test
    func `context: fork is read from the frontmatter, and only there`() {
        #expect(SkillCatalog.context(inFrontmatterOf: "---\nname: a\ndescription: d\ncontext: fork\n---\nbody") == .fork)
        #expect(SkillCatalog.context(inFrontmatterOf: "---\nname: a\ncontext: fork\n---\nbody") == .fork)
        #expect(SkillCatalog.context(inFrontmatterOf: "---\nname: a\ncontext: FORK\n---\nbody") == .fork)
        #expect(SkillCatalog.context(inFrontmatterOf: "---\nname: a\ncontext: \"fork\"\n---\nbody") == .fork)
        #expect(SkillCatalog.context(inFrontmatterOf: "---\nname: a\ncontext: 'fork'\n---\nbody") == .fork)
        // Anything else keeps the skill inline: the line missing, another
        // value, the key outside the frontmatter, or no frontmatter at all.
        #expect(SkillCatalog.context(inFrontmatterOf: "---\nname: a\ndescription: d\n---\nbody") == .inline)
        #expect(SkillCatalog.context(inFrontmatterOf: "---\nname: a\ncontext: inline\n---\nbody") == .inline)
        #expect(SkillCatalog.context(inFrontmatterOf: "---\nname: a\ncontext: other\n---\nbody") == .inline)
        #expect(SkillCatalog.context(inFrontmatterOf: "no frontmatter\ncontext: fork\n") == .inline)
        #expect(SkillCatalog.context(inFrontmatterOf: "---\nname: a\ndescription: d\n---\ncontext: fork\n") == .inline)
        // An empty frontmatter is no fork, and never a fault.
        #expect(SkillCatalog.context(inFrontmatterOf: "---\n---\nbody") == .inline)
    }

    // MARK: - The catalogue

    @Test
    func `a file skill's context comes from its frontmatter, a built-in stays inline`() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try writeSkill(home, folder: "forked", name: "forked", body: "fork-body-marker", frontmatterExtra: "\ncontext: fork")
        try writeSkill(home, folder: "plain", name: "plain", body: "plain-body-marker")

        let skills = SkillCatalog.load(userDirectory: home.dataRoot.skills).skills
        #expect(skills.first { $0.name == "forked" }?.context == .fork)
        #expect(skills.first { $0.name == "plain" }?.context == .inline)
        for skill in BuiltInSkills.all {
            #expect(skill.context == .inline, "\(skill.name) is not a fork skill")
        }

        // The prompt lists a fork skill by name and description like any
        // other, and leaks neither body.
        let prompt = SystemPrompt.make(project: home.project, projectRoot: home.projectURL.path,
                                       skills: skills, mcpServers: [])
        #expect(prompt.contains("<skill name=\"forked\" source=\"user\">Use for forked work.</skill>"))
        #expect(!prompt.contains("fork-body-marker"))
        #expect(!prompt.contains("plain-body-marker"))
    }

    // MARK: - apelin_skill_read

    @Test(.timeLimit(.minutes(1)))
    func `apelin_skill_read points at apelin_explore for a fork skill and never serves its body`() async throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try writeSkill(home, folder: "forked", name: "forked", body: "fork-body-marker", frontmatterExtra: "\ncontext: fork")
        try writeSkill(home, folder: "plain", name: "plain", body: "plain-body-marker")
        let runner = try runner(home)
        func call(_ arguments: JSONValue) async throws -> String {
            try await text(runner.run(.local(.skillRead), toolCallID: UUID().uuidString, arguments: arguments, cancellation: nil, mcp: nil))
        }

        let forked = try await call(["name": "forked"])
        #expect(forked.contains("apelin_explore"))
        #expect(forked.contains("forked"))
        #expect(!forked.contains("fork-body-marker"), "the fork skill's body leaked into the conversation")

        // A skill with no such line is served as it always was.
        let plain = try await call(["name": "plain"])
        #expect(plain.contains("plain-body-marker"))
    }

    // MARK: - apelin_explore

    @Test
    func `apelin_explore's skill argument is documented`() {
        let parameters = AgentToolName.explore.parameters.canonicalJSON
        #expect(parameters.contains("\"skill\""), "the schema offers skill")
        #expect(parameters.contains("apelin_skill_list"))
        let summary = AgentToolName.explore.summary
        #expect(summary.contains("context: fork"))
        #expect(summary.contains("`skill`"))
    }

    /// The helper's own prompt gains the skill; the tool's `skill` argument
    /// is resolved from the skills folder before the helper is built.
    @Test(.timeLimit(.minutes(1)))
    func `apelin_explore loads the named skill into the helper's prompt, not the task`() async throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try writeSkill(home, folder: "forked", name: "forked", body: "fork-body-marker", frontmatterExtra: "\ncontext: fork")
        let runner = try runner(home)

        let captured = Capture()
        await runner.setSubAgent(SubAgent.Host(makeAgent: { instructions, _, _ in
            await captured.add(instructions)
            return nil
        }))

        // A host that cannot start the helper ends the call, but the prompt it
        // was handed is what this checks.
        await #expect(throws: ToolDeniedError.self) {
            _ = try await runner.run(.local(.explore), toolCallID: UUID().uuidString,
                                     arguments: ["task": "Find the hook.", "skill": "forked"], cancellation: nil, mcp: nil)
        }
        let instructions = await captured.first()
        #expect(instructions?.contains("Skill to follow: forked") == true)
        #expect(instructions?.contains("fork-body-marker") == true)

        // A built-in skill resolves too, and an unknown name is refused.
        await #expect(throws: ToolArgumentError.self) {
            _ = try await runner.run(.local(.explore), toolCallID: UUID().uuidString,
                                     arguments: ["task": "x", "skill": "no-such-skill"], cancellation: nil, mcp: nil)
        }
    }

    @Test
    func `the helper's prompt is unchanged when no skill is named`() {
        let plain = SubAgent.composedInstructions(following: nil)
        #expect(plain == SubAgent.instructions)
        let brief = SubAgent.SkillBrief(name: "forked", instructions: "body-marker")
        let withSkill = SubAgent.composedInstructions(following: brief)
        #expect(withSkill.hasPrefix(SubAgent.instructions))
        #expect(withSkill.contains("# Skill to follow: forked"))
        #expect(withSkill.contains("body-marker"))
    }
}

/// Collects the prompts the helper was built with, one at a time.
private actor Capture {
    private var prompts: [String] = []

    func add(_ prompt: String) {
        prompts.append(prompt)
    }

    func first() -> String? {
        prompts.first
    }
}
