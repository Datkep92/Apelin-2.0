import Foundation

// FORK-PERSONALISATION: liên kết giữa các phiên trong tin nhắn (owner, 2026-12-10)
/// The conversations a message's own words point at.
///
/// A message that quotes another conversation's id — `apelin://conversation/<id>`
/// or the bare id — has that id made into a markdown link, so the reader taps
/// the id the message names and lands in that conversation, just as a project
/// link the agent writes opens its project. The link keeps the words that were
/// already there as its text, so the message reads and measures exactly as it
/// did and a running transcript does not reflow when an id completes.
///
/// A reference the app cannot answer for is left as plain words
/// (`conversation` returns nil), so a build log's hash is never offered as a
/// conversation. A reference already inside a markdown link, an inline code
/// span or a fenced code block is left untouched: those are quoted, not
/// offered.
enum SessionReference {
    /// `text` with every bare conversation reference linked. `conversation`
    /// answers the URL that opens the conversation an id names, or nil when
    /// the app knows no such conversation.
    static func linked(_ text: String, conversation: (String) -> URL?) -> String {
        guard !text.isEmpty else { return text }
        let ns = text as NSString
        let hasScheme = ns.range(of: schemePrefix).location != NSNotFound
        let hasUUID = ns.range(of: uuidPattern, options: .regularExpression).location != NSNotFound
        guard hasScheme || hasUUID else { return text }

        let protected = protectedRanges(of: ns)
        var edits: [(range: NSRange, text: String)] = []
        var claimed: [NSRange] = []

        // `apelin://conversation/<id>`, unless it is already a link's target.
        for result in matches(schemePattern, in: ns) {
            let range = result.range
            guard !overlaps(range, protected) else { continue }
            let id = ns.substring(with: result.range(at: 1))
            guard let url = conversation(id) else { continue }
            let shown = ns.substring(with: range)
            edits.append((range, "[\(shown)](\(url.absoluteString))"))
            claimed.append(range)
        }

        // A bare id the app knows, not already taken by the form above.
        for result in matches(uuidPattern, in: ns) {
            let range = result.range
            guard !overlaps(range, protected), !overlaps(range, claimed) else { continue }
            let id = ns.substring(with: range)
            guard let url = conversation(id) else { continue }
            edits.append((range, "[\(id)](\(url.absoluteString))"))
        }

        guard !edits.isEmpty else { return text }
        let result = NSMutableString(string: text)
        // From the end, so an earlier range's location still lands right.
        for edit in edits.sorted(by: { $0.range.location > $1.range.location }) {
            result.replaceCharacters(in: edit.range, with: edit.text)
        }
        return result as String
    }

    /// The words that make a reference: the scheme `apelin://conversation/`
    /// and the shape of every id the app uses (a UUID, in either case).
    static let schemePrefix = "apelin://conversation/"
    private static let schemePattern = "apelin://conversation/([A-Za-z0-9-]+)"
    private static let uuidPattern =
        "(?<![0-9A-Fa-f-])[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}(?![0-9A-Fa-f-])"

    // MARK: - Where a reference must not be linked

    /// The stretches of `ns` already spoken for: a fenced code block, an
    /// inline code span and a markdown link's target. A reference inside one
    /// is quoted by the text, not offered to the reader.
    private static func protectedRanges(of ns: NSString) -> [NSRange] {
        var ranges = fencedRanges(of: ns)
        ranges.append(contentsOf: inlineCodeRanges(of: ns, excluding: ranges))
        ranges.append(contentsOf: linkTargetRanges(of: ns))
        return ranges
    }

    /// ``` … ``` and ~~~ … ~~~, the block and its closing line.
    private static func fencedRanges(of ns: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var start: Int?
        var offset = 0
        while offset < ns.length {
            let line = ns.lineRange(for: NSRange(location: offset, length: 0))
            let body = ns.substring(with: line).trimmingCharacters(in: .whitespaces)
            if body.hasPrefix("```") || body.hasPrefix("~~~") {
                if let open = start {
                    ranges.append(NSRange(location: open, length: NSMaxRange(line) - open))
                    start = nil
                } else {
                    start = line.location
                }
            }
            offset = NSMaxRange(line)
        }
        if let open = start {
            ranges.append(NSRange(location: open, length: ns.length - open))
        }
        return ranges
    }

    /// A backtick run and its matching one, for the spans outside `fenced`.
    private static func inlineCodeRanges(of ns: NSString, excluding fenced: [NSRange]) -> [NSRange] {
        var ranges: [NSRange] = []
        var open: NSRange?
        var index = 0
        while index < ns.length {
            guard ns.character(at: index) == 0x60 else {
                index += 1
                continue
            }
            var end = index
            while end < ns.length, ns.character(at: end) == 0x60 { end += 1 }
            let run = NSRange(location: index, length: end - index)
            index = end
            guard !overlaps(run, fenced) else { continue }
            if let opening = open {
                ranges.append(NSRange(location: opening.location, length: NSMaxRange(run) - opening.location))
                open = nil
            } else {
                open = run
            }
        }
        return ranges
    }

    /// The `(…)` of a markdown link or image, `](` onward.
    private static func linkTargetRanges(of ns: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var search = NSRange(location: 0, length: ns.length)
        while search.length > 0 {
            let open = ns.range(of: "](", options: [], range: search)
            guard open.location != NSNotFound else { break }
            let paren = NSMaxRange(open) - 1
            let close = ns.range(of: ")", options: [], range: NSRange(location: paren, length: ns.length - paren))
            guard close.location != NSNotFound else { break }
            ranges.append(NSRange(location: paren, length: NSMaxRange(close) - paren))
            let next = NSMaxRange(close)
            search = NSRange(location: next, length: ns.length - next)
        }
        return ranges
    }

    // MARK: - Helpers

    private static func matches(_ pattern: String, in ns: NSString) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: ns as String, range: NSRange(location: 0, length: ns.length))
    }

    private static func overlaps(_ range: NSRange, _ ranges: [NSRange]) -> Bool {
        ranges.contains { NSIntersectionRange($0, range).length > 0 }
    }
}
