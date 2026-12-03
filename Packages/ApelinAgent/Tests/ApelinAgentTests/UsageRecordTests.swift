@testable import ApelinAgent
import Foundation
import Testing

/// The `usage` record: what the provider counted for the request it just
/// answered, and the room the run's model left.
@Suite("A usage record")
struct UsageRecordTests {
    private static func decode(_ json: String) throws -> AgentSessionEvent {
        try JSONDecoder().decode(AgentSessionEvent.self, from: Data(json.utf8))
    }

    /// A log line written before the footer needed the window has neither new
    /// field. It still reads, so a conversation reopened after an update keeps
    /// what the provider counted for it.
    @Test func aLogWrittenBeforeTheWindowStillReads() throws {
        let event = try Self.decode(#"{"usage":{"input":100,"output":5,"cacheRead":900,"cacheWrite":0}}"#)
        guard case let .usage(input, output, cacheRead, cacheWrite, contextWindow, compactThreshold, windowSource) = event
        else {
            Issue.record("a usage record read as \(event)")
            return
        }
        #expect(input == 100)
        #expect(output == 5)
        #expect(cacheRead == 900)
        #expect(cacheWrite == 0)
        #expect(contextWindow == nil, "a record with no window names none")
        #expect(compactThreshold == nil)
        #expect(windowSource == nil, "a record from before the source names none")
    }

    /// The window and the compaction share survive the log: the app reads the
    /// same figures the session compacted by.
    @Test func theWindowAndTheShareSurviveTheLog() throws {
        let written = AgentSessionEvent.usage(
            input: 58_000,
            output: 200,
            cacheRead: 142_000,
            cacheWrite: 1_000,
            contextWindow: 1_000_000,
            compactThreshold: AgentSession.autoCompactThreshold,
            windowSource: .learned,
        )
        let read = try JSONDecoder().decode(
            AgentSessionEvent.self,
            from: JSONEncoder().encode(written),
        )
        #expect(read == written)
        guard case let .usage(_, _, _, _, contextWindow, compactThreshold, windowSource) = read else {
            Issue.record("a usage record read as \(read)")
            return
        }
        #expect(contextWindow == 1_000_000)
        #expect(compactThreshold == AgentSession.autoCompactThreshold)
        #expect(windowSource == .learned, "a learned window stays learned")
    }

    /// The session builds its compaction with this share, and the record the
    /// app warns from carries it: one figure, not two that can drift apart.
    @Test func theSessionCompactsWhereItSaysItDoes() {
        #expect(AgentSession.autoCompactThreshold == 0.7)
    }

    /// A record that names no window is written without the field, exactly as
    /// the worker writes it (`AgentWorker`), so a reader of the log never sees
    /// a null it would have to special-case.
    @Test func aRecordWithoutAWindowWritesNeitherField() throws {
        let json = String(decoding: try JSONEncoder().encode(AgentSessionEvent.usage(
            input: 1, output: 2, cacheRead: 3, cacheWrite: 4,
        )), as: UTF8.self)
        #expect(!json.contains("contextWindow"))
        #expect(!json.contains("compactThreshold"))
        #expect(!json.contains("windowSource"))
    }
}
