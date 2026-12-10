import ApelinProtocol
import Foundation
import UIKit

/// Cửa duy nhất của app tới các máy tính: dò trong Wi-Fi, ghép đôi một lần,
/// giữ kết nối và tự nối lại. Mọi thứ giao diện gọi đều ở đây.
@MainActor
final class ComputerLink {
    static let shared = ComputerLink()

    enum State: Equatable {
        case idle
        case connecting(String)
        case connected(String)

        var name: String? {
            switch self {
            case .idle: nil
            case let .connecting(name), let .connected(name): name
            }
        }
    }

    private(set) var state: State = .idle {
        didSet { if state != oldValue { changed() } }
    }

    private(set) var discovered: [ComputerDiscovery.Found] = [] {
        didSet { if discovered != oldValue { changed() } }
    }

    private(set) var saved: [SavedComputer] = [] {
        didSet { if saved != oldValue { changed() } }
    }

    /// Lần cuối nối được với từng máy: máy vừa nối xong mà giờ im lặng thì chỉ
    /// đang ngủ, còn lâu rồi mới nối được thì có thể đã tắt hẳn.
    private(set) var lastConnected: [String: Date] = [:]

    /// Việc máy tính nhờ app làm, mới nhất ở cuối.
    private(set) var inbound: [String] = []

    /// Id khung yêu cầu của việc dài đang chạy, để giao diện huỷ được.
    private(set) var runningJob: String?

    var onChange: (() -> Void)?
    var onInbound: ((String) -> Void)?

    private let discovery = ComputerDiscovery()
    private let channel = ComputerChannel()
    private let defaults = UserDefaults.standard
    private let queue = DispatchQueue(label: "wiki.qaq.apelin.computer.link")
    private var started = false
    private var ticks = 0
    /// Việc agent đang làm cho máy tính: id phiên chat → id việc bên máy tính.
    private var agentTasks: [UUID: String] = [:]

    private static let savedKey = "computers.saved"

    /// Gọi lại mỗi lần màn hình Máy tính mở ra: iOS chỉ hỏi quyền mạng cục bộ
    /// khi ứng dụng gửi một gói ra mạng, và chỉ hỏi khi chưa có quyết định.
    func askForLocalNetwork() {
        discovery.requestPermission()
    }

    func start() {
        guard !started else { return }
        started = true
        load()
        discovery.onChange = { [weak self] found in
            guard let self else { return }
            Task { @MainActor in
                self.discovered = found
                self.autoConnect()
            }
        }
        discovery.start()
        Task {
            await channel.onDown { [weak self] message in
                Task { @MainActor in self?.dropped(message) }
            }
            await channel.onPush { [weak self] frame in
                Task { @MainActor in self?.perform(frame) }
            }
        }
        autoConnect()
        startTicking()
        attach()
    }

    /// Nối "agent trả lời xong" với cửa sổ chat. Cửa sổ ấy dựng sau khi ứng dụng
    /// khởi động, nên lúc `start()` chạy `ChatRuntime.shared` thường còn chưa có:
    /// chỗ dựng runtime gọi lại hàm này. Không có runtime thì im lặng bỏ qua —
    /// gọi lúc nào cũng được, gọi lại nhiều lần cũng không sao.
    func attach(to runtime: ChatRuntime? = nil) {
        guard let runtime = runtime ?? ChatRuntime.shared else { return }
        runtime.onTurnFinished = { [weak self] chat in
            Task { @MainActor in await self?.finishTask(for: chat) }
        }
    }

    func stop() {
        guard started else { return }
        started = false
        discovery.stop()
        Task { await channel.close() }
        state = .idle
    }

    // MARK: - Ghép đôi

    /// Ghép đôi bằng mã 6 số hiện trên cửa sổ trợ thủ ở máy tính.
    func pair(code: String, with found: ComputerDiscovery.Found) async throws {
        state = .connecting(found.name)
        do {
            try await channel.open(host: found.address, port: found.port)
            let answer = try await channel.hello(["t": "hello", "v": 1, "code": code])
            guard answer["ok"] as? Bool == true else {
                throw ComputerError.refused(answer["error"] as? String ?? "")
            }
            guard let token = answer["token"] as? String, !token.isEmpty else {
                throw ComputerError.malformed
            }
            let computer = SavedComputer(
                id: found.id,
                name: answer["name"] as? String ?? found.name,
                token: token,
                mac: found.macs.first,
            )
            saved.removeAll { $0.id == computer.id }
            saved.append(computer)
            save()
            defaults.set(found.address, forKey: Self.addressKey(computer.id))
            state = .connected(computer.name)
        } catch {
            state = .idle
            throw error
        }
    }

    func forget(_ computer: SavedComputer) {
        saved.removeAll { $0.id == computer.id }
        save()
        defaults.removeObject(forKey: Self.addressKey(computer.id))
        if state.name == computer.name {
            Task { await channel.close() }
            state = .idle
        }
    }

    func disconnect() {
        Task { await channel.close() }
        state = .idle
    }

    /// Nối lại ngay, không chờ nhịp tự dò.
    func reconnect() {
        if case .idle = state { autoConnect() }
    }

    // MARK: - Việc nhờ máy tính

    func run(_ command: String, output: @escaping (String) -> Void) async throws -> Int {
        try await channel.run("exec", command: command, timeout: 600, onOutput: output)
    }

    func runLongJob(_ command: String, output: @escaping (String) -> Void) async throws -> Int {
        let id = UUID().uuidString
        runningJob = id
        defer { if runningJob == id { runningJob = nil } }
        return try await channel.run("job", id: id, command: command, timeout: 24 * 3600, onOutput: output)
    }

    /// Huỷ việc dài đang chạy. Máy tính trả lời cùng id, nên `runLongJob` kết thúc.
    func cancelJob() {
        guard let id = runningJob else { return }
        Task { try? await channel.cancel(id) }
    }

    func list(_ path: String) async throws -> [RemoteEntry] {
        try await channel.list(path)
    }

    func download(_ path: String) async throws -> (name: String, data: Data) {
        try await channel.download(path)
    }

    func upload(_ url: URL, to path: String) async throws -> Int {
        let data = try Data(contentsOf: url)
        return try await channel.upload(path, data: data)
    }

    // MARK: - Đánh thức và chống ngủ

    /// Lưu địa chỉ MAC học được lúc máy đang thức — cần về sau để đánh thức.
    private func learnMac(_ mac: String?, for id: String) {
        guard let mac, !mac.isEmpty,
              let index = saved.firstIndex(where: { $0.id == id }),
              saved[index].mac != mac
        else { return }
        saved[index].mac = mac
        save()
    }

    /// Địa chỉ của máy: máy vừa dò thấy thì dùng, không thì địa chỉ nhớ lần trước.
    func address(of computer: SavedComputer) -> String? {
        discovered.first { $0.id == computer.id }?.address
            ?? defaults.string(forKey: Self.addressKey(computer.id))
    }

    /// MAC để đánh thức: bản mới nhất dò thấy, không thì bản đã lưu lúc nối.
    private func mac(of computer: SavedComputer) -> String? {
        discovered.first { $0.id == computer.id }?.macs.first ?? computer.mac
    }

    /// Máy có thể đang ngủ không: nó đã nối được trong 10 phút qua, hoặc đang
    /// quảng bá trên mạng mà chưa nối được (trợ thủ chạy nhưng kênh chưa mở).
    func maybeAsleep(_ computer: SavedComputer) -> Bool {
        if discovered.contains(where: { $0.id == computer.id }) { return true }
        guard let last = lastConnected[computer.id] else { return false }
        return Date().timeIntervalSince(last) < 600
    }

    /// Gửi gói đánh thức. Trả về số gói đã gửi; 0 là máy này không gửi ra mạng được.
    @discardableResult
    func wake(_ computer: SavedComputer) -> Int {
        guard let mac = mac(of: computer), let address = address(of: computer) else { return 0 }
        return WakeOnLan.wake(mac: mac, address: address)
    }

    /// Bật hoặc tắt chống ngủ trên máy tính. Cần máy đang thức và đã nối.
    func setKeepAwake(_ on: Bool) async throws {
        let answer = on ? "on" : "off"
        _ = try await channel.run(
            "exec",
            command: "\"%LOCALAPPDATA%\\Apelin\\ApelinAwake.cmd\" " + answer,
            timeout: 60,
            onOutput: { _ in },
        )
    }

    // MARK: - Private

    private static func addressKey(_ id: String) -> String {
        "computers.address.\(id)"
    }

    private func load() {
        guard let data = defaults.data(forKey: Self.savedKey),
              let list = try? JSONDecoder().decode([SavedComputer].self, from: data)
        else { return }
        saved = list
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        defaults.set(data, forKey: Self.savedKey)
    }

    /// Mỗi 6 giây: nối lại máy đã ghép đôi khi rảnh, và giữ nhịp ping.
    private func startTicking() {
        let timer = Timer(timeInterval: 6, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.ticks += 1
                if self.ticks % 2 == 0 {
                    Task { try? await self.channel.raw(["t": "ping"]) }
                }
                self.autoConnect()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func autoConnect() {
        guard case .idle = state, let computer = saved.first else { return }
        let found = discovered.first { $0.id == computer.id }
        let remembered = defaults.string(forKey: Self.addressKey(computer.id))
        guard let host = found?.address ?? remembered else { return }
        let port = found?.port ?? 47778
        state = .connecting(computer.name)
        Task {
            do {
                try await channel.open(host: host, port: port)
                let answer = try await channel.hello(["t": "hello", "v": 1, "token": computer.token])
                guard answer["ok"] as? Bool == true else {
                    throw ComputerError.refused(answer["error"] as? String ?? "")
                }
                defaults.set(host, forKey: Self.addressKey(computer.id))
                state = .connected(answer["name"] as? String ?? computer.name)
                lastConnected[computer.id] = Date()
                learnMac(found?.macs.first ?? answer["macs"] as? String, for: computer.id)


                changed()
            } catch {
                state = .idle
            }
        }
    }

    private func dropped(_ message: String?) {
        guard case .idle = state else {
            state = .idle
            return
        }
        _ = message
    }

    // MARK: - Việc máy tính nhờ app

    private func perform(_ frame: [String: Any]) {
        guard let id = frame["id"] as? String, let op = frame["op"] as? String else { return }
        Task {
            var answer: [String: Any] = ["t": "res", "id": id]
            switch op {
            case "info":
                answer["ok"] = true
                answer["text"] = Self.deviceInfo()
                note(String(localized: "The computer asked what this device is."))
            case "run":
                let command = frame["cmd"] as? String ?? ""
                note(command)
                let (code, text) = await ComputerRunner.run(command)
                answer["ok"] = true
                answer["code"] = Int(code)
                answer["text"] = text
            case "task":
                let text = frame["text"] as? String ?? ""
                let project = frame["project"] as? String
                guard !text.isEmpty, let runtime = ChatRuntime.shared else {
                    answer["ok"] = false
                    answer["error"] = text.isEmpty ? "empty" : "not ready"
                    try? await channel.raw(answer)
                    return
                }
                let summary = runtime.newChat(project: project, preferring: nil)
                agentTasks[summary.id] = id
                note(String(localized: "The computer asked for work.") + " " + text)
                answer["ok"] = true
                answer["accepted"] = true
                answer["chat"] = summary.id.uuidString
                try? await channel.raw(answer)
                var draft = ComposerDraft()
                draft.text = text
                _ = runtime.submit(draft, to: summary.id)
                return
            default:
                answer["ok"] = false
                answer["error"] = "unsupported"
            }
            try? await channel.raw(answer)
        }
    }

    /// Agent đã trả lời xong việc máy tính giao: gửi câu trả lời cuối về máy tính.
    private func finishTask(for chat: UUID) async {
        guard let task = agentTasks.removeValue(forKey: chat) else { return }
        let reply = ChatRuntime.shared?.transcript(chat).messages.last { message in
            if case .assistant = message.role { return true }
            return false
        }?.text ?? ""
        try? await channel.raw([
            "t": "res",
            "id": task,
            "ok": true,
            "text": reply,
        ])
        note(String(localized: "The computer's work is done."))
    }

    private func note(_ line: String) {
        inbound.append(line)
        if inbound.count > 50 { inbound.removeFirst(inbound.count - 50) }
        onInbound?(line)
        changed()
    }

    private static func deviceInfo() -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let system = UIDevice.current.systemVersion
        return "Apelin \(version) (\(build)) · iOS \(system)"
    }

    private func changed() {
        onChange?()
    }
}

/// Chạy một lệnh trên chính điện thoại khi máy tính nhờ: một phiên dòng lệnh
/// của dịch vụ nền, đọc tới khi phiên đóng.
enum ComputerRunner {
    static func run(_ command: String, timeout: TimeInterval = 30) async -> (Int32, String) {
        do {
            let opened = try await ApelinService.app.ptyOpen(PtyOpenRequest(
                columns: 120,
                rows: 40,
                projectID: nil,
                initialInput: command + "\nexit\n",
            ))
            let (batch, owned) = try await ApelinService.app.ptyAttach(taskID: opened.task.taskID)
            var text = ""
            for event in batch.events {
                if let value = event.payload?["text"]?.stringValue { text += value }
            }
            if let owned {
                text += await readAll(fd: owned.rawValue, timeout: timeout)
            }
            try? await ApelinService.app.ptyClose(sessionID: opened.sessionID)
            return (0, text)
        } catch {
            return (1, error.localizedDescription)
        }
    }

    private static func readAll(fd: Int32, timeout: TimeInterval) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                var text = ""
                var buffer = [UInt8](repeating: 0, count: 4096)
                let deadline = Date().addingTimeInterval(timeout)
                while Date() < deadline {
                    let count = Darwin.read(fd, &buffer, buffer.count)
                    if count > 0 {
                        text += String(decoding: buffer[0 ..< count], as: UTF8.self)
                    } else if count == 0 {
                        break
                    } else if errno == EINTR {
                        continue
                    } else {
                        break
                    }
                }
                continuation.resume(returning: text)
            }
        }
    }
}
