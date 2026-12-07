import CoreFoundation
import Foundation
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

/// Reading what a Mach-O binary's code signature says, without a framework:
/// the signature is an embedded superblob whose CodeDirectory names the
/// identifier and whose entitlements blob is an XML plist.
public enum CodeSignatureReader {
    /// The entitlements that hand a process more than it should have. Named
    /// beside the one they belong to, so a reader sees them at a glance.
    public static let dangerousKeys = [
        "get-task-allow",
        "task_for_pid-allow",
        "com.apple.private.security.container-required"
    ]

    public static func describe(path: String) throws -> String {
        let file = try MappedFile(path: path)
        let bytes = file.bytes
        guard bytes.count >= 4 else { throw SignatureError.notMachO(path) }

        var lines = [path]
        let slices = try sliceRanges(bytes: bytes, path: path)
        lines.append(slices.count == 1 ? "Mach-O, 1 slice" : "Mach-O, \(slices.count) slices")
        for range in slices {
            let window = Window(bytes: bytes, start: range.start, count: range.count)
            lines.append(contentsOf: try describeSlice(window, path: path))
        }
        return Output.joined(lines)
    }

    // MARK: - Containers

    struct SliceRange {
        var start: Int
        var count: Int
    }

    static func sliceRanges(bytes: UnsafeRawBufferPointer, path: String) throws -> [SliceRange] {
        guard let magic = bytes.u32BE(at: 0) else { throw SignatureError.notMachO(path) }
        if magic == 0xcafebabe || magic == 0xcafebabf {
            let is64 = magic == 0xcafebabf
            guard let count = bytes.u32BE(at: 4), count >= 1, count <= 64 else {
                throw SignatureError.malformed("a fat header that claims \(bytes.u32BE(at: 4) ?? 0) slices")
            }
            var ranges: [SliceRange] = []
            let entrySize = is64 ? 32 : 20
            for index in 0..<Int(count) {
                let base = 8 + index * entrySize
                let offset: UInt32?
                let size: UInt32?
                if is64 {
                    offset = bytes.u64BE(at: base + 8).map { UInt32(truncatingIfNeeded: $0) }
                    size = bytes.u64BE(at: base + 16).map { UInt32(truncatingIfNeeded: $0) }
                } else {
                    offset = bytes.u32BE(at: base + 8)
                    size = bytes.u32BE(at: base + 12)
                }
                guard let offset, let size, Int(offset) + Int(size) <= bytes.count else {
                    throw SignatureError.malformed("a fat slice pointing past the end of the file")
                }
                ranges.append(SliceRange(start: Int(offset), count: Int(size)))
            }
            return ranges
        }
        return [SliceRange(start: 0, count: bytes.count)]
    }

    // MARK: - One slice

    static func describeSlice(_ window: Window, path: String) throws -> [String] {
        guard let magic = window.u32LE(0) else { throw SignatureError.notMachO(path) }
        let is64: Bool
        switch magic {
        case 0xfeedfacf: is64 = true
        case 0xfeedface, 0xcefaedfe, 0xcffaedfe: is64 = magic == 0xcffaedfe
        default: throw SignatureError.notMachO(path)
        }
        let headerSize = is64 ? 32 : 28
        guard let cpu = window.u32LE(4), let subtype = window.u32LE(8),
              let fileType = window.u32LE(12), let commandCount = window.u32LE(16) else {
            throw SignatureError.malformed("a Mach-O header the file does not hold")
        }

        var architecture = cpuName(cpu)
        if archSubtypeIsArm64E(cpu: cpu, subtype: subtype) { architecture += "e" }
        var lines = ["slice \(architecture): \(fileTypeName(fileType))"]

        var signatureOffset = 0
        var signatureSize = 0
        var platform: String?
        var minimum: String?
        var sdk: String?

        var offset = headerSize
        for _ in 0..<min(Int(commandCount), 4096) {
            guard let command = window.u32LE(offset), let commandSize = window.u32LE(offset + 4), commandSize >= 8 else {
                throw SignatureError.malformed("a load command that runs past the slice")
            }
            switch command {
            case 0x1d: // LC_CODE_SIGNATURE
                signatureOffset = Int(window.u32LE(offset + 8) ?? 0)
                signatureSize = Int(window.u32LE(offset + 12) ?? 0)
            case 0x32: // LC_BUILD_VERSION
                platform = platformName(window.u32LE(offset + 8))
                minimum = versionString(window.u32LE(offset + 12))
                sdk = versionString(window.u32LE(offset + 16))
            case 0x25: // LC_VERSION_MIN_IPHONEOS
                platform = "iOS"
                minimum = versionString(window.u32LE(offset + 8))
                sdk = versionString(window.u32LE(offset + 12))
            case 0x24: // LC_VERSION_MIN_MACOSX
                platform = "macOS"
                minimum = versionString(window.u32LE(offset + 8))
                sdk = versionString(window.u32LE(offset + 12))
            case 0x2f: // LC_VERSION_MIN_TVOS
                platform = "tvOS"
                minimum = versionString(window.u32LE(offset + 8))
                sdk = versionString(window.u32LE(offset + 12))
            case 0x30: // LC_VERSION_MIN_WATCHOS
                platform = "watchOS"
                minimum = versionString(window.u32LE(offset + 8))
                sdk = versionString(window.u32LE(offset + 12))
            default:
                break
            }
            offset += Int(commandSize)
        }

        var platformLine = "  platform: \(platform ?? "unknown")"
        if let minimum { platformLine += ", minimum \(minimum)" }
        if let sdk { platformLine += ", SDK \(sdk)" }
        lines.append(platformLine)

        guard signatureSize > 0 else {
            lines.append("  code signature: none — this binary carries no signature")
            return lines
        }
        let signature = Window(bytes: window.bytes, start: window.start + signatureOffset, count: signatureSize)
        lines.append(contentsOf: describeSignature(signature, size: signatureSize))
        return lines
    }

    // MARK: - The embedded signature

    static func describeSignature(_ signature: Window, size: Int) -> [String] {
        guard let magic = signature.u32BE(0), magic == 0xfade0cc0 else {
            return ["  code signature: \(size) bytes, not a signature superblock (magic \(hex(signature.u32BE(0) ?? 0)))"]
        }
        guard let count = signature.u32BE(8), count <= 64 else {
            return ["  code signature: \(size) bytes, unreadable superblock"]
        }
        var blobOffsets: [UInt32: UInt32] = [:]
        for index in 0..<Int(count) {
            guard let kind = signature.u32BE(12 + index * 8), let start = signature.u32BE(16 + index * 8) else { continue }
            blobOffsets[kind] = start
        }

        var lines: [String] = []
        var identifier: String?
        var team: String?
        var flags: UInt32 = 0
        var entitlementsXML: Data?

        if let start = blobOffsets[0] {
            let directory = Window(bytes: signature.bytes, start: signature.start + Int(start), count: signature.count - Int(start))
            guard let directoryMagic = directory.u32BE(0), directoryMagic == 0xfade0c02 else {
                lines.append("  code signature: \(size) bytes, no CodeDirectory")
                return lines
            }
            flags = directory.u32BE(12) ?? 0
            if let nameOffset = directory.u32BE(20) {
                identifier = directory.printableString(at: Int(nameOffset), limit: 1024)
            }
            let version = directory.u32BE(8) ?? 0
            // The team identifier sits after `scatterOffset`, which only the
            // version that added it puts there; 0 means this signature has none.
            if version >= 0x20200, let teamOffset = directory.u32BE(48), teamOffset != 0 {
                team = directory.printableString(at: Int(teamOffset), limit: 256)
            }
            if let entitlements = blobOffsets[5] {
                entitlementsXML = signature.plistData(at: Int(entitlements))
            }
        } else {
            lines.append("  code signature: \(size) bytes, no CodeDirectory")
            return lines
        }

        // A CMS blob is what a real certificate puts in the superblob; without
        // one the signature is ad-hoc however the flags read (ldid leaves them
        // at zero).
        var description = (flags & 0x2 != 0 || blobOffsets[0x10000] == nil) ? "ad-hoc" : "signed"
        if flags & 0x20000 != 0 { description += ", linker-signed" }
        if flags & 0x10000 != 0 { description += ", hardened runtime" }
        if flags & 0x800 != 0 { description += ", restricted" }
        if flags & 0x8 != 0 { description += ", installer" }
        lines.append("  code signature: \(description), \(size) bytes")
        if let identifier, !identifier.isEmpty { lines.append("  identifier: \(identifier)") }
        if let team, !team.isEmpty { lines.append("  team: \(team)") }
        if let derOffset = blobOffsets[7], let der = signature.u32BE(Int(derOffset) + 4) {
            lines.append("  DER entitlements: \(der) bytes")
        }
        lines.append(contentsOf: entitlementLines(entitlementsXML))
        return lines
    }

    static func entitlementLines(_ data: Data?) -> [String] {
        guard let data, !data.isEmpty else { return ["  entitlements: none"] }
        guard let parsed = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dictionary = parsed as? [String: Any] else {
            return ["  entitlements: present but not an XML plist (\(data.count) bytes)"]
        }
        let keys = dictionary.keys.sorted()
        var lines = ["  entitlements (\(keys.count)):"]
        for key in keys {
            let value = Self.describe(value: dictionary[key] as Any)
            let marked = dangerousKeys.contains(key) ? "   DANGEROUS" : ""
            lines.append("    \(key) = \(value)\(marked)")
        }
        return lines
    }

    static func describe(value: Any) -> String {
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "true" : "false" }
            return number.stringValue
        }
        if let text = value as? String { return truncate(text) }
        if let array = value as? [Any] { return truncate("[" + array.map { describe(value: $0) }.joined(separator: ", ") + "]") }
        if let dictionary = value as? [String: Any] {
            let parts = dictionary.keys.sorted().map { "\($0): \(describe(value: dictionary[$0] as Any))" }
            return truncate("{" + parts.joined(separator: ", ") + "}")
        }
        return truncate("\(value)")
    }

    static func truncate(_ text: String) -> String {
        text.count <= 200 ? text : String(text.prefix(200)) + "…"
    }

    // MARK: - Names

    static func cpuName(_ cpu: UInt32) -> String {
        switch cpu {
        case 0x0100_000c: return "arm64"
        case 0x0100_0007: return "x86_64"
        case 0x0000_000c: return "arm"
        case 0x0000_0007: return "x86"
        default: return "cpu \(cpu)"
        }
    }

    static func archSubtypeIsArm64E(cpu: UInt32, subtype: UInt32) -> Bool {
        cpu == 0x0100_000c && (subtype & 0x00ff_ffff) == 2
    }

    static func fileTypeName(_ type: UInt32) -> String {
        switch type {
        case 1: return "object file"
        case 2: return "executable"
        case 5: return "core file"
        case 6: return "dynamic library"
        case 8: return "bundle"
        case 9: return "dynamic library stub"
        case 0xb: return "fileset"
        default: return "file type \(type)"
        }
    }

    static func platformName(_ raw: UInt32?) -> String? {
        guard let platform = raw else { return nil }
        switch platform {
        case 1: return "macOS"
        case 2: return "iOS"
        case 3: return "tvOS"
        case 4: return "watchOS"
        case 5: return "bridgeOS"
        case 6: return "macCatalyst"
        case 7: return "iOS simulator"
        case 8: return "tvOS simulator"
        case 9: return "watchOS simulator"
        case 10: return "DriverKit"
        case 11: return "visionOS"
        case 12: return "visionOS simulator"
        default: return "platform \(platform)"
        }
    }

    static func versionString(_ packed: UInt32?) -> String? {
        guard let packed else { return nil }
        let major = (packed >> 16) & 0xffff
        let minor = (packed >> 8) & 0xff
        let patch = packed & 0xff
        if patch != 0 { return "\(major).\(minor).\(patch)" }
        if minor != 0 { return "\(major).\(minor)" }
        return "\(major)"
    }

    static func hex(_ value: UInt32) -> String {
        String(value, radix: 16)
    }
}

/// A file mapped read-only. Closed when it goes out of scope.
final class MappedFile {
    private let base: UnsafeMutableRawPointer
    private let count: Int
    var bytes: UnsafeRawBufferPointer { UnsafeRawBufferPointer(start: base, count: count) }

    init(path: String) throws {
        let descriptor = open(path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw SignatureError.unreadable(path, errno) }
        defer { close(descriptor) }
        var status = stat()
        guard fstat(descriptor, &status) == 0 else { throw SignatureError.unreadable(path, errno) }
        guard status.st_mode & S_IFMT == S_IFREG else { throw SignatureError.notARegularFile(path) }
        let size = Int(status.st_size)
        guard size > 0 else { throw SignatureError.notMachO(path) }
        guard let mapped = mmap(nil, size, PROT_READ, MAP_PRIVATE, descriptor, 0), mapped != MAP_FAILED else {
            throw SignatureError.unreadable(path, errno)
        }
        base = mapped
        count = size
    }

    deinit {
        munmap(base, count)
    }
}

/// A view of part of a mapped file, answering only what falls inside it.
struct Window {
    let bytes: UnsafeRawBufferPointer
    let start: Int
    let count: Int

    func inBounds(_ offset: Int, _ width: Int) -> Bool {
        offset >= 0 && width >= 0 && offset + width <= count && start + offset + width <= bytes.count
    }

    func u32LE(_ offset: Int) -> UInt32? {
        guard inBounds(offset, 4) else { return nil }
        return UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: start + offset, as: UInt32.self))
    }

    func u32BE(_ offset: Int) -> UInt32? {
        guard inBounds(offset, 4) else { return nil }
        return UInt32(bigEndian: bytes.loadUnaligned(fromByteOffset: start + offset, as: UInt32.self))
    }

    func u64BE(_ offset: Int) -> UInt64? {
        guard inBounds(offset, 8) else { return nil }
        return UInt64(bigEndian: bytes.loadUnaligned(fromByteOffset: start + offset, as: UInt64.self))
    }

    func cString(at offset: Int, limit: Int) -> String? {
        guard offset >= 0, offset < count else { return nil }
        let end = min(offset + limit, count)
        var collected: [UInt8] = []
        var index = offset
        while index < end {
            let byte = bytes[start + index]
            if byte == 0 { break }
            collected.append(byte)
            index += 1
        }
        return String(decoding: collected, as: UTF8.self)
    }

    /// A C string, kept only when every byte is printable ASCII: a wrong
    /// offset would otherwise put control bytes on the line.
    func printableString(at offset: Int, limit: Int) -> String? {
        guard let text = cString(at: offset, limit: limit), !text.isEmpty else { return nil }
        guard text.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value <= 0x7e }) else { return nil }
        return text
    }

    /// The blob at `offset` as a plist, if it is one: the entitlements blob
    /// carries its XML straight after its 8-byte header.
    func plistData(at offset: Int) -> Data? {
        guard inBounds(offset, 8), u32BE(offset) == 0xfade_7171, let length = u32BE(offset + 4) else { return nil }
        let body = Int(length) - 8
        guard body > 0, inBounds(offset + 8, body) else { return nil }
        return Data(bytes: bytes.baseAddress! + start + offset + 8, count: body)
    }
}

extension UnsafeRawBufferPointer {
    func u32BE(at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        return UInt32(bigEndian: loadUnaligned(fromByteOffset: offset, as: UInt32.self))
    }

    func u64BE(at offset: Int) -> UInt64? {
        guard offset >= 0, offset + 8 <= count else { return nil }
        return UInt64(bigEndian: loadUnaligned(fromByteOffset: offset, as: UInt64.self))
    }
}

public enum SignatureError: Error, CustomStringConvertible {
    case unreadable(String, Int32)
    case notARegularFile(String)
    case notMachO(String)
    case malformed(String)

    public var description: String {
        switch self {
        case let .unreadable(path, code):
            return "cannot read \(path): \(String(cString: strerror(code)))"
        case let .notARegularFile(path):
            return "\(path) is not a regular file"
        case let .notMachO(path):
            return "\(path) is not a Mach-O file: its first four bytes are neither a Mach-O magic nor a fat header"
        case let .malformed(why):
            return "the file is malformed: \(why)"
        }
    }
}
