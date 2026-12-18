import Foundation

/// The CLI door on the paired computer (`Documents/Computers/agent/cana-agent.ps1`):
/// which CLIs it has, their models, and the conversations they keep.
///
/// FORK-PERSONALISATION: every computer CLI from the phone (owner, 2026-12-18)
@MainActor
enum ComputerCli {
    struct Tool: Decodable, Equatable {
        let name: String
        let installed: Bool
        let headless: Bool
        let paid: Bool
        let free: Bool
        let resume: Bool

        var usable: Bool { installed && headless }
    }

    struct Model: Decodable, Equatable {
        let id: String
        let free: Bool
        /// `ok`, `fail`, or empty when never tried.
        let health: String
    }

    struct Session: Decodable, Equatable {
        let id: String
        let title: String
        let turns: Int
        let last: String
        let cli: String
        let model: String
        let mode: String
        let dir: String
        let state: String
        /// Its last turn spends the owner's account, which was agreed to then.
        let paid: Bool
    }

    struct Turn: Decodable, Equatable {
        let id: String
        let state: String
        let cli: String
        let model: String
        let mode: String
        let dir: String
        let task: String
        let answer: String
        let activity: String
        let error: String
        let note: String
        let changes: Bool

        var isActive: Bool { state == "running" || state == "queued" }
    }

    struct Sent: Decodable {
        let id: String
        let thread: String
        let note: String
    }

    private static let script =
        #"powershell -NoProfile -ExecutionPolicy Bypass -File "%USERPROFILE%\Documents\Apelin\agent\cana-agent.ps1""#

    /// The folder, under the companion's own, the free text travels through:
    /// a task or a path is never part of a command line.
    private static let inbox = "agent-in"

    /// Ids and model names are the only values that reach a command line.
    private static func safe(_ value: String) throws -> String {
        guard value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._/:-".contains($0)) }) else {
            throw ComputerError.refused(String(localized: "That name has characters the computer cannot take."))
        }
        return value
    }

    static func run(_ arguments: String) async throws -> String {
        var text = ""
        let code = try await ComputerLink.shared.run(script + " " + arguments) { text += $0 }
        guard code == 0 else {
            let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            throw ComputerError.refused(first)
        }
        return text
    }

    private static func read<Value: Decodable>(_ arguments: String, as _: Value.Type) async throws -> Value {
        let text = try await run(arguments)
        guard let line = text.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("data:") }),
              let data = Data(base64Encoded: String(line.dropFirst(5)))
        else { throw ComputerError.malformed }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    static func tools() async throws -> [Tool] {
        try await read("catalog", as: [Tool].self)
    }

    static func models(of cli: String) async throws -> [Model] {
        try await read("modellist -Cli " + safe(cli), as: [Model].self)
    }

    /// Asks one free model for a single word, so its mark says whether it answers.
    static func probe(_ model: String, of cli: String) async throws {
        _ = try await run("probe -Cli \(safe(cli)) -Model \(safe(model))")
    }

    static func sessions() async throws -> [Session] {
        try await read("threads", as: [Session].self)
    }

    struct Progress: Decodable {
        /// Handed back on the next call, which then waits for something newer.
        let stamp: String
        let turns: [Turn]
    }

    /// Returns at once for an empty `stamp`; otherwise when the conversation
    /// has moved past it, or after twenty seconds.
    static func follow(_ session: String, stamp: String) async throws -> Progress {
        var arguments = "follow " + (try safe(session))
        if !stamp.isEmpty { arguments += " -Have " + (try safe(stamp)) }
        return try await read(arguments, as: Progress.self)
    }

    struct Request {
        var session: String?
        var cli: String
        var model: String
        var writes: Bool
        var folder: String
        var allowsPaid: Bool
        var task: String
        /// The project copy changed since the conversation last saw it.
        var refreshed = false
    }

    static func send(_ request: Request) async throws -> Sent {
        try await put(request.task, to: "task.txt")
        var arguments = "send -TaskFile \"%USERPROFILE%\\Documents\\Apelin\\\(inbox)\\task.txt\""
        if let session = request.session {
            arguments += " -Thread " + (try safe(session))
        } else {
            arguments += " -Cli " + (try safe(request.cli))
            arguments += " -Mode " + (request.writes ? "write" : "read")
            if !request.folder.isEmpty {
                try await put(request.folder, to: "dir.txt")
                arguments += " -DirFile \"%USERPROFILE%\\Documents\\Apelin\\\(inbox)\\dir.txt\""
            }
        }
        if !request.model.isEmpty { arguments += " -Model " + (try safe(request.model)) }
        if request.allowsPaid { arguments += " -AllowPaid" }
        if request.refreshed { arguments += " -Refreshed" }
        return try await read(arguments, as: Sent.self)
    }

    static func stop(_ job: String) async throws {
        _ = try await run("stop " + safe(job))
    }

    static func difference(of job: String) async throws -> String {
        try await run("diff \(safe(job)) -Tail 40000")
    }

    static func apply(_ job: String) async throws -> String {
        try await run("apply " + safe(job))
    }

    struct Mirror: Decodable {
        /// The copy's folder on the computer.
        let dir: String
        /// False when changes still waiting there kept it as it was.
        let synced: Bool
        /// True when this sync brought it something new.
        let changed: Bool
    }

    private struct Manifest: Decodable {
        struct File: Decodable {
            let p: String
            let h: String
        }

        let dir: String
        let pending: Bool
        let files: [File]
    }

    /// Brings the computer's copy of a phone project up to date.
    static func mirror(_ project: ComputerPhoneProject, session: String?) async throws -> Mirror {
        var listing = "manifest \(try safe(project.key))"
        if let session { listing += " -Thread " + (try safe(session)) }
        let held = try await read(listing, as: Manifest.self)
        if held.pending { return Mirror(dir: held.dir, synced: false, changed: false) }
        let known = Dictionary(held.files.map { ($0.p, $0.h) }, uniquingKeysWith: { first, _ in first })
        // Reading and hashing a project would stall the screen.
        let bundle = try await Task.detached { try project.bundle(known: known) }.value
        try await put(bundle, to: "bundle.txt")
        var arguments = "mirror \(try safe(project.key)) -BundleFile \"%USERPROFILE%\\Documents\\Apelin\\\(inbox)\\bundle.txt\""
        if let session { arguments += " -Thread " + (try safe(session)) }
        return try await read(arguments, as: Mirror.self)
    }

    private struct Export: Decodable {
        let file: String
    }

    /// Takes a turn's changed files back into the phone project.
    static func bringBack(_ job: String, into project: ComputerPhoneProject) async throws -> Int {
        let export = try await read("export " + safe(job), as: Export.self)
        let file = try await ComputerLink.shared.download(export.file)
        let count = try project.apply(String(decoding: file.data, as: UTF8.self))
        _ = try await run("applied " + safe(job))
        return count
    }

    static func forget(_ session: String) async throws {
        _ = try await run("forget " + safe(session))
    }

    private static func put(_ text: String, to name: String) async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = try await ComputerLink.shared.upload(url, to: inbox + "/" + name)
    }
}
