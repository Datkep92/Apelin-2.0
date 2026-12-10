// FORK-PERSONALISATION: trợ lý phụ đọc hộ apelin_explore (owner, 2026-12-10)
@testable import ApelinAgent
import enum ApelinProtocol.AgentToolName
import Foundation
import KWWKAI
import Testing

/// `apelin_explore`: a read-only helper that runs in its own small context and
/// answers one short block. These check what the catalog and the gate say
/// about it, that the helper is offered only read tools, and that its answer
/// is bounded — not the nested model loop itself, which only the host runs.
@Suite("apelin_explore")
struct ExploreToolTests {
    /// A runner over a temporary project, as the conversation tests build one.
    private static func offered(_ home: TemporaryHome, project: ProjectIdentity) throws -> [String] {
        try ToolRunner(
            sessionID: UUID().uuidString,
            project: project,
            root: ScopedRoot(home.projectURL),
            policy: ApprovalPolicy(mode: .confirm),
            backend: MockBackend(),
            digests: MockDigestLedger(),
            gate: ApprovalGate { _ in },
        ).agentTools(mcp: []).map(\.name)
    }

    @Test
    func `it is a read tool, let through with no card, in every chat`() throws {
        #expect(AgentToolName.explore.rawValue == "apelin_explore")
        #expect(AgentToolName.explore.risk == .readOnly)
        #expect(!AgentToolName.explore.isSensitiveRead)
        #expect(AgentToolName.explore.changesNothing)
        #expect(!AgentToolName.explore.summary.isEmpty)

        let home = try TemporaryHome()
        defer { home.remove() }
        let root = try ScopedRoot(home.projectURL)
        let policy = ApprovalPolicy(mode: .confirm)
        #expect(
            policy.evaluate(InvocationFacts(tool: .local(.explore)), root: root) == .allow(.preset("apelin_explore")),
            "a read tool runs under the reading preset, with no approval card",
        )
        #expect(ApprovalPresets.default.readTools.contains(.explore))

        #expect(try Self.offered(home, project: home.project).contains("apelin_explore"))
        let id = UUID().uuidString
        let general = try ProjectIdentity(id: "temporary:" + id, name: ProjectName(id))
        #expect(try Self.offered(home, project: general).contains("apelin_explore"))
    }

    @Test
    func `the helper is offered only read tools, never a shell`() {
        let names = SubAgent.allowedToolNames
        for expected in [AgentToolName.fileRead, .fileList, .fileGrep, .fileFind] {
            #expect(names.contains(expected), "\(expected.rawValue)")
        }
        #expect(!names.contains(.shellRun))
        #expect(!names.contains(.codeRun))
        #expect(!names.contains(.fileWrite))
        #expect(!names.contains(.fileEdit))
        #expect(!names.contains(.fileCreate))
        for name in names {
            #expect(name.risk == .readOnly, "\(name.rawValue)")
            #expect(name.changesNothing, "\(name.rawValue)")
        }
    }

    @Test
    func `an answer over the cap is cut and says so`() {
        let small = SubAgent.result(summary: "Found the hook.", evidence: ["Sources/Tweak.m:12 — MSHookMessageEx"])
        #expect(!small.truncated)
        #expect(small.text.contains("Found the hook."))

        let big = SubAgent.result(
            summary: String(repeating: "x", count: 40000),
            evidence: (1...80).map { "Sources/File\($0).swift:\($0) — a long line of evidence here" },
        )
        #expect(big.truncated)
        #expect(big.text.contains("truncated"))
        #expect(big.text.utf8.count <= SubAgent.maximumResultBytes)
    }

    @Test
    func `the answer is split into a summary and evidence lines`() {
        let (summary, evidence) = SubAgent.parse("""
        SUMMARY: It hooks SpringBoard at launch.
        EVIDENCE:
        - Sources/Tweak.m:10 — MSHookMessageEx on SpringBoard
        - Info.plist:3 — the tweak's filter
        """)
        #expect(summary == "It hooks SpringBoard at launch.")
        #expect(evidence == [
            "Sources/Tweak.m:10 — MSHookMessageEx on SpringBoard",
            "Info.plist:3 — the tweak's filter",
        ])
    }
}
