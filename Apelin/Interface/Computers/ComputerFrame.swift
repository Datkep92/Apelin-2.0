import Foundation

/// Khung tin của kênh nối với trợ thủ trên máy tính: 4 byte độ dài (big-endian)
/// rồi tới một vật thể JSON UTF-8. Giao thức đầy đủ ở
/// `Documents/Computers/PROTOCOL.md`; hai phía phải cùng đổi khi nó đổi.
enum ComputerFrame {
    /// Khung lớn nhất nhận được: 16 MB.
    static let limit = 16 * 1024 * 1024

    static func encode(_ object: [String: Any]) -> Data? {
        guard JSONSerialization.isValidJSONObject(object),
              let body = try? JSONSerialization.data(withJSONObject: object),
              body.count <= limit
        else { return nil }
        var data = Data([
            UInt8((body.count >> 24) & 0xFF),
            UInt8((body.count >> 16) & 0xFF),
            UInt8((body.count >> 8) & 0xFF),
            UInt8(body.count & 0xFF),
        ])
        data.append(body)
        return data
    }

    /// Lấy ra mọi khung đã trọn trong bộ đệm; phần dư để cho lần nhận sau.
    static func decode(_ buffer: inout [UInt8]) -> [[String: Any]] {
        var objects: [[String: Any]] = []
        while buffer.count >= 4 {
            let length = Int(buffer[0]) << 24 | Int(buffer[1]) << 16 | Int(buffer[2]) << 8 | Int(buffer[3])
            guard length > 0, length <= limit else {
                buffer.removeAll()
                break
            }
            guard buffer.count >= 4 + length else { break }
            let body = Data(buffer[4 ..< 4 + length])
            buffer.removeFirst(4 + length)
            if let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] {
                objects.append(object)
            }
        }
        return objects
    }
}
