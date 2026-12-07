import Foundation

#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

/// `translation_gaps`: what a string catalogue still needs in one language.
public let translationGapsDescriptor = ToolDescriptor(
    name: "translation_gaps",
    description: "Read a .xcstrings string catalogue and list what it still needs in one language — Vietnamese by default, the language this project ships besides English. Each line carries the key and its English text, so a gap can be filled without opening the file. Reports every key with no complete translation, and separately the ones whose translation looks unfinished: the same words as the English, or placeholders in a different order or changed.",
    parameters: .object([
        "type": .string("object"),
        "additionalProperties": .bool(false),
        "properties": .object([
            "path": .object([
                "type": .string("string"),
                "minLength": .number(1),
                "description": .string("Absolute path to the .xcstrings string catalogue to read."),
            ]),
            "language": .object([
                "type": .string("string"),
                "minLength": .number(2),
                "description": .string("Language code to check. Default vi, Vietnamese, the language this project ships besides English; another code runs the same checks but is not the default."),
            ]),
            "only": .object([
                "type": .string("string"),
                "enum": .array([.string("missing"), .string("suspect"), .string("all")]),
                "description": .string("What to list. missing (the default): keys with no complete translation. suspect: keys whose translation looks unfinished. all: both."),
            ]),
            "limit": .object([
                "type": .string("integer"),
                "minimum": .number(1),
                "maximum": .number(2000),
                "description": .string("Keys to list. Default 100. What is left over is counted, not printed."),
            ]),
            "filter": .object([
                "type": .string("string"),
                "description": .string("Only keys whose key or English text contains this text, ignoring case."),
            ]),
        ]),
        "required": .array([.string("path")]),
    ]),
    risk: .readOnly,
    timeoutSeconds: 60
)

/// One key to report: the entry beside the reason it is listed.
private struct Gap {
    let entry: CatalogueEntry
    let note: String?
}

/// Run one call to `translation_gaps`.
public func runTranslationGaps(_ context: ToolCallContext) throws -> ToolOutput {
    let arguments = Arguments(context.arguments)
    let path = try arguments.file("path")
    let language = arguments.optionalString("language") ?? "vi"
    let only = arguments.optionalString("only") ?? "missing"
    let limit = try arguments.count("limit", default: 100, maximum: 2000)
    let filter = arguments.optionalString("filter")

    let catalogue: StringCatalogue
    do {
        catalogue = try StringCatalogue.read(path: path)
    } catch let problem as CatalogueError {
        // A file that is not a catalogue is an answer, not a failure of the
        // call: the person who named the path needs the sentence.
        return ToolOutput.text(problem.description)
    }

    var lines = ["\(language) — \(path)"]
    if language == "vi" {
        lines.append("Vietnamese (vi) is the default language; pass \"language\" to check another one.")
    } else {
        lines.append("Vietnamese (vi) is the default language; \(language) was asked for instead.")
    }
    lines.append("\(catalogue.entries.count + catalogue.skipped) key(s), \(catalogue.skipped) skipped (shouldTranslate: false). A key counts as translated only when every unit or plural case carries a value with the state \"translated\".")

    guard language != catalogue.sourceLanguage else {
        lines.append("\(language) is the language this catalogue is written in, so it has no translations to check.")
        return ToolOutput.text(Output.joined(lines))
    }

    var missing: [Gap] = []
    var suspect: [Gap] = []
    var checked = 0
    let needle = filter?.lowercased()

    for entry in catalogue.entries {
        if let needle,
           !entry.key.lowercased().contains(needle),
           !entry.source.lowercased().contains(needle) {
            continue
        }
        checked += 1
        let translation = catalogue.translation(of: entry, language: language)
        guard translation.complete else {
            missing.append(Gap(entry: entry, note: nil))
            continue
        }
        if let reason = uncheckedReason(entry: entry, translation: translation.text, language: language, catalogue: catalogue) {
            suspect.append(Gap(entry: entry, note: reason))
        }
    }

    /// A key with the language named on its own is a gap; a `note` marks one
    /// that needs reading.
    func line(_ gap: Gap) -> String {
        let head = gap.entry.source == gap.entry.key
            ? oneLine(gap.entry.key)
            : "\(oneLine(gap.entry.key)) — \(oneLine(gap.entry.source))"
        return gap.note.map { "\(head)   (\($0))" } ?? head
    }

    var sections: [(title: String, gaps: [Gap])] = []
    switch only {
    case "suspect": sections = [("suspect", suspect)]
    case "all": sections = [("missing", missing), ("suspect", suspect)]
    default: sections = [("missing", missing)]
    }

    let wanted = sections.reduce(0) { $0 + $1.gaps.count }
    lines.append("\(checked) key(s) checked\(needle == nil ? "" : " (after the filter)"), \(missing.count) missing, \(suspect.count) suspect, \(wanted) to list.")

    if wanted == 0 {
        if missing.isEmpty, suspect.isEmpty {
            lines.append("Nothing to fill: every key has a complete \(language) translation and none looks unfinished.")
        } else if missing.isEmpty {
            lines.append("Nothing is missing; \(suspect.count) key(s) look unfinished — pass only: suspect to list them.")
        } else {
            lines.append("Nothing listed: \(missing.count) key(s) are missing — pass only: missing to list them, or only: all for both.")
        }
        return ToolOutput.text(Output.joined(lines))
    }

    var remaining = limit
    for section in sections where !section.gaps.isEmpty {
        lines.append("── \(section.title), \(section.gaps.count) key(s)")
        if section.title == "suspect" {
            lines.append("Read each of these: a name that stays the same in both languages is listed too, and a form that varies only when its count does not match the English.")
        }
        for gap in section.gaps {
            guard remaining > 0 else { break }
            lines.append(line(gap))
            remaining -= 1
        }
        if remaining == 0 { break }
    }
    if wanted > limit {
        lines.append("… \(wanted - limit) more not listed (limit \(limit)); raise limit, at most 2000, or pass filter to narrow.")
    }
    return ToolOutput.text(Output.joined(lines))
}

/// Why a translation that is there still wants reading: it repeats the
/// English, or its numbers no longer line up with it.
///
/// A language spells plurals its own way — English keeps one form for the
/// count and one for the rest, Arabic keeps six — so an entry that varies is
/// read case by case and never word for word: an English form that omits the
/// count is no reason to call another language's form wrong. What is worth
/// reading there is a number the English never uses, and one the language
/// drops where every English form carries it; a `zero` form says no count at
/// all and is left alone.
private func uncheckedReason(
    entry: CatalogueEntry,
    translation: String?,
    language: String,
    catalogue: StringCatalogue
) -> String? {
    guard let translation else { return nil }
    let english = entry.source.trimmingCharacters(in: .whitespacesAndNewlines)
    let localised = translation.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !english.isEmpty, !localised.isEmpty else { return nil }

    let englishCases = catalogue.pluralCases(of: entry, language: catalogue.sourceLanguage)
    var localisedCases = catalogue.pluralCases(of: entry, language: language)
    if localisedCases.isEmpty { localisedCases = ["single": localised] }
    let varied = englishCases.keys.contains { $0 != "single" } || localisedCases.keys.contains { $0 != "single" }

    if varied {
        let englishForms = englishCases.isEmpty ? [english] : englishCases.values.sorted()
        var englishPlaceholders: Set<String> = []
        for form in englishForms { englishPlaceholders.formUnion(placeholders(in: form)) }
        var alwaysSpoken: [String] = []
        if englishForms.count > 1, let first = englishCases.values.first {
            alwaysSpoken = placeholders(in: first).filter { placeholder in
                englishCases.values.allSatisfy { placeholders(in: $0).contains(placeholder) }
            }
        }
        for name in localisedCases.keys.sorted() {
            guard let text = localisedCases[name] else { continue }
            let into = placeholders(in: text)
            let form = name == "single" ? "this translation" : "the \(name) form"
            let unknown = into.filter { !englishPlaceholders.contains($0) }
            if !unknown.isEmpty {
                return "\(form) uses \(unknown.joined(separator: " ")), which the English never uses"
            }
            if name == "single", englishForms.count > 1 {
                return "written as one form where the English varies with the count"
            }
            if name != "zero", name != "one", !alwaysSpoken.isEmpty {
                let dropped = alwaysSpoken.filter { !into.contains($0) }
                if !dropped.isEmpty {
                    return "\(form) leaves out \(dropped.joined(separator: " ")), which every English form carries"
                }
            }
        }
        return nil
    }

    if localised == english, english.rangeOfCharacter(from: .letters) != nil {
        return "the same as the English"
    }
    let from = placeholders(in: english)
    let into = placeholders(in: localised)
    guard from != into else { return nil }
    let positioned = from.contains { $0.contains("$") } || into.contains { $0.contains("$") }
    if !positioned, from.sorted() == into.sorted() {
        return "placeholders in a different order — English has \(from.joined(separator: " ")), \(language) has \(into.joined(separator: " "))"
    }
    var note = "placeholders differ — English has \(from.isEmpty ? "none" : from.joined(separator: " "))"
    note += ", \(language) has \(into.isEmpty ? "none" : into.joined(separator: " "))"
    return note
}

/// One line out of a key or a sentence that may hold a newline: a catalogue
/// key can be several lines, and one key goes on one line of the answer.
private func oneLine(_ text: String) -> String {
    text
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\n", with: "\\n")
        .replacingOccurrences(of: "\r", with: "\\r")
        .replacingOccurrences(of: "\t", with: "\\t")
}

/// The format specifiers a sentence carries, in the order they appear.
/// `%%` is a literal percent and is not one.
private func placeholders(in text: String) -> [String] {
    let source = text as NSString
    let whole = NSRange(location: 0, length: source.length)
    return placeholderExpression.matches(in: text, range: whole).map { source.substring(with: $0.range) }
}

private let placeholderExpression = try! NSRegularExpression(
    pattern: #"%(?:[0-9]+\$)?[-+ #0']*[0-9]*(?:\.[0-9]+)?(?:hh|h|ll|l|q|L|z|j|t)?[@dDuUxXoOfFeEgGcCsSpaA]"#
)
