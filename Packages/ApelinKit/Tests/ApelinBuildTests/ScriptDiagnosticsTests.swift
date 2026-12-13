import ApelinBuild
import ApelinProtocol
import Foundation
import XCTest

/// C2b-1b: a workspace's check script prints `{"errors":[…]}`; its located
/// errors become diagnostics with a file, a line and the content hash of the
/// file they name, so the editor can open the one a reader taps.
final class ScriptDiagnosticsTests: XCTestCase {
    func testParsesLocatedErrorsWithRevision() throws {
        let scratch = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let sources = scratch.appendingPathComponent("Sources", isDirectory: true)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        try "let x = 1\n".write(to: sources.appendingPathComponent("a.swift"), atomically: true, encoding: .utf8)

        let json = #"{"errors":[{"path":"\#(sources.path)/a.swift","line":2,"column":5,"message":"boom"},{"path":"","line":0,"column":0,"message":"nowhere"}]}"#
        let diagnostics = ScriptDiagnostics.parse(json, projectRoot: scratch.path)

        XCTAssertEqual(diagnostics.count, 2)
        // A path under the project comes back relative to it, with its hash.
        XCTAssertEqual(diagnostics[0].file, "Sources/a.swift")
        XCTAssertEqual(diagnostics[0].line, 2)
        XCTAssertEqual(diagnostics[0].column, 5)
        XCTAssertEqual(diagnostics[0].severity, .error)
        XCTAssertNotNil(diagnostics[0].revision)
        XCTAssertEqual(diagnostics[0].revision?.hasPrefix("sha256:"), true)
        // A line the script did not know is not line 0.
        XCTAssertNil(diagnostics[1].line)
    }

    func testIgnoresOutputThatIsNotTheShape() {
        XCTAssertTrue(ScriptDiagnostics.parse("no json here", projectRoot: "/p").isEmpty)
        XCTAssertTrue(ScriptDiagnostics.parse(#"{"mode":"swiftc"}"#, projectRoot: "/p").isEmpty)
        XCTAssertTrue(ScriptDiagnostics.parse(#"{"errors":[]}"#, projectRoot: "/p").isEmpty)
    }
}
