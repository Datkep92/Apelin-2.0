// A file read as bytes, one window at a time.
//
// Both tools read a file they were given a path to; neither links a parser for
// the container. The descriptor is opened once and every window is a `pread`,
// so a large file costs one windows' worth of memory and never the whole file
// (FORMAT.md: the extension cannot map a file into its process).

import Foundation
import Darwin
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

/// One open file, read by offset.
final class ByteFile {
    let path: String
    let size: Int
    private let descriptor: Int32
    private let lock = NSLock()

    init(path: String) throws {
        let info = Paths.info(path)
        guard info.exists else {
            throw ToolFailure.invalidArguments("\(path) does not exist")
        }
        guard info.isRegularFile else {
            throw ToolFailure.invalidArguments("\(path) is not a regular file")
        }
        let descriptor = open(path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else {
            throw ToolFailure.invalidArguments("\(path) cannot be opened to read (\(String(cString: strerror(errno))))")
        }
        self.path = path
        self.descriptor = descriptor
        self.size = Int(clamping: info.size)
    }

    deinit {
        close(descriptor)
    }

    /// The bytes at `offset`, as many as are there up to `count`; a short
    /// answer means the file ends there.
    func read(at offset: Int, count: Int) -> [UInt8] {
        guard offset >= 0, count > 0, offset < size else { return [] }
        let wanted = min(count, size - offset)
        var buffer = [UInt8](repeating: 0, count: wanted)
        var got = 0
        lock.lock()
        buffer.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            while got < wanted {
                let n = pread(descriptor, base + got, wanted - got, off_t(offset + got))
                if n <= 0 { break }
                got += n
            }
        }
        lock.unlock()
        if got < wanted { buffer.removeLast(wanted - got) }
        return buffer
    }
}

/// How a byte offset and a row of bytes are written in an answer.
enum BinaryFormat {
    /// `000012a0` — eight hex digits, so offsets line up when they are read.
    static func hexOffset(_ value: Int) -> String {
        let digits = String(max(0, value), radix: 16)
        if digits.count >= 8 { return digits }
        return String(repeating: "0", count: 8 - digits.count) + digits
    }

    static func hexBytes(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    /// A run of bytes laid out, with the bytes that differ set apart from the
    /// context either side by a bar. `differing` is a range into `bytes`.
    static func hexBytes(_ bytes: [UInt8], differing: Range<Int>, marking: Bool) -> String {
        guard !bytes.isEmpty else { return "(the file ends here)" }
        var parts: [String] = []
        for (index, byte) in bytes.enumerated() {
            if marking, index == differing.lowerBound, index > 0 { parts.append("|") }
            if marking, index == differing.upperBound, index < bytes.count { parts.append("|") }
            parts.append(String(format: "%02x", byte))
        }
        return parts.joined(separator: " ")
    }
}
