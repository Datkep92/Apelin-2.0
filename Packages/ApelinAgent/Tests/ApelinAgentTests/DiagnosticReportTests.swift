// FORK-PERSONALISATION: IDE C2b — bài kiểm đọc chẩn đoán (owner, 2026-12-15)
@testable import ApelinAgent
import Testing

@Suite("Diagnostic report")
struct DiagnosticReportTests {
    @Test
    func `a swift error is read with its file, line and column`() {
        let found = DiagnosticReader.read("Sources/Foo.swift:12:34: error: cannot find 'x' in scope")
        #expect(found.count == 1)
        #expect(found.first?.file == "Sources/Foo.swift")
        #expect(found.first?.line == 12)
        #expect(found.first?.column == 34)
        #expect(found.first?.severity == .error)
        #expect(found.first?.message == "cannot find 'x' in scope")
    }

    @Test
    func `a problem without a column still points at its line`() {
        let found = DiagnosticReader.read("Sources/Foo.swift:7: warning: unused variable")
        #expect(found.first?.line == 7)
        #expect(found.first?.column == nil)
        #expect(found.first?.severity == .warning)
    }

    @Test
    func `a summary line that names no place is left out`() {
        #expect(DiagnosticReader.read("error: Build failed").isEmpty)
        #expect(DiagnosticReader.read("error: a harness step above failed").isEmpty)
    }

    @Test
    func `a path with spaces in it stays whole`() {
        let found = DiagnosticReader.read("Projects/Apelin ung dung/Foo.swift:3:9: error: boom")
        #expect(found.first?.file == "Projects/Apelin ung dung/Foo.swift")
        #expect(found.first?.line == 3)
        #expect(found.first?.column == 9)
    }

    @Test
    func `a relative path is made absolute with the base path`() {
        let found = DiagnosticReader.read(
            "Sources/Foo.swift:1:2: error: boom",
            basePath: "/Users/x/project",
        )
        #expect(found.first?.file == "/Users/x/project/Sources/Foo.swift")
    }

    @Test
    func `an absolute path is kept as it is`() {
        let found = DiagnosticReader.read(
            "/Users/x/project/Sources/Foo.swift:1:2: error: boom",
            basePath: "/elsewhere",
        )
        #expect(found.first?.file == "/Users/x/project/Sources/Foo.swift")
    }

    @Test
    func `the same problem printed twice is read once`() {
        let line = "Sources/Foo.swift:1:2: error: boom"
        #expect(DiagnosticReader.read("\(line)\n\(line)").count == 1)
    }

    @Test
    func `several problems keep the order the tool printed them`() {
        let output = """
        Sources/A.swift:2:3: error: first
        Sources/B.swift:9:1: warning: second
        """
        let found = DiagnosticReader.read(output)
        #expect(found.map(\.message) == ["first", "second"])
    }

    @Test
    func `a message that itself says error does not move the place it is read from`() {
        let found = DiagnosticReader.read("Sources/Foo.swift:5:6: error: expected ': error: ' here")
        #expect(found.first?.line == 5)
        #expect(found.first?.column == 6)
        #expect(found.first?.message == "expected ': error: ' here")
    }

    @Test
    func `an empty output has no problems`() {
        #expect(DiagnosticReader.read("").isEmpty)
        #expect(DiagnosticReader.read("\n\n").isEmpty)
    }
}
