import Foundation

#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

/// One entry of a `.xcstrings` catalogue, reduced to what a reader needs to
/// fill a gap: the key, the text in the catalogue's own source language, and
/// the localizations a language can then be asked for.
public struct CatalogueEntry {
    /// The key, which in most catalogues is the English sentence itself.
    public let key: String
    /// The text in the catalogue's source language, which is what a person
    /// reads to know what to translate.
    public let source: String
    /// The `comment` an author left for the translator, when there is one.
    public let comment: String?
    /// The entry's localizations, as the file holds them: one dictionary per
    /// language, each a `stringUnit` or a `variations` block.
    let localizations: [String: Any]
}

/// Why a file could not be read as a string catalogue. Each case carries the
/// sentence to print, because every one of them is something the person who
/// named the path has to know.
public enum CatalogueError: Error, CustomStringConvertible {
    case notReadable(String)
    case notCatalogue(String)
    case noKeys(String)

    public var description: String {
        switch self {
        case .notReadable(let detail), .notCatalogue(let detail), .noKeys(let detail):
            return detail
        }
    }
}

/// A string catalogue read once, with its own source language beside it.
public struct StringCatalogue {
    /// The language the catalogue's keys are written in, `en` in every
    /// catalogue this project has.
    public let sourceLanguage: String
    public let entries: [CatalogueEntry]
    /// Entries the catalogue marks `shouldTranslate: false`: they are not
    /// meant to be translated and no check covers them.
    public let skipped: Int

    /// The entry's text in one language, and whether that language is
    /// complete: every unit, or every plural case, carries a non-empty value
    /// whose state is `translated` — the rule `Scripts/check-translations.py`
    /// applies before a build.
    public func translation(of entry: CatalogueEntry, language: String) -> (text: String?, complete: Bool) {
        unit(entry.localizations[language])
    }

    /// The plural (or device) forms of one entry in one language, by case name
    /// — `zero`, `one`, `other` and so on — when the language writes the entry
    /// as variations rather than as one string. Empty when it does not.
    public func pluralCases(of entry: CatalogueEntry, language: String) -> [String: String] {
        cases(entry.localizations[language])
    }

    /// Read and reduce a `.xcstrings` file. Throws `CatalogueError` with a
    /// sentence to print when the path cannot be read, does not hold JSON, is
    /// not a string catalogue, or carries no keys.
    public static func read(path: String) throws -> StringCatalogue {
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
        } catch {
            throw CatalogueError.notReadable("\(path) could not be read: \(error.localizedDescription)")
        }

        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw CatalogueError.notCatalogue("\(path) does not parse as JSON (\(error.localizedDescription)), so it is not a string catalogue (.xcstrings)")
        }

        guard let object = root as? [String: Any] else {
            throw CatalogueError.notCatalogue("\(path) holds a JSON \(name(of: root)), not an object, so it is not a string catalogue (.xcstrings)")
        }
        guard let strings = object["strings"] as? [String: Any] else {
            let present = object.keys.sorted().prefix(8).joined(separator: ", ")
            throw CatalogueError.notCatalogue("\(path) has no \"strings\" object — it holds \(present) — so it is not a string catalogue (.xcstrings)")
        }
        guard !strings.isEmpty else {
            throw CatalogueError.noKeys("\(path) is a string catalogue with no keys: there is nothing to translate")
        }

        let sourceLanguage = object["sourceLanguage"] as? String ?? "en"
        var entries: [CatalogueEntry] = []
        var skipped = 0
        entries.reserveCapacity(strings.count)

        for key in strings.keys.sorted() {
            guard let entry = strings[key] as? [String: Any] else {
                skipped += 1
                continue
            }
            if entry["shouldTranslate"] as? Bool == false {
                skipped += 1
                continue
            }
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            entries.append(
                CatalogueEntry(
                    key: key,
                    source: unit(localizations[sourceLanguage]).text ?? key,
                    comment: entry["comment"] as? String,
                    localizations: localizations
                )
            )
        }

        return StringCatalogue(sourceLanguage: sourceLanguage, entries: entries, skipped: skipped)
    }
}

/// Every form of a localisation that varies — by plural case, or by device —
/// under the name it is reached by. A form written as one string is `single`.
private func cases(_ value: Any?, prefix: String = "") -> [String: String] {
    guard let dictionary = value as? [String: Any] else { return [:] }
    var found: [String: String] = [:]
    if let unit = dictionary["stringUnit"] as? [String: Any], let text = unit["value"] as? String {
        found[prefix.isEmpty ? "single" : prefix] = text
    }
    if let variations = dictionary["variations"] as? [String: Any] {
        for axis in variations.keys.sorted() {
            guard let forms = variations[axis] as? [String: Any] else { continue }
            for name in forms.keys.sorted() {
                let label = prefix.isEmpty ? name : "\(prefix)/\(name)"
                found.merge(cases(forms[name], prefix: label)) { current, _ in current }
            }
        }
    }
    return found
}

/// A name for a JSON value, for the sentence that says the file is not a
/// catalogue.
private func name(of value: Any) -> String {
    switch value {
    case is [Any]: return "array"
    case is String: return "string"
    case is NSNumber: return "number"
    case is NSNull: return "null"
    default: return "value"
    }
}

/// The state of one localization: its text, and whether every part of it
/// carries a translated value.
private func unit(_ value: Any?) -> (text: String?, complete: Bool) {
    guard let dictionary = value as? [String: Any] else { return (nil, false) }
    if let unit = dictionary["stringUnit"] as? [String: Any] {
        let text = unit["value"] as? String
        let state = unit["state"] as? String ?? "translated"
        return (text, state == "translated" && !(text ?? "").isEmpty)
    }
    if let variations = dictionary["variations"] as? [String: Any], !variations.isEmpty {
        var complete = true
        var first: String?
        for plural in variations.values {
            guard let cases = plural as? [String: Any] else { continue }
            for one in cases.values {
                let part = unit(one)
                if first == nil { first = part.text }
                if !part.complete { complete = false }
            }
        }
        return (first, complete)
    }
    return (nil, false)
}
