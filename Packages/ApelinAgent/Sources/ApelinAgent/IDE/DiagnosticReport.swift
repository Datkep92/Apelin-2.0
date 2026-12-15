// FORK-PERSONALISATION: IDE C2b — chẩn đoán chỉ đúng tệp và dòng (owner, 2026-12-15)
import Foundation

/// Reads the problems a compiler or a check script printed into the same shape
/// the app already shows for a build, so a failing check can point at the file
/// and line to open. It only reads text the tool already wrote: nothing here
/// runs anything, and a line that names no place is left out rather than
/// guessed at.
enum DiagnosticReader {
    /// Every problem the output names, in the order it printed them and once
    /// each. A summary such as `error: Build failed` points at nothing to fix
    /// and is left out. A relative path is made absolute with `basePath` when
    /// one is given, since the tools Apelin runs print paths relative to the
    /// folder they ran in.
    static func read(_ output: String, basePath: String? = nil) -> [BuildDiagnostic] {
        var seen = Set<String>()
        var found: [BuildDiagnostic] = []
        for raw in output.split(whereSeparator: \.isNewline) {
            guard let diagnostic = readOne(String(raw), basePath: basePath) else { continue }
            let key = [
                diagnostic.file ?? "",
                diagnostic.line.map(String.init) ?? "",
                diagnostic.column.map(String.init) ?? "",
                diagnostic.severity.rawValue,
                diagnostic.message,
            ].joined(separator: "|")
            guard seen.insert(key).inserted else { continue }
            found.append(diagnostic)
        }
        return found
    }

    /// Reads one line, or nil when it is not a problem pointing at a place.
    static func readOne(_ line: String, basePath: String? = nil) -> BuildDiagnostic? {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard let marker = severityMarker(in: text) else { return nil }
        let head = String(text[..<marker.start]).trimmingCharacters(in: .whitespaces)
        let message = String(text[marker.end...]).trimmingCharacters(in: .whitespaces)
        guard !message.isEmpty else { return nil }

        // The numbers sit at the end of the head: `path:12:34` or `path:12`.
        var parts = head.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        var numbers: [Int] = []
        while let last = parts.last, let number = Int(last), numbers.count < 2, parts.count > 1 {
            numbers.insert(number, at: 0)
            parts.removeLast()
        }
        guard let lineNumber = numbers.first, lineNumber > 0 else { return nil }
        var file = parts.joined(separator: ":").trimmingCharacters(in: .whitespaces)
        guard !file.isEmpty else { return nil }

        if !file.hasPrefix("/"), let basePath, !basePath.isEmpty {
            file = (basePath as NSString).appendingPathComponent(file)
        }

        return BuildDiagnostic(
            severity: marker.severity,
            file: file,
            line: lineNumber,
            column: numbers.count > 1 ? numbers[1] : nil,
            message: message,
        )
    }

    /// Where the severity word begins in a line, and where the message after it
    /// begins. The earliest marker wins, so a message that itself says
    /// `error:` does not move the place it is read from.
    private static func severityMarker(
        in text: String,
    ) -> (start: String.Index, end: String.Index, severity: BuildDiagnostic.Severity)? {
        var best: (start: String.Index, end: String.Index, severity: BuildDiagnostic.Severity)?
        let words: [(String, BuildDiagnostic.Severity)] = [
            ("error", .error), ("warning", .warning), ("note", .note),
        ]
        for (word, severity) in words {
            for prefix in [": \(word): ", "\(word): "] {
                guard let range = text.range(of: prefix) else { continue }
                // A word at the start of a line carries no place of its own; a
                // marker inside a path or a message must not be taken.
                if !prefix.hasPrefix(":"), range.lowerBound != text.startIndex { continue }
                if let current = best, current.start <= range.lowerBound { continue }
                best = (start: range.lowerBound, end: range.upperBound, severity: severity)
            }
        }
        return best
    }
}
