@testable import ApelinBuild
import Foundation
import Testing

@Suite("Object cache and compile width")
struct ObjectCacheTests {
    @Test
    func `a dependency list is read with its continuations and escaped spaces`() {
        let listing = "/tmp/a.o: Sources/a.m \\\n  Sources/a.h /x/My\\ Headers/b.h\n"
        #expect(ObjectCache.dependencies(listing) == ["Sources/a.m", "Sources/a.h", "/x/My Headers/b.h"])
    }

    @Test
    func `an object comes back only while what it read is unchanged`() throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        func write(_ name: String, _ text: String) throws -> String {
            let path = scratch.appendingPathComponent(name).path
            try text.write(toFile: path, atomically: true, encoding: .utf8)
            return path
        }
        _ = try write("a.m", "int a;")
        let object = try write("a.o", "OBJECT")
        let dependencies = try write("a.d", "a.o: a.m\n")
        let cache = ObjectCache(directory: scratch.appendingPathComponent("cache"), root: scratch.path)
        let out = scratch.appendingPathComponent("out.o").path

        cache.store("k", object: object, dependencyFile: dependencies, output: "warned")
        #expect(cache.restore("k", to: out) == "warned")
        #expect(try String(contentsOfFile: out, encoding: .utf8) == "OBJECT")

        _ = try write("a.m", "int b;")
        #expect(cache.restore("k", to: out) == nil)

        // A source that reads the build's own ID is never kept.
        _ = try write("a.m", "const char *id = APELIN_BUILD_ID;")
        cache.store("v", object: object, dependencyFile: dependencies, output: "")
        #expect(cache.restore("v", to: out) == nil)
    }

    @Test
    func `compilers are bounded by cores and memory`() {
        #expect(BuildPipeline.compileWidth(cores: 6, memory: 4 << 30) == 2)
        #expect(BuildPipeline.compileWidth(cores: 2, memory: 2 << 30) == 1)
        #expect(BuildPipeline.compileWidth(cores: 8, memory: 16 << 30) == 4)
    }
}
