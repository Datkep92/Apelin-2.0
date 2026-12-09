// FORK-PERSONALISATION: a project is offered only the skills of its kind (owner, 2026-12-09)
@testable import ApelinAgent
import ApelinProtocol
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

    @Test
    func `a skill switched off is hidden from the prompt but still read by name`() throws {
        let folder = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        // no file: nothing is off
        #expect(DisabledSkills.read(in: folder).isEmpty)
        try DisabledSkills.write(["apelin-tweak-development", "not-a-skill"], in: folder)
        #expect(DisabledSkills.read(in: folder) == ["apelin-tweak-development", "not-a-skill"])

        let skills = BuiltInSkills.all.map { skill -> SkillDocument in
            var skill = skill
            skill.audience = SkillScope.audience(for: skill.name)
            skill.isEnabled = !DisabledSkills.read(in: folder).contains(skill.name)
            return skill
        }
        let apple = ProjectProfile(audience: .applePlatform, summary: "Apple-platform work on this device")
        let section = SkillCatalog.promptSection(skills, profile: apple)
        #expect(!section.contains("<skill name=\"apelin-tweak-development\">"))
        #expect(section.contains("<skill name=\"apelin-bootstrap-paths\">"))

        // apelin_skill_read keeps serving the switched-off skill.
        let reader = SkillReader(userDirectory: folder)
        #expect(try reader.read(["name": "apelin-tweak-development"]).contains("Tweak development"))

        // switching it back on lists it again
        try DisabledSkills.write([], in: folder)
        let again = skills.map { skill -> SkillDocument in
            var skill = skill
            skill.isEnabled = !DisabledSkills.read(in: folder).contains(skill.name)
            return skill
        }
        #expect(SkillCatalog.promptSection(again, profile: apple).contains("<skill name=\"apelin-tweak-development\">"))

        // a file that is not the shape reads as nothing off
        try Data("not json".utf8).write(to: folder.appendingPathComponent(DisabledSkills.fileName))
        #expect(DisabledSkills.read(in: folder).isEmpty)
    }
}
