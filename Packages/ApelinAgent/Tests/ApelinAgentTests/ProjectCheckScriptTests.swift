// FORK-PERSONALISATION: IDE C4h — ca kiểm cho việc chạy lệnh kiểm của dự án (owner, 2026-12-16)
@testable import ApelinAgent
import Foundation
import Testing

/// Reading the declaration, reading what the check printed, and refusing to
/// call a broken run a clean project.
@Suite("Project check script")
struct ProjectCheckScriptTests {
    @Test
    func `a project that declares a check is read, one that does not is not`() throws {
        let declared = ProjectCheckScript.Declaration.read(
            fromProjectDescription: Data(
                #"{"displayName":"Kill","check":{"script":"Scripts/c2b-check.py","interpreter":"python3","arguments":["Fixtures"]}}"#.utf8,
            ),
        )
        #expect(declared?.script == "Scripts/c2b-check.py")
        #expect(declared?.interpreter == "python3")
        #expect(declared?.arguments == ["Fixtures"])
        #expect(declared?.argv == ["python3", "Scripts/c2b-check.py", "Fixtures"])

        let none = ProjectCheckScript.Declaration.read(
            fromProjectDescription: Data(#"{"displayName":"Kill"}"#.utf8),
        )
        #expect(none == nil)
        // A check that names no script names nothing to run.
        let blank = ProjectCheckScript.Declaration.read(
            fromProjectDescription: Data(#"{"check":{"interpreter":"python3"}}"#.utf8),
        )
        #expect(blank == nil)
        #expect(ProjectCheckScript.Declaration.read(fromProjectDescription: Data("nope".utf8)) == nil)
    }

    @Test
    func `the counts are per file, and one file can have several errors`() {
        let output = #"{"errors":[{"path":"A.swift","line":1,"column":2,"message":"x"},{"path":"A.swift","line":9,"column":1,"message":"y"},{"path":"B.swift","line":3,"column":1,"message":"z"}]}"#
        let counts = ProjectCheckScript.errorCounts(fromOutput: output)
        #expect(counts?["A.swift"] == 2)
        #expect(counts?["B.swift"] == 1)
        #expect(counts?.count == 2)
        // A clean project is an empty list, which is a real answer.
        #expect(ProjectCheckScript.errorCounts(fromOutput: #"{"errors":[]}"#)?.isEmpty == true)
    }

    @Test
    func `output that is not the check's JSON is refused, not read as clean`() {
        #expect(ProjectCheckScript.errorCounts(fromOutput: "") == nil)
        #expect(ProjectCheckScript.errorCounts(fromOutput: "all good") == nil)
        #expect(ProjectCheckScript.errorCounts(fromOutput: #"{"errors":"none"}"#) == nil)
    }

    @Test
    func `a run that ended badly is never a clean project`() {
        let declaration = ProjectCheckScript.Declaration(interpreter: "python3", script: "check.py", arguments: [])
        let failed = ProjectCheckScript.run(declaration, root: "/tmp") { _, _ in
            (status: 2, output: #"{"errors":[]}"#)
        }
        #expect(failed.counts == nil)
        #expect(failed.failure?.contains("2") == true)

        let unreadable = ProjectCheckScript.run(declaration, root: "/tmp") { _, _ in
            (status: 0, output: "boom")
        }
        #expect(unreadable.counts == nil)
        #expect(unreadable.failure != nil)

        let clean = ProjectCheckScript.run(declaration, root: "/tmp") { _, _ in
            (status: 0, output: #"{"errors":[]}"#)
        }
        #expect(clean.counts?.isEmpty == true)
        #expect(clean.failure == nil)
    }

    @Test
    func `the command and the folder reach the runner as they were declared`() {
        let declaration = ProjectCheckScript.Declaration(
            interpreter: "sh",
            script: "apelin/build.sh",
            arguments: ["tweak"],
        )
        var command: [String] = []
        var folder = ""
        _ = ProjectCheckScript.run(declaration, root: "/var/mobile/Projects/Kill") { argv, root in
            command = argv
            folder = root
            return (status: 0, output: #"{"errors":[]}"#)
        }
        #expect(command == ["sh", "apelin/build.sh", "tweak"])
        #expect(folder == "/var/mobile/Projects/Kill")
    }
}
