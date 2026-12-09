import Foundation

/// The quick reply buttons a finished assistant message offers: the options in
/// a `[[replies: A, B]]` marker, the numbered choices a question lists
/// ("1. …", "2) …", "① …"), or, when it only ends with "?", a few defaults.
enum QuickReplies {
    /// Options the assistant lists itself, removed from the shown text.
    static let markerPattern = #"\[\[\s*replies:\s*(.+?)\s*\]\]"#
    static let defaultReplies = ["Có", "Không", "Tiếp tục", "Giải thích"]
    /// More than this many choices is a list, not a question: the buttons
    /// would fill the screen.
    static let limit = 6
    /// A number, then a full stop, a bracket, a colon or a comma; a keycap
    /// digit; or one of the circled numerals ①…⑳.
    private static let optionPattern = #"^\s*(?:[0-9]{1,2}\s*[.)、:]\s*|[0-9]\u{FE0F}?\u{20E3}\s*|[\u{2460}-\u{2473}]\s*)(\S.*?)\s*$"#
    private static let optionExpression = try? NSRegularExpression(pattern: optionPattern)

    /// The message to show and the replies to offer for it.
    static func parse(_ text: String) -> (text: String, replies: [String]) {
        if let range = text.range(of: markerPattern, options: .regularExpression) {
            let inner = String(text[range])
                .replacingOccurrences(of: #"\[\[\s*replies:\s*"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\s*\]\]"#, with: "", options: .regularExpression)
            let replies = inner
                .split(whereSeparator: { $0 == "," || $0 == "|" || $0 == ";" || $0 == "\n" })
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if !replies.isEmpty {
                let shown = text.replacingCharacters(in: range, with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return (shown, Array(replies.prefix(limit)))
            }
        }
        let numbered = numberedOptions(in: text)
        if numbered.count >= 2 {
            return (text, Array(numbered.prefix(limit)))
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("?") || trimmed.hasSuffix("？") {
            return (text, defaultReplies)
        }
        return (text, [])
    }

    /// The last run of consecutively numbered lines, each with its marker
    /// taken off: what the message is asking the reader to pick between.
    static func numberedOptions(in text: String) -> [String] {
        var run: [String] = []
        for line in text.components(separatedBy: .newlines) {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if let captured = capture(optionExpression, in: line) {
                run.append(captured)
            } else {
                // Text that is not an option after one starts the message
                // again, so the run before it is not the question.
                run.removeAll()
            }
        }
        return run
    }

    private static func capture(_ expression: NSRegularExpression?, in line: String) -> String? {
        guard let expression else { return nil }
        let range = NSRange(line.startIndex..., in: line)
        guard let match = expression.firstMatch(in: line, options: [], range: range),
              match.numberOfRanges > 1,
              let captured = Range(match.range(at: 1), in: line) else { return nil }
        let text = String(line[captured]).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }
}
