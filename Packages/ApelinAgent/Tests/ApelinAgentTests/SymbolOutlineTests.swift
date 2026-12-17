@testable import ApelinAgent
import Foundation
import Testing

@Suite("Symbol outline")
struct SymbolOutlineTests {
    @Test
    func `Swift declarations are listed with their lines and locals are not`() {
        let source = """
        struct Pane {
            var title = ""

            func open() {
                let local = 1
            }
        }
        """
        let symbols = SymbolOutline.symbols(in: Data(source.utf8), path: "Pane.swift")
        #expect(symbols.map(\.name) == ["Pane", "title", "open"])
        #expect(symbols.first?.line == 1)
        #expect(symbols.first?.endLine == 7)
    }

    @Test
    func `C functions are named through their declarator`() {
        let source = "static char *name_of(int x) {\n    return 0;\n}\n"
        let symbols = SymbolOutline.symbols(in: Data(source.utf8), path: "a.c")
        #expect(symbols.map(\.name) == ["name_of"])
        #expect(symbols.first?.endLine == 3)
    }

    @Test
    func `grep shows the lines around a match once`() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.write("a.txt", "one\ntwo\nhit\nhit\nfive\nsix\n")
        let files = try ProjectFileTools(root: ScopedRoot(home.projectURL))
        #expect(try files.grep(["pattern": "hit", "context": 1]) == "a.txt-2- two\na.txt:3: hit\na.txt:4: hit\na.txt-5- five")
    }
}
