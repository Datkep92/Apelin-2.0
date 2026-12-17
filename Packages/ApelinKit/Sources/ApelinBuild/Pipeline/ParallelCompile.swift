import ApelinCore
import ApelinProject
import ApelinProtocol
import Foundation

// FORK-PERSONALISATION: biên dịch song song, gom đủ lỗi (owner, 2026-12-18)

/// One source's compile.
struct CompileJob: Sendable {
    var source: String
    var object: String
    var argv: [String]
    /// Nil when this object may not be cached.
    var cacheKey: String?
}

extension BuildPipeline {
    /// How many compilers run at once: the cores left beside the app, and
    /// never more than the memory holds, since iOS kills what overruns it.
    static func compileWidth(cores: Int, memory: UInt64) -> Int {
        let byMemory = Int(memory / (3 << 29)) // 1.5 GB for each compiler
        return max(1, min(cores - 2, byMemory, 4))
    }

    /// Compiles every job, several at once, and goes on past a failure so one
    /// build reports every file that does not compile.
    func compileAll(_ jobs: [CompileJob], cache: ObjectCache?) throws {
        let executable = try tool("clang")
        let width = Self.compileWidth(
            cores: ProcessInfo.processInfo.activeProcessorCount,
            memory: ProcessInfo.processInfo.physicalMemory,
        )
        let state = CompileState()
        DispatchQueue.concurrentPerform(iterations: min(width, jobs.count)) { _ in
            while let index = state.next(below: jobs.count) {
                if cancellation.isCancelled {
                    return
                }
                compileOne(jobs[index], executable: executable, cache: cache, state: state)
            }
        }
        if cancellation.isCancelled {
            throw BuildCancelled()
        }
        if let error = state.error {
            throw error
        }
        if state.failed > 0 {
            throw BuildFailure("clang failed on \(state.failed) of \(jobs.count) file(s)", diagnostics: state.diagnostics)
        }
    }

    private func compileOne(_ job: CompileJob, executable: String, cache: ObjectCache?, state: CompileState) {
        if let cache, let key = job.cacheKey, let output = cache.restore(key, to: job.object) {
            state.report {
                log("cached: \(job.source)")
                record(output, state: state)
            }
            return
        }
        let dependencyFile = job.object + ".d"
        var argv = job.argv
        if cache != nil, job.cacheKey != nil {
            argv += ["-MMD", "-MF", dependencyFile]
        }
        let invocation = ToolInvocation(
            executable: executable,
            arguments: argv,
            workingDirectory: root,
            environment: environment,
        )
        do {
            let result = try ToolRunner.run(invocation, cancellation: cancellation)
            if result.succeeded, let cache, let key = job.cacheKey {
                cache.store(key, object: job.object, dependencyFile: dependencyFile, output: result.output)
            }
            state.report {
                log("$ " + invocation.displayLine)
                record(result.output, state: state)
                if !result.succeeded {
                    state.failed += 1
                }
            }
        } catch {
            state.report { state.error = state.error ?? error }
        }
    }

    private func record(_ output: String, state: CompileState) {
        for line in output.split(separator: "\n") {
            log(String(line))
        }
        let found = ToolDiagnostics.parse(output, tool: "clang", projectRoot: root)
        found.forEach(reporter.diagnostic)
        state.diagnostics += found
    }
}

/// What the compiling threads share.
private final class CompileState: @unchecked Sendable {
    private let lock = NSLock()
    private var taken = 0
    var failed = 0
    var diagnostics: [ProjectDiagnostic] = []
    var error: Error?

    func next(below count: Int) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        guard taken < count, error == nil else { return nil }
        taken += 1
        return taken - 1
    }

    /// One job's lines and counts, never interleaved with another's.
    func report(_ body: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        body()
    }
}
