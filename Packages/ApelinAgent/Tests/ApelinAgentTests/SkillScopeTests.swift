// FORK-PERSONALISATION: a project is offered only the skills of its kind (owner, 2026-12-09)
@testable import ApelinAgent
import Foundation
import Testing

/// The kind of a project, as read from the names at its root, decides which
/// skills the prompt lists: a web project is not taught how to sign
/// entitlements, and `apelin_skill_read` still serves every skill by name.
struct SkillScopeTests {
    private func makeDirectory(_ names: [String] = []) throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("apelin-skill-scope-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for name in names {
            try FileManager.default.createDirectory(at: url.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        return url
    }

    @Test
    func `a web project is every kind, an Apple project is apple-platform, and unknown keeps every skill`() throws {
        let web = try makeDirectory(["package.json"])
        defer { try? FileManager.default.removeItem(at: web) }
        let apple = try makeDirectory(["Makefile"])
        defer { try? FileManager.default.removeItem(at: apple) }
        let unknown = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: unknown) }
        let xcode = try makeDirectory(["MyApp.xcodeproj"])
        defer { try? FileManager.default.removeItem(at: xcode) }

        #expect(ProjectProfile.read(at: web.path).audience == .everyProject)
        #expect(ProjectProfile.read(at: web.path).summary == "a project built around package.json")
        #expect(ProjectProfile.read(at: apple.path).audience == .applePlatform)
        #expect(ProjectProfile.read(at: xcode.path).audience == .applePlatform)
        #expect(ProjectProfile.read(at: unknown.path).audience == .applePlatform)
        #expect(ProjectProfile.read(at: unknown.path).summary == "a project whose kind is not yet known")
    }

    @Test
    func `the prompt hides a device skill from a web project but keeps the everyday ones`() {
        let skills = BuiltInSkills.all.map { skill -> SkillDocument in
            var skill = skill
            skill.audience = SkillScope.audience(for: skill.name)
            return skill
        }
        let web = ProjectProfile(audience: .everyProject, summary: "a project built around package.json")
        let section = SkillCatalog.promptSection(skills, profile: web)
        #expect(!section.contains("<skill name=\"apelin-tweak-development\">"))
        #expect(!section.contains("<skill name=\"apelin-icli\">"))
        #expect(section.contains("<skill name=\"apelin-git-workflow\">"))
        #expect(section.contains("<skill name=\"apelin-external-build\">"))

        let apple = ProjectProfile(audience: .applePlatform, summary: "Apple-platform work on this device")
        let full = SkillCatalog.promptSection(skills, profile: apple)
        #expect(full.contains("<skill name=\"apelin-tweak-development\">"))
        #expect(full.contains("<skill name=\"apelin-git-workflow\">"))
    }

    @Test
    func `a skill missing from the label table is offered everywhere`() {
        #expect(SkillScope.audience(for: "some-new-skill") == .everyProject)
        #expect(SkillAudience.everyProject.offers(.everyProject))
        #expect(SkillAudience.everyProject.offers(.applePlatform))
        #expect(SkillAudience.applePlatform.offers(.applePlatform))
        #expect(!SkillAudience.applePlatform.offers(.everyProject))
    }
}
