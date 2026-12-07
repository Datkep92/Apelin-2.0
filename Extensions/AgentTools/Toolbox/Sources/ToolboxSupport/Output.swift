import Foundation
import CryptoKit

public enum Formats {
    /// `1.2 MB`, `412 bytes` — a size a person reads without counting digits.
    public static func bytes(_ count: Int) -> String {
        let units = ["bytes", "KB", "MB", "GB", "TB"]
        var value = Double(count)
        var unit = 0
        while value >= 1024, unit < units.count - 1 {
            value /= 1024
            unit += 1
        }
        if unit == 0 {
            return "\(count) bytes"
        }
        return String(format: value >= 10 ? "%.0f %@" : "%.1f %@", value, units[unit])
    }

    /// A SHA-256 over a file, read in chunks: a package can be larger than
    /// what this process would like to hold at once.
    public static func sha256(ofFile path: String) throws -> String {
        guard let handle = FileHandle(forReadingAtPath: path) else {
            throw PathsError.unresolvable(path, "cannot be opened for reading")
        }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The one-line difference between two files of the same kind, or nil.
    public static func sameBytes(_ first: String, _ second: String) throws -> Bool {
        let left = try Data(contentsOf: URL(fileURLWithPath: first))
        let right = try Data(contentsOf: URL(fileURLWithPath: second))
        return left == right
    }

    /// Every line of a text, without its end-of-line, for tools that work line
    /// by line.
    public static func lines(of text: String) -> [String] {
        text.split(whereSeparator: { $0 == "\n" || $0 == "\r\n" }).map(String.init)
    }

    /// A string only when it is really text: a binary that starts with a NUL
    /// is not, and printing it would waste the frame.
    public static func looksLikeText(_ data: Data) -> Bool {
        guard !data.isEmpty else { return false }
        var printable = 0
        for byte in data.prefix(4096) {
            if byte == 0 { return false }
            if byte == 0x09 || byte == 0x0A || byte == 0x0D || (0x20 ... 0x7E).contains(byte) || byte >= 0x80 {
                printable += 1
            }
        }
        return printable > 0
    }
}

public enum Output {
    /// The longest text a result should carry. The wire allows a megabyte a
    /// frame; staying well under it leaves room for the frame around the text
    /// and keeps a model's context from filling with one answer.
    public static let maximumCharacters = 240_000

    /// Cut a long listing at a line boundary and say what was left out, so a
    /// truncated answer is never mistaken for a complete one.
    public static func clamp(_ text: String, characters: Int = maximumCharacters) -> String {
        guard text.count > characters else { return text }
        let head = String(text.prefix(characters))
        let kept = head.split(separator: "\n", omittingEmptySubsequences: false).dropLast().joined(separator: "\n")
        return kept + "\n… the listing was cut after \(kept.count) of \(text.count) characters"
    }

    public static func joined(_ parts: [String]) -> String {
        clamp(parts.filter { !$0.isEmpty }.joined(separator: "\n"))
    }

    /// Columns lined up, so a listing reads as a table.
    public static func table(_ rows: [[String]], headers: [String]? = nil) -> String {
        var all = rows
        if let headers { all.insert(headers, at: 0) }
        guard !all.isEmpty else { return "" }
        var widths: [Int] = []
        for row in all {
            for (index, cell) in row.enumerated() {
                let width = cell.count
                if index < widths.count {
                    widths[index] = max(widths[index], width)
                } else {
                    widths.append(width)
                }
            }
        }
        return all.map { row in
            row.enumerated().map { index, cell in
                index == row.count - 1 ? cell : cell.padding(toLength: widths[index], withPad: " ", startingAt: 0)
            }.joined(separator: "  ").trimmingCharacters(in: .whitespaces)
        }.joined(separator: "\n")
    }
}
