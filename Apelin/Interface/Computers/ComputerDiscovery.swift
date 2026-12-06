import Foundation

/// Nghe gói quảng bá của trợ thủ trên máy tính: UDP cổng 47779, mỗi gói là một
/// vật thể JSON `{"apelin":"computer","id":…,"name":…,"port":…}`. Điện thoại
/// không hỏi, chỉ nghe; máy tính nào im quá 12 giây thì rời danh sách.
final class ComputerDiscovery {
    struct Found: Equatable {
        let id: String
        let name: String
        let port: UInt16
        let address: String
    }

    static let port: UInt16 = 47779

    /// Gọi trên hàng đợi chính.
    var onChange: (([Found]) -> Void)?

    private let queue = DispatchQueue(label: "wiki.qaq.apelin.computer.discovery")
    private var source: DispatchSourceRead?
    private var descriptor: Int32 = -1
    private var lastSeen: [String: Date] = [:]
    private var found: [String: Found] = [:]
    private var published: [Found] = []
    private var sweep: DispatchSourceTimer?

    func start() {
        guard descriptor < 0 else { return }
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(Self.port).bigEndian
        address.sin_addr = in_addr(s_addr: 0)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            close(fd)
            return
        }
        descriptor = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.receive() }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
        let sweep = DispatchSource.makeTimerSource(queue: queue)
        sweep.schedule(deadline: .now() + 4, repeating: 4)
        sweep.setEventHandler { [weak self] in self?.prune() }
        sweep.resume()
        self.sweep = sweep
    }

    func stop() {
        sweep?.cancel()
        sweep = nil
        source?.cancel()
        source = nil
        descriptor = -1
        queue.async { [weak self] in
            guard let self else { return }
            found.removeAll()
            lastSeen.removeAll()
            publish()
        }
    }

    private func receive() {
        var buffer = [UInt8](repeating: 0, count: 4096)
        var from = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let count = withUnsafeMutablePointer(to: &from) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                recvfrom(descriptor, &buffer, buffer.count, 0, $0, &length)
            }
        }
        guard count > 0 else { return }
        let data = Data(buffer[0 ..< Int(count)])
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              object["apelin"] as? String == "computer",
              let id = object["id"] as? String, !id.isEmpty
        else { return }
        var host = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        var address = from.sin_addr
        inet_ntop(AF_INET, &address, &host, socklen_t(host.count))
        let addressText = String(cString: host)
        let port = UInt16(truncatingIfNeeded: object["port"] as? Int ?? 47778)
        found[id] = Found(
            id: id,
            name: object["name"] as? String ?? addressText,
            port: port == 0 ? 47778 : port,
            address: addressText,
        )
        lastSeen[id] = Date()
        publish()
    }

    private func prune() {
        let cutoff = Date().addingTimeInterval(-12)
        let stale = lastSeen.filter { $0.value < cutoff }.map(\.key)
        guard !stale.isEmpty else { return }
        for id in stale {
            lastSeen.removeValue(forKey: id)
            found.removeValue(forKey: id)
        }
        publish()
    }

    private func publish() {
        // Capture locals before the queue hop: no `self` value differs after it.
        let current = found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard current != published else { return }
        published = current
        let onChange = onChange
        DispatchQueue.main.async { onChange?(current) }
    }
}
