// FORK-PERSONALISATION: IDE C6f — loi nhac ngan gon ve viec nen (owner, 2026-12-15)
import Foundation

/// Turns one durable background-job record into a short Vietnamese sentence
/// for the user, or nil when the job needs no mention. Pure: reads no disk,
/// makes no network call and never looks at a clock.
enum BackgroundJobNotice {
    /// One below 120, so every notice is strictly shorter than 120 characters.
    private static let limit = 119

    /// The notice for this job, or nil when it is running, queued or done.
    static func message(for record: BackgroundJobRecord) -> String? {
        switch record.status {
        case .stopped:
            return "Một việc nền đã dừng khi khởi động lại; không phải lỗi."
        case .failed:
            let headline = "Một việc nền thất bại"
            guard let reason = safeReason(record.failureReason) else {
                return headline + "."
            }
            return fit(headline + ": " + reason)
        case .queued, .running, .done:
            return nil
        }
    }

    /// The notices for a list of records, in their order, the ones that need no
    /// mention left out.
    static func notices(for records: [BackgroundJobRecord]) -> [String] {
        records.compactMap { message(for: $0) }
    }

    /// The same message under the type's own noun, for callers that read that
    /// way. Both names are pure and give identical text.
    static func notice(for record: BackgroundJobRecord) -> String? {
        message(for: record)
    }

    private static func safeReason(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var text = raw
        for redaction in redactions {
            text = replace(redaction.pattern, with: redaction.template, in: text)
        }
        let clean = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return clean.isEmpty ? nil : clean
    }

    /// Locations, URLs, named secrets and opaque keys are taken out before a
    /// reason is shown: a notice must never leak a path or a credential.
    private static let redactions: [(pattern: String, template: String)] = [
        ("(?i)\\b[A-Za-z][A-Za-z0-9+.-]*://[^\\s]+", "[đã ẩn]"),
        ("(?i)\\b[A-Za-z]:[\\\\/](?:[^\\s\\\\/]+[\\\\/]?)+", "[đã ẩn]"),
        ("(?:/[A-Za-z0-9._~%@:+\\-]+)+/?", "[đã ẩn]"),
        ("(?i)\\b(token|secret|password|passwd|pwd|authorization|api[_-]?key|access[_-]?token|refresh[_-]?token|session|cookie|credential|private[_-]?key|signature|mật khẩu|mã thông báo|mã bí mật|khóa bí mật|chìa khóa)\\s*[:=]\\s*[^\\s,;]+", "$1: [đã ẩn]"),
        ("(?i)\\bbearer\\s+[^\\s]+", "Bearer [đã ẩn]"),
        ("(?i)\\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\\b", "[đã ẩn]"),
        ("\\b[A-Fa-f0-9]{16,}\\b", "[đã ẩn]"),
        ("\\b[A-Za-z0-9+/=_-]{24,}\\b", "[đã ẩn]"),
    ]

    private static func replace(_ pattern: String, with template: String, in text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        return regex.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: template,
        )
    }

    private static func fit(_ text: String) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)) + "…"
    }
}
