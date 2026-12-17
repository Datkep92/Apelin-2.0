import Foundation

/// One job of the CLI door on the paired computer (`Documents/Computers/agent/cana-agent.ps1`).
struct ComputerJob: Decodable, Equatable {
    let id: String
    let state: String
    let cli: String
    let model: String
    let mode: String
    let title: String
    let activity: String
    let answer: String
    let error: String

    var isActive: Bool { state == "running" || state == "queued" }

    var stateName: String {
        switch state {
        case "queued": String(localized: "Queued")
        case "running": String(localized: "Running")
        case "done": String(localized: "Done")
        case "stopped": String(localized: "Stopped")
        case "died": String(localized: "Interrupted")
        default: String(localized: "Failed")
        }
    }
}

extension Notification.Name {
    static let computerJobsDidChange = Notification.Name("computerJobsDidChange")
}

/// The job list the sidebar and its sheet show, read from the computer while
/// the sidebar is on screen. No model is asked, so watching costs no tokens.
///
/// FORK-PERSONALISATION: computer jobs in the sidebar (owner, 2026-12-18)
@MainActor
final class ComputerJobs {
    static let shared = ComputerJobs()

    enum Problem: Equatable {
        case offline
        case unreadable
    }

    private(set) var jobs: [ComputerJob] = []
    private(set) var problem: Problem?

    var activeCount: Int { jobs.filter(\.isActive).count }

    private let link = ComputerLink.shared
    private var poller: Task<Void, Never>?
    private var reading = false

    private static let script =
        #"powershell -NoProfile -ExecutionPolicy Bypass -File "%USERPROFILE%\Documents\Apelin\agent\cana-agent.ps1""#

    func start() {
        guard poller == nil, !link.saved.isEmpty else { return }
        link.reconnect()
        poller = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: 10_000_000_000)
            }
        }
    }

    func stop() {
        poller?.cancel()
        poller = nil
    }

    func refresh() async {
        guard !reading else { return }
        reading = true
        defer { reading = false }
        guard case .connected = link.state else {
            link.reconnect()
            publish(jobs, .offline)
            return
        }
        var text = ""
        do {
            _ = try await link.run(Self.script + " snapshot") { out in text += out }
        } catch {
            publish(jobs, .offline)
            return
        }
        guard let line = text.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("jobs:") }),
              let data = Data(base64Encoded: String(line.dropFirst(5))),
              let read = try? JSONDecoder().decode([ComputerJob].self, from: data)
        else {
            publish(jobs, .unreadable)
            return
        }
        publish(read, nil)
    }

    func stopJob(_ id: String) async {
        // The id goes into a command line, so only the shape the door makes passes.
        guard id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return }
        _ = try? await link.run(Self.script + " stop " + id) { _ in }
        await refresh()
    }

    private func publish(_ new: [ComputerJob], _ trouble: Problem?) {
        guard new != jobs || trouble != problem else { return }
        jobs = new
        problem = trouble
        NotificationCenter.default.post(name: .computerJobsDidChange, object: nil)
    }
}
