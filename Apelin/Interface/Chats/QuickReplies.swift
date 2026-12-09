import Foundation

/// The quick reply buttons a finished assistant message offers: the options in
/// a `[[replies: A, B]]` marker, the numbered choices a question lists
/// ("1. …", "1) …", "① …", "**1.** …"), or, when it only ends with "?", a few
/// defaults. A list in the middle of an explanation is not a question, so a
/// numbered run counts only when it closes the message and follows a line
/// that introduces it.
enum QuickReplies {
    /// Options the assistant lists itself, removed from the shown text.
    static let markerPattern = #"\[\[\s*replies:\s*(.+?)\s*\]\]"#
    static let defaultReplies = ["Có", "Không", "Tiếp tục", "Giải thích"]
    /// More than this many choices is a list, not a question: the buttons
    /// would fill the screen.
    static let limit = 6
    /// A number, then a full stop, a bracket, a colon or a comma, then the
    /// choice; or a circled numeral, plain (①…⑳) or filled (❶…➓). Markdown
    /// emphasis around the marker is allowed, since a model often bolds it.
    private static let optionPattern =
        "^(?:[*_\\s]*)(?:[0-9]{1,2}[.)、:、]|[\u{2460}-\u{2473}\u{2776}-\u{2793}])[*_\\s]+(\\S.*?)\\s*$"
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

    /// The last run of numbered lines, each with its marker taken off: what
    /// the message is asking the reader to pick between.
    static func numberedOptions(in text: String) -> [String] {
        var run: [String] = []
        var inRun = false
        var introduced = false
        /// The previous non-empty line, and whether a blank line came after
        /// it: a choice wrapped onto the next line is only a continuation
        /// when the two are not separated by a blank one.
        var previousLine = ""
        var blankBefore = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                blankBefore = true
                continue
            }
            if let captured = capture(optionExpression, in: line) {
                if !inRun {
                    inRun = true
                    introduced = introducesChoices(previousLine)
                }
                run.append(captured)
            } else if inRun, !blankBefore, isWrappedContinuation(line), !run.isEmpty {
                // A choice the assistant wrapped onto a second line.
                run[run.count - 1] += " " + line
            } else {
                // Ordinary text starts the message again, so what came
                // before it was not the closing question.
                run.removeAll()
                inRun = false
                introduced = false
            }
            previousLine = line
            blankBefore = false
        }
        return introduced ? run : []
    }

    /// Whether the line before a numbered run asks the reader to choose:
    /// it ends with a colon or a question mark, or there is no line at all,
    /// in which case the message is nothing but the choices.
    private static func introducesChoices(_ line: String) -> Bool {
        let bare = line.trimmingCharacters(in: CharacterSet(charactersIn: "*_~` \t"))
        return bare.isEmpty
            || bare.hasSuffix(":")
            || bare.hasSuffix("：")
            || bare.hasSuffix("?")
            || bare.hasSuffix("？")
    }

    /// A line that continues the choice above it rather than starting a new
    /// sentence: it begins with a lowercase letter or brackets, quotes, or
    /// punctuation. A new sentence begins with a capital in every language
    /// the app speaks, so "Cảm ơn." ends the run instead of joining it.
    private static func isWrappedContinuation(_ line: String) -> Bool {
        guard let first = line.first else { return false }
        if first.isLowercase { return true }
        return "([{<「“\"'‘-–—".contains(first)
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
