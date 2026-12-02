import ApelinCore
import ApelinProtocol
import Foundation

/// What a finished turn of a conversation an agent opened says to the
/// session that opened it, and how many of those it takes in a row without
/// the user (`AgentParentResume`, the host's sender). Apart from the host so
/// the checks run without one (`Tests/SessionHost/AgentParentResumeChecks.swift`).
enum AgentParentResumeText {
    /// Turns of its children one opener is told about in a row, with nothing
    /// from the user in between.
    static let maximumInARow = 6
    /// The most of a child's last message the opener is given.
    static let maximumExcerpt = 600

    /// `completed` or `failed`; nil for a turn the reader stopped and for a
    /// payload the host did not write.
    static func reason(_ payload: JSONValue?) -> String? {
        guard let reason = payload?["reason"]?.stringValue else { return nil }
        return reason == "completed" || reason == "failed" ? reason : nil
    }

    /// What the opener reads: which conversation ended its turn, how, and the
    /// child's own last words.
    static func text(title: String?, reason: String, excerpt: String?) -> String {
        let name = title.map { "\u{201C}\($0)\u{201D}" } ?? "the one you were waiting on"
        let ending = reason == "failed" ? "ended its last turn with an error" : "finished its last turn"
        var text = "The conversation you opened, \(name), \(ending)."
        if let body = excerpt.flatMap(bounded) {
            text += "\n\n\(body)"
        }
        return text + "\n\nCarry on with the work you were waiting on it for."
    }

    /// The child's own words, plain and bounded: the text is the model's.
    static func bounded(_ excerpt: String) -> String? {
        let trimmed = excerpt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maximumExcerpt))
    }
}
