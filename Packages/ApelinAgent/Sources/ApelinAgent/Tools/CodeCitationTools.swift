import enum ApelinCore.MemorySourceState
import struct ApelinCore.MemorySource
import CryptoKit
import Darwin
import Foundation
import KWWKAI

// FORK-PERSONALISATION: IDE C3c — trích dẫn có dấu nội dung, và nói được còn
// đúng / đã đổi / đã xoá (owner, 2026-12-14).
//
// The citation layer C3a built for the command line, reached from a reply:
// `code_citations` finds a symbol's name in the session's own project and
// pins every hit to the fingerprint of the file it was read from, and a later
// call says whether those citations still hold.
//
// Nothing here opens a file for writing: reading where a name is used grants
// no right to change it, and the write path stays where it was — C1 and the
// user's approval. Every hit is textual, so it is an influence *candidate* at
// `confidence: low`, never a resolved call graph; a citation that cannot be
// traced back to the content it was read from is not "understanding the
// code", and a file whose content changed is `stale`, never still true.

/// `code_citations`, read-only, over the session's own project root. It never
/// reaches another project: its root is the session's, and every path it
/// answers with is relative to it.
struct CodeCitationTools: Sendable {
    let root: ScopedRoot

    /// At most this many citations in one answer.
    static let maximumCitations = 200
    /// What a call gets when it asks for no number.
    static let defaultCitations = 40
    /// At most this many citations one `check` may carry.
    static let maximumChecked = 200
    /// A file larger than this is not read: "not searched", never "no hit".
    static let maximumFileBytes = 1 << 20
    /// The longest line shown back.
    static let maximumLineCharacters = 200
    /// How far the walk goes before it stops.
    static let maximumWalkEntries = 20000
    /// How many files one answer may read.
    static let maximumFiles = 4000

    /// Folders never entered: the repository's own directory, build output,
    /// and the folders a package manager or Xcode fills.
    private static let skippedDirectories: Set<String> = [
        ".git", ".build", ".apelin", ".swiftpm", "node_modules", "Pods", "DerivedData",
    ]

    /// The text files a scan reads by itself. A file named on purpose is read
    /// whatever its name; this list keeps the walk off assets and binaries.
    private static let sourceExtensions: Set<String> = [
        "swift", "m", "mm", "h", "c", "cc", "cpp", "hpp", "cs", "java", "kt", "go", "rs", "rb", "py",
        "js", "jsx", "ts", "tsx", "php", "plist", "json", "md", "txt", "html", "css", "scss",
        "sh", "bash", "zsh", "yml", "yaml", "toml", "sql", "lua", "dart", "r", "conf", "xcconfig",
        "entitlements", "pbxproj", "strings", "xml",
    ]

    /// The words that, immediately before the name, make a hit a declaration
    /// rather than a use. Textual evidence, not a parser: `confidence` stays
    /// `low` either way.
    private static let declarationKeywords = [
        "@interface", "@implementation", "@protocol", "@property",
        "func", "def", "class", "struct", "enum", "protocol", "extension", "typealias", "actor",
        "interface", "function", "const", "let", "var", "typedef", "using", "record", "trait",
        "module", "namespace", "type", "package",
    ]

    // MARK: - resolve

    /// Every place `symbol` is found, one citation per line, each pinned to
    /// the sha256 of the file as this call read it.
    func resolve(_ arguments: JSONValue) throws -> Answer {
        let symbol = try Self.symbol(arguments)
        let limit = min(Self.maximumCitations, max(1, arguments.argInt("max_citations") ?? Self.defaultCitations))
        let expression: NSRegularExpression
        let declaration: NSRegularExpression
        do {
            expression = try NSRegularExpression(pattern: "\\b" + NSRegularExpression.escapedPattern(for: symbol) + "\\b")
            declaration = try NSRegularExpression(pattern: Self.declarationPattern(symbol))
        } catch {
            throw ToolArgumentError("\(symbol) could not be searched for")
        }

        let start: String
        if let named = arguments.argNonEmptyString("path") {
            do {
                start = try root.resolveExisting(named)
            } catch {
                throw ToolArgumentError(
                    "\(named) is not a file or folder of this project (\(error.localizedDescription)); a path is relative to the project, such as Apelin/Application",
                )
            }
        } else {
            start = root.path
        }

        var state = Scan()
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: start, isDirectory: &isDirectory)
        if isDirectory.boolValue {
            walk(start, limit: limit, expression: expression, declaration: declaration, into: &state)
        } else {
            scan(start, limit: limit, expression: expression, declaration: declaration, into: &state)
        }
        return Answer(
            symbol: symbol,
            root: ".",
            files: state.files,
            citations: state.citations,
            scannedFiles: state.scanned,
            truncated: state.truncated,
            note: "Each citation is pinned to the whole file as this call read it, which is why its state is current here. "
                + "A hit is a textual whole-word match, so it is a candidate for what the change touches, not a resolved call graph; "
                + "a declaration is one a declaration keyword introduced on that line, and nothing here was resolved by a parser. "
                + "Call again with action check, passing each path and content_hash, to have the file's content compared now: "
                + "current keeps it, stale means the file changed, gone means it is not there, unknown means it could not be read.",
            notes: state.notes,
        )
    }

    // MARK: - outline and definition

    // FORK-PERSONALISATION: tìm mã theo ký hiệu bằng tree-sitter (owner, 2026-12-18)
    struct SymbolAnswer: Encodable {
        var schemaVersion = 1
        var action: String
        var symbol: String?
        var symbols: [SymbolOutline.Symbol]
        var scannedFiles: Int
        var truncated: Bool
    }

    /// The declarations of one file.
    func outline(_ arguments: JSONValue) throws -> SymbolAnswer {
        let path = try arguments.requireString("path")
        let real = try root.resolveExisting(path)
        guard SymbolOutline.extensions.contains((real as NSString).pathExtension.lowercased()) else {
            throw ToolArgumentError("outline reads Swift, Objective-C, C and C++ files; use file_grep on \(path)")
        }
        guard let data = Self.contents(ofFileAt: real) else {
            throw ToolArgumentError("\(path) is not a readable file under \(Self.maximumFileBytes) bytes")
        }
        return SymbolAnswer(
            action: "outline",
            symbols: SymbolOutline.symbols(in: data, path: root.relative(real)),
            scannedFiles: 1,
            truncated: false,
        )
    }

    /// Where a name is declared, with the lines each declaration covers.
    func definition(_ arguments: JSONValue) throws -> SymbolAnswer {
        let symbol = try Self.symbol(arguments)
        let limit = min(Self.maximumCitations, max(1, arguments.argInt("max_citations") ?? Self.defaultCitations))
        let start = try arguments.argNonEmptyString("path").map { try root.resolveExisting($0) } ?? root.path
        var found: [SymbolOutline.Symbol] = []
        var scanned = 0
        var visited = 0
        var truncated = false
        var stack = [start]
        while let current = stack.popLast(), !truncated {
            var info = stat()
            guard lstat(current, &info) == 0 else { continue }
            if info.st_mode & S_IFMT == S_IFDIR {
                let entries = (try? FileManager.default.contentsOfDirectory(atPath: current)) ?? []
                for entry in entries.sorted(by: >) where !Self.skippedDirectories.contains(entry) {
                    visited += 1
                    stack.append((current as NSString).appendingPathComponent(entry))
                }
                truncated = visited > Self.maximumWalkEntries
                continue
            }
            guard info.st_mode & S_IFMT == S_IFREG,
                  SymbolOutline.extensions.contains((current as NSString).pathExtension.lowercased()),
                  // Parsing is the dear part: only a file that says the name.
                  let data = Self.contents(ofFileAt: current),
                  data.range(of: Data(symbol.utf8)) != nil
            else { continue }
            scanned += 1
            found += SymbolOutline.symbols(in: data, path: root.relative(current)).filter { $0.name == symbol }
            truncated = found.count >= limit || scanned >= Self.maximumFiles
        }
        return SymbolAnswer(
            action: "definition",
            symbol: symbol,
            symbols: Array(found.prefix(limit)),
            scannedFiles: scanned,
            truncated: truncated,
        )
    }

    // MARK: - check

    /// What the citations a reply rests on are now: the same four answers a
    /// memory's sources get, from the same code.
    func check(_ arguments: JSONValue) throws -> CheckAnswer {
        let given = try Self.pinned(arguments)
        let symbol = arguments.argNonEmptyString("symbol")
        var results: [CheckAnswer.Result] = []
        for citation in given {
            let state = MemorySource(path: citation.path, contentHash: citation.contentHash).state(inRoot: root.path)
            results.append(CheckAnswer.Result(
                path: citation.path,
                line: citation.line,
                symbol: citation.symbol ?? symbol,
                contentHash: citation.contentHash,
                state: state.rawValue,
            ))
        }
        let counts = Dictionary(grouping: results, by: \.state).mapValues(\.count)
        let order = ["current", "stale", "gone", "unknown"]
        let summary = order.compactMap { name in counts[name].map { "\($0) \(name)" } }.joined(separator: ", ")
        return CheckAnswer(
            symbol: symbol,
            checked: results.count,
            allCurrent: counts["current"] == results.count,
            summary: summary,
            citations: results,
            note: "A citation whose file changed is stale: it belongs to the revision it was read from, and is never read as still true. "
                + "gone means the file is not there any more — it is not pointed at another file of the same name. "
                + "unknown is not a conclusion: the file could not be read, or the path leaves the project.",
        )
    }

    // MARK: - Answer shapes

    /// What `resolve` answers.
    struct Answer: Encodable {
        /// One file a citation was read from, with the fingerprint every
        /// citation in it carries.
        struct File: Encodable {
            var path: String
            var contentHash: String
            var citations: Int
            /// The file says not to edit it (`generated` / `DO NOT EDIT`).
            var generated: Bool
        }

        struct Citation: Encodable {
            var path: String
            var line: Int
            /// The line as it is, trimmed and clipped.
            var text: String
            /// `declaration` or `reference`.
            var relation: String
            /// What that rests on: `keyword` or `word`.
            var evidence: String
            /// Always `low`: a textual hit is never a resolved relation.
            var confidence: String
            /// How many times the name is on that line.
            var matches: Int
            /// `sha256:<hex>` of the whole file as this call read it.
            var contentHash: String
            /// `current` here by construction — the file was read in this
            /// call; `check` is what answers at another moment.
            var state: String
        }

        var schemaVersion = 1
        var symbol: String
        /// The project, relative — `"."`, or nil when nothing was scanned.
        var root: String?
        var files: [File]
        var citations: [Citation]
        var scannedFiles: Int
        var truncated: Bool
        var note: String
        var notes: [String]
    }

    /// What `check` answers.
    struct CheckAnswer: Encodable {
        struct Result: Encodable {
            var path: String
            var line: Int?
            var symbol: String?
            var contentHash: String
            /// `current`, `stale`, `gone` or `unknown`.
            var state: String
        }

        var schemaVersion = 1
        var symbol: String?
        var checked: Int
        /// True only when every citation is `current`.
        var allCurrent: Bool
        /// The counts, as words: "3 current, 1 stale".
        var summary: String
        var citations: [Result]
        var note: String
    }

    // MARK: - The scan

    /// What one scan gathered.
    private struct Scan {
        var citations: [Answer.Citation] = []
        var files: [Answer.File] = []
        var notes: [String] = []
        var scanned = 0
        var truncated = false
    }

    /// Regular files below `directory`, skipping `.git`, build output and
    /// links, stopping as soon as `limit` citations are held.
    private func walk(
        _ directory: String,
        limit: Int,
        expression: NSRegularExpression,
        declaration: NSRegularExpression,
        into state: inout Scan,
    ) {
        var visited = 0
        var stack = [directory]
        while let current = stack.popLast() {
            guard !state.truncated, state.scanned < Self.maximumFiles else { return }
            guard let entries = try? FileManager.default.contentsOfDirectory(atPath: current) else { continue }
            for entry in entries.sorted() {
                visited += 1
                if visited > Self.maximumWalkEntries {
                    state.notes.append("the project walk stopped at \(Self.maximumWalkEntries) entries; narrow it with path")
                    return
                }
                if Self.skippedDirectories.contains(entry) { continue }
                let full = (current as NSString).appendingPathComponent(entry)
                var info = stat()
                guard lstat(full, &info) == 0 else { continue }
                switch info.st_mode & S_IFMT {
                case S_IFDIR: stack.append(full)
                case S_IFREG: if Self.sourceExtensions.contains((entry as NSString).pathExtension.lowercased()) {
                        scan(full, limit: limit, expression: expression, declaration: declaration, into: &state)
                        if state.truncated { return }
                    }
                default: continue // links are not followed
                }
            }
        }
    }

    /// One file: read once, hashed from those same bytes, and every line the
    /// name is on becomes a citation.
    private func scan(
        _ file: String,
        limit: Int,
        expression: NSRegularExpression,
        declaration: NSRegularExpression,
        into state: inout Scan,
    ) {
        guard root.contains(file), let data = Self.contents(ofFileAt: file), data.prefix(8192).contains(0) == false else { return }
        state.scanned += 1
        let relative = root.relative(file)
        let text = String(decoding: data, as: UTF8.self)
        var hits: [(line: Int, text: String, relation: String, matches: Int)] = []
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            let range = NSRange(line.startIndex..., in: line)
            let matches = expression.numberOfMatches(in: line, range: range)
            guard matches > 0 else { continue }
            if state.citations.count + hits.count >= limit {
                state.truncated = true
                break
            }
            let isDeclaration = declaration.firstMatch(in: line, range: range) != nil
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            hits.append((
                line: index + 1,
                text: trimmed.count > Self.maximumLineCharacters
                    ? String(trimmed.prefix(Self.maximumLineCharacters)) + "…"
                    : trimmed,
                relation: isDeclaration ? "declaration" : "reference",
                matches: matches,
            ))
        }
        // The fingerprint is of the very bytes the lines were read from, and
        // is computed only for a file that really holds a hit.
        guard !hits.isEmpty else { return }
        let hash = "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        for hit in hits {
            state.citations.append(Answer.Citation(
                path: relative,
                line: hit.line,
                text: hit.text,
                relation: hit.relation,
                evidence: hit.relation == "declaration" ? "keyword" : "word",
                confidence: "low",
                matches: hit.matches,
                contentHash: hash,
                state: MemorySourceState.current.rawValue,
            ))
        }
        let generated = Self.isGenerated(text)
        state.files.append(Answer.File(path: relative, contentHash: hash, citations: hits.count, generated: generated))
        if generated {
            state.notes.append("\(relative) says it is generated: a hit in it is not a file to edit")
        }
    }

    // MARK: - Arguments

    /// The name to find: an identifier, so a whole-word search means
    /// something.
    private static func symbol(_ arguments: JSONValue) throws -> String {
        let symbol = try arguments.requireString("symbol").trimmingCharacters(in: .whitespaces)
        guard !symbol.isEmpty else { throw ToolArgumentError("symbol is empty") }
        guard symbol.utf8.count <= 128 else { throw ToolArgumentError("symbol is longer than 128 bytes") }
        let word = { (character: Character) in character.isLetter || character.isNumber || character == "_" }
        guard symbol.allSatisfy(word) else {
            throw ToolArgumentError("symbol is the name of a declaration or a use — a letter, a digit or _, such as FrameSource or apelin_memory_save. It is searched as a whole word, so it holds no space and no punctuation.")
        }
        return symbol
    }

    /// `WriteTarget`-style pins a call gives back: one `{path, content_hash}`
    /// per citation it wants judged.
    private static func pinned(_ arguments: JSONValue) throws -> [Pinned] {
        guard case let .object(object) = arguments, let given = object["citations"] else {
            throw ToolArgumentError(#"check needs citations: [{"path": "Apelin/main.swift", "content_hash": "sha256:…"}], one per citation to judge"#)
        }
        guard case let .array(items) = given else {
            throw ToolArgumentError(#"citations is a list of objects, such as [{"path": "Apelin/main.swift", "content_hash": "sha256:…"}]"#)
        }
        guard !items.isEmpty else { throw ToolArgumentError("citations is empty: give at least one to judge") }
        guard items.count <= maximumChecked else {
            throw ToolArgumentError("at most \(maximumChecked) citations in one check")
        }
        return try items.map { item in
            guard case let .object(fields) = item, case let .string(path)? = fields["path"], !path.isEmpty else {
                throw ToolArgumentError(#"every citation is an object with a path and the content_hash it was pinned to"#)
            }
            let hash: String
            switch fields["content_hash"] ?? fields["contentHash"] {
            case let .string(text)?: hash = text
            default:
                throw ToolArgumentError("\(path): content_hash must be the sha256:… value the citation carried")
            }
            guard MemorySource.isValidHash(hash) else {
                throw ToolArgumentError("\(path): content_hash must be the sha256:… value the citation carried")
            }
            var line: Int?
            switch fields["line"] {
            case let .int(number)?: line = number
            case let .double(number)? where number.rounded() == number && abs(number) < 1e9: line = Int(number)
            default: break
            }
            var symbol: String?
            if case let .string(text)? = fields["symbol"], !text.isEmpty { symbol = text }
            return Pinned(path: path, contentHash: hash, line: line, symbol: symbol)
        }
    }

    /// One citation a call gave back to be judged.
    private struct Pinned {
        var path: String
        var contentHash: String
        var line: Int?
        var symbol: String?
    }

    // MARK: - Helpers

    /// The declaration keywords, then the name, on one line.
    private static func declarationPattern(_ symbol: String) -> String {
        let keywords = declarationKeywords
            .sorted { $0.count > $1.count }
            .map { NSRegularExpression.escapedPattern(for: $0) }
            .joined(separator: "|")
        return "(?:^|[^A-Za-z0-9_])(?:\(keywords))[ \\t]+" + NSRegularExpression.escapedPattern(for: symbol) + "\\b"
    }

    /// Whether a file says, near its top, that it is generated.
    private static func isGenerated(_ text: String) -> Bool {
        let head = text.components(separatedBy: "\n").prefix(5).joined(separator: "\n").lowercased()
        return head.contains("do not edit") || head.contains("@generated") || head.contains("generated by")
    }

    /// The bytes of a regular file inside the root, opened without following
    /// a link; nil when it is not one, cannot be read, or is too large.
    ///
    /// Named `contents(ofFileAt:)` so `read(2)` is never shadowed by a method
    /// of this type inside itself.
    private static func contents(ofFileAt path: String) -> Data? {
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size >= 0, info.st_size <= maximumFileBytes
        else { return nil }
        var data = Data()
        var offset = 0
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let got = Darwin.read(descriptor, &buffer, buffer.count)
            if got < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if got == 0 { break }
            offset += got
            guard offset <= maximumFileBytes else { return nil }
            data.append(contentsOf: buffer[0 ..< got])
        }
        return data
    }
}
