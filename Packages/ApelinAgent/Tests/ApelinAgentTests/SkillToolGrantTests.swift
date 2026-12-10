// FORK-PERSONALISATION: kỹ năng cấp công cụ cho trợ lý phụ (owner, 2026-12-10)
@testable import ApelinAgent
import Foundation
import KWWKAgent
import KWWKAI
import Testing

/// A file skill may name the tools its read-only helper holds, with a `tools:`
/// line in its frontmatter (`tools: file_grep`, or a list). A skill with no
/// such line keeps the helper's own eight read tools, and the helper never
/// holds more than a reading whatever the line says: a name it may not hold is
/// refused by name and the rest of the list stands.
struct SkillToolGrantTests {
    /// A skill file whose frontmatter may carry a `tools:` line.
    private func writeSkill(_ home: TemporaryHome, folder: String, name: String, tools: String?) throws {
        let directory = home.dataRoot.skills.appendingPathComponent(folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let line = tools.map { "tools: \($0)\n" } ?? ""
        let skill = "---\nname: \(name)\ndescription: Use for \(name) work.\n\(line)---\nbody-marker\n"
        try skill.write(to: directory.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    }

    private func runner(_ home: TemporaryHome) throws -> ToolRunner {
        try ToolRunner(sessionID: UUID().uuidString, project: home.project, root: ScopedRoot(home.projectURL),
                       policy: ApprovalPolicy(mode: .confirm), backend: MockBackend(), digests: MockDigestLedger(),
                       gate: ApprovalGate { _ in }, skills: home.dataRoot.skills)
    }

    // MARK: - The frontmatter line

    @Test
    func `tools: is read from the frontmatter, one name or several`() {
        #expect(SkillCatalog.tools(inFrontmatterOf: "---\nname: a\ndescription: d\ntools: file_grep\n---\nbody") == ["file_grep"])
        #expect(SkillCatalog.tools(inFrontmatterOf: "---\nname: a\ntools: [file_grep, file_find]\n---\nbody") == ["file_grep", "file_find"])
        #expect(SkillCatalog.tools(inFrontmatterOf: "---\nname: a\ntools: file_grep, file_find\n---\nbody") == ["file_grep", "file_find"])
        #expect(SkillCatalog.tools(inFrontmatterOf: "---\nname: a\ntools: \"file_grep\"\n---\nbody") == ["file_grep"])
        #expect(SkillCatalog.tools(inFrontmatterOf: "---\nname: a\ntools: [ file_grep , mcp__notes__search ]\n---\nbody") == ["file_grep", "mcp__notes__search"])
        // No line, an empty line, no frontmatter: the helper keeps its own eight.
        #expect(SkillCatalog.tools(inFrontmatterOf: "---\nname: a\ndescription: d\n---\nbody") == nil)
        #expect(SkillCatalog.tools(inFrontmatterOf: "---\nname: a\ntools:\n---\nbody") == nil)
        #expect(SkillCatalog.tools(inFrontmatterOf: "---\nname: a\ntools: []\n---\nbody") == nil)
        #expect(SkillCatalog.tools(inFrontmatterOf: "no frontmatter\ntools: file_grep\n") == nil)
        #expect(SkillCatalog.tools(inFrontmatterOf: "---\nname: a\n---\ntools: file_grep\n") == nil)
        // A `tools:` line read beside `context:`, both from the same block.
        #expect(SkillCatalog.context(inFrontmatterOf: "---\nname: a\ntools: file_grep\ncontext: fork\n---\nbody") == .fork)
    }

    @Test
    func `a file skill's tools come from its frontmatter, a built-in has none`() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try writeSkill(home, folder: "granting", name: "granting", tools: "file_grep")
        try writeSkill(home, folder: "plain", name: "plain", tools: nil)

        let skills = SkillCatalog.load(userDirectory: home.dataRoot.skills).skills
        #expect(skills.first { $0.name == "granting" }?.tools == ["file_grep"])
        #expect(skills.first { $0.name == "plain" }?.tools == nil)
        for skill in BuiltInSkills.all {
            #expect(skill.tools == nil, "\(skill.name) declares no tools")
        }
    }

    // MARK: - What the helper may hold

    @Test
    func `a declared read tool is held, whatever its spelling`() {
        #expect(SubAgent.Grant.resolve(["file_grep"]) == SubAgent.Grant(held: [.read(.fileGrep)], refused: []))
        #expect(SubAgent.Grant.resolve(["fileGrep"]) == SubAgent.Grant(held: [.read(.fileGrep)], refused: []))
        #expect(SubAgent.Grant.resolve([" file_grep "]) == SubAgent.Grant(held: [.read(.fileGrep)], refused: []))
        // The same tool named twice is held once.
        #expect(SubAgent.Grant.resolve(["file_grep", "fileGrep"]) == SubAgent.Grant(held: [.read(.fileGrep)], refused: []))
    }

    @Test
    func `no tools: line keeps every read tool`() {
        let grant = SubAgent.Grant.resolve(nil)
        #expect(grant.held.count == SubAgent.allowedToolNames.count)
        #expect(grant.held.map(\.name) == SubAgent.allowedToolNames.map(\.rawValue))
        #expect(grant.refused.isEmpty)
    }

    @Test
    func `a tool the helper may not hold is refused by name, and the rest stands`() {
        let grant = SubAgent.Grant.resolve(["file_write", "file_grep"])
        #expect(grant.held == [.read(.fileGrep)])
        #expect(grant.refused == ["file_write"])
        let message = SubAgent.refusalMessage(grant.refused)
        #expect(message.contains("file_write"))
        #expect(message.contains("mcp__"))
    }

    @Test
    func `a list of tools the helper may not hold leaves it nothing`() {
        let grant = SubAgent.Grant.resolve(["file_write", "shell_run", "apelin_screen_capture"])
        #expect(grant.isEmpty)
        #expect(grant.refused == ["file_write", "shell_run", "apelin_screen_capture"])
    }

    @Test
    func `an MCP tool is held only when this session offers it`() {
        let offered = SubAgent.Grant.resolve(["mcp__notes__search"], mcp: ["mcp__notes__search"])
        #expect(offered.held == [.mcp("mcp__notes__search")])
        #expect(offered.refused.isEmpty)

        let missing = SubAgent.Grant.resolve(["mcp__notes__search"])
        #expect(missing.isEmpty)
        #expect(missing.refused == ["mcp__notes__search"])

        // A server's tool is named exactly: `mcp__<server>__<tool>`, no empty part.
        #expect(SubAgent.Grant.isMCPName("mcp__notes__search"))
        #expect(!SubAgent.Grant.isMCPName("mcp__notes"))
        #expect(!SubAgent.Grant.isMCPName("mcp__"))
        #expect(!SubAgent.Grant.isMCPName("mcp__notes__"))
        #expect(!SubAgent.Grant.isMCPName("file_grep"))
    }

    @Test
    func `the helper is offered exactly the tools it holds`() async throws {
        let read = SubAgent.tools(SubAgent.Grant.resolve(["file_grep", "file_find"]).held, mcp: []) { _, _ in
            throw ToolDeniedError(message: "not run")
        }
        #expect(read.map(\.name) == ["file_grep", "file_find"])

        // An MCP tool this session does not offer is not built for the helper.
        let dropped = SubAgent.tools([.mcp("mcp__notes__search")], mcp: []) { _, _ in
            throw ToolDeniedError(message: "not run")
        }
        #expect(dropped.isEmpty)
    }

    // MARK: - Through apelin_explore

    /// The skill's name reaches the helper with exactly the tools its `tools:`
    /// line allows, and a skill with no such line keeps the eight read tools.
    @Test(.timeLimit(.minutes(1)))
    func `apelin_explore offers the skill's own tools, and the eight read tools when it declares none`() async throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try writeSkill(home, folder: "granting", name: "granting", tools: "file_grep, file_write, mcp__notes__search")
        try writeSkill(home, folder: "plain", name: "plain", tools: nil)
        let runner = try runner(home)
        let offering = Offering()
        await runner.setSubAgent(SubAgent.Host(makeAgent: { _, tools, _ in
            await offering.add(tools.map(\.name))
            return nil
        }))

        func explore(skill: String) async throws {
            _ = try await runner.run(.local(.explore), toolCallID: UUID().uuidString,
                                     arguments: ["task": "Find the hook.", "skill": .string(skill)], cancellation: nil, mcp: nil)
        }

        await #expect(throws: ToolDeniedError.self) { try await explore(skill: "granting") }
        #expect(await offering.first() == ["file_grep"], "the helper was offered a tool the skill may not grant")

        await #expect(throws: ToolDeniedError.self) { try await explore(skill: "plain") }
        #expect(await offering.last() == SubAgent.allowedToolNames.map(\.rawValue))

        // A skill whose list holds nothing the helper may hold never runs it,
        // and says which name was refused.
        try writeSkill(home, folder: "writing", name: "writing", tools: "file_write")
        do {
            try await explore(skill: "writing")
            Issue.record("a skill with no tool the helper may hold should not run the helper")
        } catch let error as ToolArgumentError {
            #expect(error.message.contains("file_write"))
        }
    }
}

/// Collects the tool names the helper was built with, one run at a time.
private actor Offering {
    private var runs: [[String]] = []

    func add(_ names: [String]) {
        runs.append(names)
    }

    func first() -> [String]? {
        runs.first
    }

    func last() -> [String]? {
        runs.last
    }
}
