// FORK-PERSONALISATION: a project is offered only the skills of its kind, not every skill (owner, 2026-12-09)
import Foundation

/// Who a skill is for. The prompt lists a skill only when its audience
/// offers the project's: an Apple-platform skill (a tweak, a package, the
/// device's own tools) is noise in a web project and the other way round.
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

/// What a project is, as far as choosing skills goes: read from the names at
/// its root, once per prompt.
public struct ProjectProfile: Sendable, Equatable {
    public var audience: SkillAudience
    /// One short sentence saying how the project was recognised, quoted in a
    /// delta when the project's kind changes under a running session.
    public var summary: String

    public init(audience: SkillAudience, summary: String) {
        self.audience = audience
        self.summary = summary
    }

    /// Names at a project root that say Apple-platform work: an Xcode
    /// project or workspace, a package manifest, a tweak's packaging or
    /// sources, a makefile.
    static let appleNames: Set<String> = [
        "Apelin.xcodeproj", "Package.swift", "Packaging", "Sources", "Tweak.xm", "Makefile",
    ]

    /// Names at a project root that say an ordinary software project.
    static let softwareNames = [
        "package.json", "requirements.txt", "pyproject.toml", "Pipfile",
        "Cargo.toml", "go.mod", "composer.json", "Gemfile", "index.html",
    ]

    /// The profile of the project at `path`. A folder that cannot be read
    /// names nothing, and an unrecognised project keeps every skill: too
    /// many is cheaper than a skill the work needs hidden.
    public static func read(at path: String) -> ProjectProfile {
        let names = Set((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [])
        let looksApple = names.contains { name in
            appleNames.contains(name)
                || name.hasSuffix(".xcodeproj") || name.hasSuffix(".xcworkspace")
        }
        if looksApple {
            return ProjectProfile(audience: .applePlatform, summary: "Apple-platform work on this device")
        }
        if let software = softwareNames.first(where: names.contains) {
            return ProjectProfile(audience: .everyProject, summary: "a project built around \(software)")
        }
        return ProjectProfile(audience: .applePlatform, summary: "a project whose kind is not yet known")
    }
}

/// Which audience each built-in skill belongs to. A name missing from the
/// table is offered everywhere: a new skill nobody labelled is still shown,
/// never silently hidden.
enum SkillScope {
    static let audiences: [String: SkillAudience] = [
        "apelin-git-workflow": .everyProject,
        "apelin-external-build": .everyProject,
        "apelin-project-description": .everyProject,
        "apelin-tweak-development": .applePlatform,
        "apelin-bootstrap-paths": .applePlatform,
        "apelin-tweak-runtime": .applePlatform,
        "apelin-preference-bundle": .applePlatform,
        "apelin-device-executables": .applePlatform,
        "apelin-device-languages": .applePlatform,
        "apelin-packaging-and-install": .applePlatform,
        "apelin-package-dependencies": .applePlatform,
        "apelin-package-repository": .applePlatform,
        "apelin-crash-triage": .applePlatform,
        "apelin-icli": .applePlatform,
        "apelin-screen-reading": .applePlatform,
        "apelin-capture-tool": .applePlatform,
    ]

    static func audience(for name: String) -> SkillAudience {
        audiences[name] ?? .everyProject
    }
}
