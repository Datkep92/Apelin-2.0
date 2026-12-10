import Foundation
import Network

/// Một máy tính đã ghép đôi, nhớ giữa các lần mở app.
struct SavedComputer: Codable, Equatable {
    var id: String
    var name: String
    var token: String
    /// Địa chỉ MAC card mạng, học một lần lúc máy đang thức — cần để đánh thức
    /// máy khi nó đã ngủ. Máy ghép đôi từ bản cũ chưa có, lần nối sau sẽ có.
    var mac: String?
}

/// Một mục trong thư mục chia sẻ của máy tính.
struct RemoteEntry: Equatable {
    var name: String
    var isFolder: Bool
    var size: Int
    var modified: String
}

enum ComputerError: LocalizedError {
    case notConnected
    case refused(String)
    case malformed

    var errorDescription: String? {
        switch self {
        case .notConnected: return String(localized: "Not connected to the computer.")
        case let .refused(message): return message.isEmpty ? String(localized: "The computer refused the request.") : message
        case .malformed: return String(localized: "The computer sent something unexpected.")
        }
    }
}

/// Kênh TCP tới máy tính: khung tin vào ra, chờ câu trả lời, tải lên tải xuống.
/// Một mình nó giữ kết nối; `ComputerLink` là mặt tiền cho giao diện.
actor ComputerChannel {
    private let queue = DispatchQueue(label: "wiki.qaq.apelin.computer.channel")
    private var connection: NWConnection?
    private var buffer: [UInt8] = []
    private var pending: [String: CheckedContinuation<[String: Any], Error>] = [:]
    private var outputs: [String: (String) -> Void] = [:]
    private var downloads: [String: Data] = [:]
    private var finished: Set<String> = []
    private var eofWaiters: [String: CheckedContinuation<Data, Error>] = [:]
    private var pushHandler: (([String: Any]) -> Void)?
    private var downHandler: ((String?) -> Void)?

    var isOpen: Bool { connection != nil }

    func onPush(_ handler: @escaping ([String: Any]) -> Void) {
        pushHandler = handler
    }

    func onDown(_ handler: @escaping (String?) -> Void) {
        downHandler = handler
    }

    func open(host: String, port: UInt16) throws {
        teardown(message: nil, notify: false)
        guard let number = NWEndpoint.Port(rawValue: port) else { throw ComputerError.malformed }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let connection = NWConnection(host: NWEndpoint.Host(host), port: number, using: parameters)
        self.connection = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection else { return }
            Task { await self.stateChanged(state, connection: connection) }
        }
        connection.start(queue: queue)
        receive(connection)
    }

    func close() {
        teardown(message: nil, notify: true)
    }

    /// Bắt tay; `hello` mang `token` của máy đã ghép đôi hoặc `code` để ghép đôi lần đầu.
    func hello(_ object: [String: Any]) async throws -> [String: Any] {
        try await wait(id: "hello") { try self.sendFrame(object) }
    }

    func raw(_ object: [String: Any]) throws {
        try sendFrame(object)
    }

    func run(_ op: String, command: String, timeout: Int, onOutput: @escaping (String) -> Void) async throws -> Int {
        try await run(op, id: UUID().uuidString, command: command, timeout: timeout, onOutput: onOutput)
    }

    /// Như trên, nhưng mang id do bên gọi chọn — để sau đó huỷ được bằng `cancel`.
    func run(_ op: String, id: String, command: String, timeout: Int, onOutput: @escaping (String) -> Void) async throws -> Int {
        let answer = try await request(
            ["t": "req", "id": id, "op": op, "cmd": command, "timeout": timeout],
            onOutput: onOutput,
        )
        guard answer["ok"] as? Bool == true else {
            throw ComputerError.refused(answer["error"] as? String ?? "")
        }
        return answer["code"] as? Int ?? 0
    }

    /// Huỷ việc đang chạy trên máy tính: gửi khung `cancel` cùng id yêu cầu.
    func cancel(_ id: String) throws {
        try sendFrame(["t": "cancel", "id": id])
    }

    func list(_ path: String) async throws -> [RemoteEntry] {
        let answer = try await request(["t": "req", "id": UUID().uuidString, "op": "list", "path": path])
        guard answer["ok"] as? Bool == true else {
            throw ComputerError.refused(answer["error"] as? String ?? "")
        }
        let entries = answer["entries"] as? [[String: Any]] ?? []
        return entries.compactMap { entry in
            guard let name = entry["name"] as? String else { return nil }
            return RemoteEntry(
                name: name,
                isFolder: entry["dir"] as? Bool ?? false,
                size: entry["size"] as? Int ?? 0,
                modified: entry["modified"] as? String ?? "",
            )
        }
    }

    func download(_ path: String) async throws -> (name: String, data: Data) {
        let id = UUID().uuidString
        downloads[id] = Data()
        finished.remove(id)
        let header = try await request(["t": "req", "id": id, "op": "get", "path": path])
        guard header["ok"] as? Bool == true else {
            downloads.removeValue(forKey: id)
            throw ComputerError.refused(header["error"] as? String ?? "")
        }
        var data: Data
        if finished.contains(id) {
            data = downloads.removeValue(forKey: id) ?? Data()
        } else {
            data = try await withCheckedThrowingContinuation { continuation in
                eofWaiters[id] = continuation
            }
        }
        downloads.removeValue(forKey: id)
        finished.remove(id)
        return (header["name"] as? String ?? (path as NSString).lastPathComponent, data)
    }

    func upload(_ path: String, data: Data) async throws -> Int {
        let id = UUID().uuidString
        let answer: [String: Any] = try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            do {
                try sendFrame(["t": "req", "id": id, "op": "put", "path": path, "size": data.count])
                let size = 128 * 1024
                var start = 0
                while start < data.count {
                    let end = min(start + size, data.count)
                    try sendFrame(["t": "chunk", "id": id, "data": data.subdata(in: start ..< end).base64EncodedString()])
                    start = end
                }
                try sendFrame(["t": "eof", "id": id])
            } catch {
                pending.removeValue(forKey: id)
                continuation.resume(throwing: error)
            }
        }
        guard answer["ok"] as? Bool == true else {
            throw ComputerError.refused(answer["error"] as? String ?? "")
        }
        return answer["bytes"] as? Int ?? data.count
    }

    // MARK: - Private

    private func stateChanged(_ state: NWConnection.State, connection: NWConnection) {
        guard self.connection === connection else { return }
        switch state {
        case let .failed(error): teardown(message: error.localizedDescription, notify: true)
        case .cancelled: teardown(message: nil, notify: true)
        default: break
        }
    }

    private func sendFrame(_ object: [String: Any]) throws {
        guard let connection else { throw ComputerError.notConnected }
        guard let data = ComputerFrame.encode(object) else { throw ComputerError.malformed }
        connection.send(content: data, completion: .contentProcessed { _ in })
    }

    private func receive(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            Task { await self.arrived(data, isComplete: isComplete, error: error) }
        }
    }

    private func arrived(_ data: Data?, isComplete: Bool, error: NWError?) {
        if let data, !data.isEmpty { buffer.append(contentsOf: data) }
        for frame in ComputerFrame.decode(&buffer) { deliver(frame) }
        if let error {
            teardown(message: error.localizedDescription, notify: true)
            return
        }
        if isComplete {
            teardown(message: nil, notify: true)
            return
        }
        if let connection { receive(connection) }
    }

    private func deliver(_ frame: [String: Any]) {
        guard let type = frame["t"] as? String else { return }
        switch type {
        case "hello":
            pending.removeValue(forKey: "hello")?.resume(returning: frame)
        case "res":
            guard let id = frame["id"] as? String else { return }
            pending.removeValue(forKey: id)?.resume(returning: frame)
        case "out":
            guard let id = frame["id"] as? String else { return }
            outputs[id]?(frame["text"] as? String ?? "")
        case "chunk":
            guard let id = frame["id"] as? String,
                  let text = frame["data"] as? String,
                  let data = Data(base64Encoded: text)
            else { return }
            downloads[id] = (downloads[id] ?? Data()) + data
        case "eof":
            guard let id = frame["id"] as? String else { return }
            finished.insert(id)
            if let waiter = eofWaiters.removeValue(forKey: id) {
                waiter.resume(returning: downloads[id] ?? Data())
            }
        case "push":
            pushHandler?(frame)
        case "pong":
            break
        default:
            break
        }
    }

    private func wait(id: String, send: () throws -> Void) async throws -> [String: Any] {
        try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            do {
                try send()
            } catch {
                pending.removeValue(forKey: id)
                continuation.resume(throwing: error)
            }
        }
    }

    private func request(_ object: [String: Any], onOutput: ((String) -> Void)? = nil) async throws -> [String: Any] {
        let id = object["id"] as? String ?? UUID().uuidString
        var frame = object
        frame["id"] = id
        if let onOutput { outputs[id] = onOutput }
        defer { outputs.removeValue(forKey: id) }
        return try await wait(id: id) { try self.sendFrame(frame) }
    }

    /// Đóng kết nối và trả mọi lời chờ về bằng lỗi, để giao diện không treo.
    private func teardown(message: String?, notify: Bool) {
        let wasOpen = connection != nil
        connection?.cancel()
        connection = nil
        buffer.removeAll()
        let waiters = pending
        pending.removeAll()
        for (_, continuation) in waiters { continuation.resume(throwing: ComputerError.notConnected) }
        let eofs = eofWaiters
        eofWaiters.removeAll()
        for (_, continuation) in eofs { continuation.resume(throwing: ComputerError.notConnected) }
        outputs.removeAll()
        if wasOpen, notify { downHandler?(message) }
    }
}
