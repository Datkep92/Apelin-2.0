import ApelinProtocol
import Foundation
import KWWKAgent

// FORK-PERSONALISATION: kỹ năng chạy trong ngữ cảnh tách (`context: fork`) (owner, 2026-12-10)
/// Where a skill's instructions are read. `inline` is the ordinary skill: a
/// task that matches it calls `apelin_skill_read` and the body comes back
/// into this conversation. `fork` is a skill whose frontmatter declares
/// `context: fork`: its body is never loaded here — `apelin_skill_read`
/// answers a one-line pointer instead, and the work is handed to the
/// read-only helper with `apelin_explore`'s `skill` argument, which reads the
/// body only into the helper's own small context.
public enum SkillContext: String, Sendable, Hashable {
    case inline
    case fork
}

/// A skill as the session uses it.
public struct SkillDocument: Sendable, Hashable {
    public var name: String
    public var description: String
    public var body: String
    /// True for skills read from the user's folder.
    public var isUserSkill: Bool
    /// The folder a user skill's `SKILL.md` sits in, whose other files
    /// `apelin_skill_read` may read; nil for a built-in or a root-level `.md`.
    public var directory: String?
    /// A built-in skill's files, by name, which `apelin_skill_read` serves as a
    /// user skill's folder is served.
    public var files: [String: String]
    /// A user skill's place in the skills folder, relative to it: what
    /// removing the skill takes away (`SkillCatalog.location`).
    public var location: String?
    /// Which projects this skill's prompt listing belongs to; a user skill
    /// is offered everywhere.
    // FORK-PERSONALISATION: skills are offered per project kind (owner, 2026-12-09)
    public var audience: SkillAudience
    /// False when switched off in Settings ▸ Skills: the prompt hides it,
    /// but `apelin_skill_read` still serves it by name.
    // FORK-PERSONALISATION: a skill can be switched off per device (owner, 2026-12-09)
    public var isEnabled: Bool
    /// Where the skill's body is read: in this conversation, or in the
    /// read-only helper's own context (`context: fork` in a file skill's
    /// frontmatter).
    // FORK-PERSONALISATION: kỹ năng chạy trong ngữ cảnh tách (`context: fork`) (owner, 2026-12-10)
    public var context: SkillContext
    /// The tools a file skill's `tools:` frontmatter names for the read-only
    /// helper `apelin_explore` runs: read tools, or MCP tools named
    /// `mcp__<server>__<tool>`. nil — no such line — keeps the helper's own
    /// eight read tools, exactly as a skill without the line behaved before.
    // FORK-PERSONALISATION: kỹ năng cấp công cụ cho trợ lý phụ (owner, 2026-12-10)
    public var tools: [String]?

    public init(
        name: String,
        description: String,
        body: String,
        isUserSkill: Bool = false,
        directory: String? = nil,
        files: [String: String] = [:],
        location: String? = nil,
        audience: SkillAudience = .everyProject,
        isEnabled: Bool = true,
        context: SkillContext = .inline,
        tools: [String]? = nil,
    ) {
        self.name = name
        self.description = description
        self.body = body
        self.isUserSkill = isUserSkill
        self.directory = directory
        self.files = files
        self.location = location
        self.audience = audience
        self.isEnabled = isEnabled
        self.context = context
        self.tools = tools
    }
}

/// Something in the skills folder that is not offered as it stands, or is
/// offered with a warning: kwwk's diagnostic, or a built-in's name taken.
public struct SkillProblem: Sendable, Hashable, CustomStringConvertible {
    public var path: String
    /// What removing it takes away, relative to the skills folder.
    public var location: String?
    public var message: String

    public var description: String {
        "\(path): \(message)"
    }
}

/// The built-in skills plus the user's, from
/// `~/Documents/wiki.qaq.apelin/skills` (kwwk's skill format: a folder per
/// skill with a `SKILL.md`, or a root-level `.md`, with `name` and
/// `description` frontmatter).
///
/// The system prompt lists only each skill's name and description, as pi's
/// `<available_skills>` does; the body is read on demand with `apelin_skill_read`,
/// since the file tools cannot read outside the project.
public enum SkillCatalog {
    public static func load(userDirectory: URL) -> (skills: [SkillDocument], diagnostics: [SkillProblem]) {
        // A built-in's audience comes from the label table; a user skill is
        // offered everywhere. A skill switched off in Settings is loaded
        // still (apelin_skill_read serves it), just not listed.
        // FORK-PERSONALISATION: a project is offered only its kind of skill, and a skill can be switched off (owner, 2026-12-09)
        let disabled = DisabledSkills.read(in: userDirectory)
        var skills = BuiltInSkills.all.map { skill -> SkillDocument in
            var skill = skill
            skill.audience = SkillScope.audience(for: skill.name)
            skill.isEnabled = !disabled.contains(skill.name)
            return skill
        }
        var names = Set(skills.map(\.name))
        let loaded = Skills.load(directories: [userDirectory.path], useIndex: false)
        let userRoot = userDirectory.standardizedFileURL.path
        var diagnostics = loaded.diagnostics.map {
            SkillProblem(path: $0.path, location: location(of: $0.path, in: userRoot), message: $0.message)
        }
        for skill in loaded.skills where !skill.disableModelInvocation {
            // A built-in name is not overridden by a file.
            guard names.insert(skill.name).inserted else {
                diagnostics.append(SkillProblem(
                    path: skill.path,
                    location: location(of: skill.path, in: userRoot),
                    message: "“\(skill.name)” is the name of a built-in skill. Rename this skill to use it.",
                ))
                continue
            }
            let file = URL(fileURLWithPath: skill.path).standardizedFileURL
            let folder = file.deletingLastPathComponent().path
            skills.append(SkillDocument(
                name: skill.name,
                description: skill.description,
                body: skill.body,
                isUserSkill: true,
                directory: file.lastPathComponent == "SKILL.md" && folder != userRoot ? folder : nil,
                location: location(of: skill.path, in: userRoot),
                isEnabled: !disabled.contains(skill.name),
                context: context(ofSkillFileAt: skill.path),
                // FORK-PERSONALISATION: kỹ năng cấp công cụ cho trợ lý phụ (owner, 2026-12-10)
                tools: tools(ofSkillFileAt: skill.path),
            ))
        }
        return (skills, diagnostics)
    }

    /// A skill file's place in the skills folder `root`, as removing the
    /// skill takes it away: a `SKILL.md`'s folder, else the file itself;
    /// nil outside the folder, or for the folder itself.
    static func location(of path: String, in root: String) -> String? {
        let file = URL(fileURLWithPath: path).standardizedFileURL
        let removed = file.lastPathComponent == "SKILL.md" ? file.deletingLastPathComponent() : file
        let prefix = root.hasSuffix("/") ? root : root + "/"
        guard removed.path.hasPrefix(prefix) else { return nil }
        return String(removed.path.dropFirst(prefix.count))
    }

    // FORK-PERSONALISATION: kỹ năng chạy trong ngữ cảnh tách (`context: fork`) (owner, 2026-12-10)
    /// The skill a name names, as `apelin_explore` resolves it from its
    /// `skill` argument: a skill's own name, or an old name a built-in
    /// answers to (`BuiltInSkills.legacyNames`). nil when neither does.
    static func document(named name: String, userDirectory: URL) -> SkillDocument? {
        let skills = load(userDirectory: userDirectory).skills
        let resolved = skills.contains { $0.name == name } ? name : BuiltInSkills.legacyNames[name] ?? name
        return skills.first { $0.name == resolved }
    }

    /// A file skill's `context:` frontmatter, read the way kwwk reads that
    /// file: flat `key: value` pairs between the first `---` lines. Only
    /// `fork` is meaningful; anything else — the line missing, a value kwwk
    /// does not know, or the key outside the frontmatter — keeps the skill
    /// inline, exactly as a skill with no such line behaved before.
    static func context(ofSkillFileAt path: String) -> SkillContext {
        guard let raw = try? String(contentsOfFile: path, encoding: .utf8) else { return .inline }
        return context(inFrontmatterOf: raw)
    }

    static func context(inFrontmatterOf content: String) -> SkillContext {
        guard let value = values(of: "context", inFrontmatterOf: content).first else { return .inline }
        return SkillContext(rawValue: value.lowercased()) ?? .inline
    }

    // FORK-PERSONALISATION: kỹ năng cấp công cụ cho trợ lý phụ (owner, 2026-12-10)
    /// A file skill's `tools:` frontmatter, read from its `SKILL.md`.
    static func tools(ofSkillFileAt path: String) -> [String]? {
        guard let raw = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        return tools(inFrontmatterOf: raw)
    }

    /// A file skill's `tools:` frontmatter, read the way `context:` is: the
    /// tools its read-only helper may hold — one, or several — as
    /// `tools: file_grep` or `tools: [file_grep, mcp__notes__search]`, each
    /// named as the agent calls it (the code's own spelling, `fileGrep`, reads
    /// the same). nil — the line missing, or no name in it — keeps the
    /// helper's own eight read tools, exactly as a file with no such line
    /// behaved before. A name is taken as it is written; which of them the
    /// helper may really hold is `SubAgent.Grant`'s to decide, never this
    /// reader's.
    static func tools(inFrontmatterOf content: String) -> [String]? {
        guard let raw = values(of: "tools", inFrontmatterOf: content).first else { return nil }
        var body = raw
        if body.hasPrefix("[") { body = String(body.dropFirst()) }
        if body.hasSuffix("]") { body = String(body.dropLast()) }
        let names = body.split(separator: ",").compactMap { item -> String? in
            let name = unquoted(item.trimmingCharacters(in: .whitespaces))
            return name.isEmpty ? nil : name
        }
        return names.isEmpty ? nil : names
    }

    /// Every value a `key:` line carries in a skill file's frontmatter, a
    /// surrounding pair of quotes dropped. A file with no frontmatter answers
    /// none. The one place `context:` and `tools:` are read from.
    private static func values(of key: String, inFrontmatterOf content: String) -> [String] {
        guard let lines = frontmatter(of: content) else { return [] }
        var values: [String] = []
        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            guard let colon = rawLine.firstIndex(of: ":") else { continue }
            guard String(rawLine[..<colon]).trimmingCharacters(in: .whitespaces) == key else { continue }
            let value = String(rawLine[rawLine.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            values.append(unquoted(value))
        }
        return values
    }

    /// The lines between a skill file's first `---` pair, or none when it has
    /// no frontmatter: kwwk reads that block as flat `key: value` pairs, and
    /// so does the catalogue.
    private static func frontmatter(of content: String) -> [String]? {
        let normalized = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        guard normalized.hasPrefix("---") else { return nil }
        let afterFence = normalized.index(normalized.startIndex, offsetBy: 3)
        guard let closing = normalized.range(of: "\n---", range: afterFence ..< normalized.endIndex) else {
            return nil
        }
        var start = afterFence
        if start < closing.lowerBound, normalized[start] == "\n" {
            start = normalized.index(after: start)
        }
        return normalized[start ..< closing.lowerBound]
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
    }

    /// A frontmatter value without a surrounding pair of quotes, if it carries
    /// one: `context: "fork"` and `context: fork` read the same.
    private static func unquoted(_ value: String) -> String {
        guard value.count >= 2, (value.hasPrefix("\"") && value.hasSuffix("\""))
            || (value.hasPrefix("'") && value.hasSuffix("'"))
        else {
            return value
        }
        return String(value.dropFirst().dropLast())
    }

    /// The skills section of the prompt, listing only the skills that are
    /// switched on and whose audience offers this project's, so a web project
    /// is not taught how to sign entitlements.
    // FORK-PERSONALISATION: the prompt lists only the project's kind of skill, and none switched off (owner, 2026-12-09)
    static func promptSection(_ skills: [SkillDocument], profile: ProjectProfile) -> String {
        let offered = skills.filter { $0.isEnabled && $0.audience.offers(profile.audience) }
        guard !offered.isEmpty else { return "" }
        var lines = [
            "# Skills",
            "Skills hold detailed instructions for particular tasks. When a task matches a skill's description, call apelin_skill_read with its name before you start, and follow it.",
            "",
            "<available_skills>",
        ]
        for skill in offered {
            let source = skill.isUserSkill ? " source=\"user\"" : ""
            lines.append("<skill name=\"\(escape(skill.name))\"\(source)>\(escape(skill.description))</skill>")
        }
        lines.append("</available_skills>")
        return lines.joined(separator: "\n")
    }

    private static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
