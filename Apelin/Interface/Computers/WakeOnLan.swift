import Darwin
import Foundation

/// Gói "đánh thức" (Wake-on-LAN): 6 byte `0xFF` rồi địa chỉ MAC của card mạng
/// lặp lại 16 lần, gửi bằng UDP tới địa chỉ quảng bá của mạng máy tính đang ở.
///
/// Card Wi-Fi của máy tính tự xử lý gói này nên nó không đi qua tường lửa của
/// Windows — nhưng máy chỉ tỉnh khi nhà sản xuất đã bật "Wake on WLAN" trong
/// BIOS và Windows cho card quyền đánh thức. Gửi được không có nghĩa là tỉnh.
enum WakeOnLan {
    /// Đọc địa chỉ MAC viết kiểu `98-8D-46-B5-7A-89`, `98:8d:46:…` hay
    /// `988d46b57a89`. Trả về `nil` khi không đủ 12 chữ số thập lục phân.
    static func bytes(of mac: String) -> [UInt8]? {
        let hex = mac.filter(\.isHexDigit)
        guard hex.count == 12 else { return nil }
        var out: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let value = UInt8(hex[index ..< next], radix: 16) else { return nil }
            out.append(value)
            index = next
        }
        return out
    }

    /// `192.168.1.4` → `192.168.1.255`: địa chỉ quảng bá của mạng gia đình
    /// (mạng /24). Địa chỉ lạ thì dùng địa chỉ quảng bá chung.
    static func broadcast(for address: String) -> String {
        let parts = address.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return "255.255.255.255" }
        return "\(parts[0]).\(parts[1]).\(parts[2]).255"
    }

    /// Gửi 5 lượt tới địa chỉ quảng bá và thẳng máy, cổng 9 và 7 — vài card chỉ
    /// nghe một trong hai cổng. Trả về số gói đã gửi được; 0 nghĩa là máy này
    /// không gửi ra mạng được (chưa có quyền mạng cục bộ, hoặc Wi-Fi đang tắt).
    @discardableResult
    static func wake(mac: String, address: String) -> Int {
        guard let hardware = bytes(of: mac) else { return 0 }
        var packet = [UInt8](repeating: 255, count: 6)
        for _ in 0 ..< 16 { packet.append(contentsOf: hardware) }
        let descriptor = socket(AF_INET, SOCK_DGRAM, 0)
        guard descriptor >= 0 else { return 0 }
        defer { close(descriptor) }
        var yes: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))
        var sent = 0
        let targets = [broadcast(for: address), address]
        for _ in 0 ..< 5 {
            for target in targets {
                for port in [9, 7] {
                    var to = sockaddr_in()
                    to.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                    to.sin_family = sa_family_t(AF_INET)
                    to.sin_port = in_port_t(port).bigEndian
                    to.sin_addr = in_addr(s_addr: inet_addr(target))
                    let wrote = packet.withUnsafeBytes { bytes -> Int in
                        withUnsafePointer(to: &to) { pointer in
                            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                                sendto(descriptor, bytes.baseAddress, bytes.count, 0, $0,
                                       socklen_t(MemoryLayout<sockaddr_in>.size))
                            }
                        }
                    }
                    if wrote > 0 { sent += 1 }
                }
            }
            usleep(200_000)
        }
        return sent
    }
}
