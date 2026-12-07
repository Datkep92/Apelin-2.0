import Foundation

/// What the provider counted for a conversation's latest request, with the
/// room the model left: the figures the context ring draws and its sheet
/// lists.
///
/// Kept across runs. The next prompt is read against the same window, so the
/// ring has an honest figure to show from the last answer rather than a blank
/// that would read as zero, and the sheet still explains the run that just
/// ended. Only the next `usage` record replaces it.
struct ChatContextUsage: Equatable {
    /// The prompt the provider read, without the part its cache answered.
    var input: Int
    /// The part of that prompt the provider's cache answered.
    var cacheRead: Int
    /// What the provider wrote back for the request.
    var output: Int = 0
    /// The part of the prompt the provider wrote into its cache, when it said.
    var cacheWrite: Int = 0
    /// The prompt size the model answers within, when the agent said it.
    var contextWindow: Int?
    /// The share of that window at which the session compacts the
    /// conversation, when the agent said it.
    var compactThreshold: Double?
    /// Whether that window is a guess the ring marks with `~`: the reader
    /// typed it, or the model's own stand-in answered.
    var windowEstimated: Bool = false

    /// The prompt the provider read for the request, every part of it: the
    /// tokens the cache did not answer (`input`), the ones it answered
    /// (`cacheRead`) and the ones it was written (`cacheWrite`). The routes
    /// leave each cache part out of `input`, so the whole prompt is the three
    /// together — the figure that fills the ring.
    var prompt: Int { input + cacheRead + cacheWrite }

    /// How much of the model's window that prompt took up, 0 through 1; nil
    /// when the model named no window, because a size the app guessed would
    /// be a lie.
    var share: Double? {
        guard let contextWindow, contextWindow > 0, prompt > 0 else { return nil }
        return min(1, Double(prompt) / Double(contextWindow))
    }

    /// `share` as the whole percentage the ring prints, 0 through 100.
    var percent: Int? {
        guard let share else { return nil }
        return Int((share * 100).rounded())
    }

    /// Whether the agent's own name for the figure's source is a guess
    /// (`ModelContextWindow.Source.estimated`, by its wire name).
    static func isEstimate(_ source: String?) -> Bool {
        source == "declared" || source == "default"
    }
}
