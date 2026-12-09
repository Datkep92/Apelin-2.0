// FORK-PERSONALISATION: a project is offered only the skills of its kind, and a skill can be switched off (owner, 2026-12-09)
import Foundation

/// Who a skill is for. The prompt lists a skill only when its audience
/// offers the project's: an Apple-platform skill (a tweak, a package, the
/// device's own tools) is noise in a web project and the other way round.
///
/// It lives here, beside `AgentSkill`, so the app's Settings screen can name
/// the group without linking the agent, and the agent reads the same value.
public enum SkillAudience: String, Sendable, CaseIterable {
    /// A skill for every project, whatever it is built with.
    case everyProject
    /// A skill for work on this device: tweaks, packages, signing, icli.
    case applePlatform

    /// Whether a project of `audience` is shown this skill: a skill for
    /// every project is shown everywhere, an Apple-platform one only to an
    /// Apple-platform project.
    public func offers(_ audience: SkillAudience) -> Bool {
        self == .everyProject || audience == .applePlatform
    }
}

/// The skills switched off in Settings ▸ Skills, kept at
/// `skills/.disabled.json` as `{"disabled": ["name", …]}`. The app writes it;
/// a session reads it every time the catalogue is loaded, so a switch takes
/// effect from the next turn, and `apelin_skill_read` still serves a skill
/// that is off (it is hidden from the list, not taken away).
public enum DisabledSkills {
    public static let fileName = ".disabled.json"

    /// The names switched off, empty when the file is missing, unreadable or
    /// not the shape it should be.
    public static func read(in directory: URL) -> Set<String> {
        let url = directory.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let names = object["disabled"] as? [String]
        else { return [] }
        return Set(names)
    }

    /// Writes `names`, sorted, as the file `read(in:)` reads.
    public static func write(_ names: Set<String>, in directory: URL) throws {
        let url = directory.appendingPathComponent(fileName)
        let data = try JSONSerialization.data(
            withJSONObject: ["disabled": names.sorted()],
            options: [.prettyPrinted, .sortedKeys],
        )
        try data.write(to: url, options: .atomic)
    }
}
