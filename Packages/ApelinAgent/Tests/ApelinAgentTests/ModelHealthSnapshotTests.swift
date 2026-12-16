// FORK-PERSONALISATION: IDE C5c — bài kiểm đọc sức khoẻ model dùng chung (owner, 2026-12-16)
@testable import ApelinAgent
import Foundation
import Testing

@Suite("Model health snapshot")
struct ModelHealthSnapshotTests {
    private func file(_ json: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("health-\(UUID().uuidString).json")
        try Data(json.utf8).write(to: url)
        return url
    }

    @Test
    func `a healthy model and a failing one become candidates in a stable order`() throws {
        let json = """
        {"updated":"2026-12-16T00:00:00Z","models":{
          "openai|p1|gpt": {"state":"healthy","failures":0},
          "deepseek|p2|chat": {"state":"unhealthy","failures":3}}}
        """
        let candidates = ModelHealthSnapshot.candidates(at: try file(json))
        #expect(candidates.map(\.name) == ["deepseek|p2|chat", "openai|p1|gpt"])
        let failing = candidates.first { $0.name == "deepseek|p2|chat" }
        #expect(failing?.consecutiveFailures == 3)
        #expect(failing?.answeredMostRecently == false)
        let healthy = candidates.first { $0.name == "openai|p1|gpt" }
        #expect(healthy?.answeredMostRecently == true)
    }

    @Test
    func `the choice rule then rules out the model that keeps failing`() throws {
        let json = """
        {"models":{
          "a": {"state":"unhealthy","failures":2},
          "b": {"state":"healthy","failures":0}}}
        """
        let choice = ModelChoice.choose(ModelHealthSnapshot.candidates(at: try file(json)))
        #expect(choice == .chosen(name: "b", reason: .neverFailed))
    }

    @Test
    func `no snapshot at all is no evidence, not a guess`() {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("no-such-health-\(UUID().uuidString).json")
        #expect(ModelHealthSnapshot.candidates(at: missing).isEmpty)
        #expect(ModelChoice.choose(ModelHealthSnapshot.candidates(at: missing))
            == .notChosen(refusal: .emptyList, reason: .noCandidates))
    }

    @Test
    func `a state this build does not know is not treated as healthy`() throws {
        let json = #"{"models":{"x":{"state":"half-broken","failures":1}}}"#
        let candidates = ModelHealthSnapshot.candidates(at: try file(json))
        #expect(candidates.first?.answeredMostRecently == false)
        #expect(candidates.first?.consecutiveFailures == 1)
    }

    @Test
    func `a model the snapshot does not count failures for starts at none`() throws {
        let json = #"{"models":{"y":{"state":"healthy"}}}"#
        #expect(ModelHealthSnapshot.candidates(at: try file(json)).first?.consecutiveFailures == 0)
    }

    @Test
    func `every reason and refusal has something to say`() {
        let reasons: [ModelChoiceReason] = [
            .noCandidates, .failuresAtOrAboveThreshold, .neverFailed, .bestAmongEligible,
        ]
        #expect(reasons.allSatisfy { !ModelHealthSnapshot.word($0).isEmpty })
        #expect(!ModelHealthSnapshot.word(ModelChoiceRefusal.emptyList).isEmpty)
        #expect(!ModelHealthSnapshot.word(ModelChoiceRefusal.allEliminated).isEmpty)
    }
}
