// Just enough Mach-O to answer two questions: which slice of a fat file to
// read, and whether two slices carry the same code signature and the same
// entitlements.
//
// This is the same reader the disassembler uses, written again rather than
// shared: the build script compiles each tool from its own sources, so a tool
// never pulls the other one in (FORMAT.md).
//
// It never throws on a file it cannot read. A file that is not a Mach-O is an
// answer, not a failure: the caller says so and falls back to reading it as
// plain bytes.

import Foundation
import Darwin
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

/// One slice of a Mach-O file, and where its bytes are.
struct MachOSliceRange {
    var architecture: String
    var offset: Int
    var size: Int
}

/// What a slice of the code signature says, as far as it can be read here.
struct SliceSignature {
    var hasSignature = false
    var identifier: String?
    var isAdHoc = false
    var entitlements: [String: String]?
    /// Why the entitlements could not be read, when they could not.
    var entitlementNote: String?
}

enum MachOImage {
    static let fatMagic: UInt32 = 0xcafebabe
    static let fatMagicSwapped: UInt32 = 0xbebafeca
    static let fatMagic64: UInt32 = 0xcafebabf
    static let fatMagic64Swapped: UInt32 = 0xbfbafeca
    static let magic32: UInt32 = 0xfeedface
    static let magic64: UInt32 = 0xfeedfacf
    static let magic32Swapped: UInt32 = 0xcefaedfe
    static let magic64Swapped: UInt32 = 0xcffaedfe

    static let cputypeArm64: UInt32 = 0x0100_000c
    static let cpusubtypeArm64e: UInt32 = 2
    static let cputypeX86_64: UInt32 = 0x0100_0007

    static let defaultArchitectureOrder = ["arm64e", "arm64", "x86_64"]

    // MARK: - What the file is

    enum Probe {
        case notMachO
        case unsupported(String)
        case image([MachOSliceRange])
    }

    /// `probe` reads the head of the file only: 4 KB is enough for a thin
    /// header or a fat one with a handful of slices, and a fat file with more
    /// slices than fit is read again with a window sized to its table.
    static func probe(_ file: ByteFile) -> Probe {
        guard file.size >= 4 else { return .notMachO }
        let head = file.read(at: 0, count: min(file.size, 4096))
        guard let magic = beU32(head, 0) else { return .notMachO }
        switch magic {
        case fatMagic, fatMagicSwapped:
            return fat(file, head: head)
        case fatMagic64, fatMagic64Swapped:
            return .unsupported(String(format: "its fat header is 64-bit (magic 0x%08x), which this reader does not take", magic))
        case magic32, magic32Swapped, magic64, magic64Swapped:
            let swapped = magic == magic32Swapped || magic == magic64Swapped
            guard let cputype = u32(head, 4, swapped: swapped), let subtype = u32(head, 8, swapped: swapped) else {
                return .unsupported("its header is shorter than a Mach-O header")
            }
            let architecture = name(cputype: cputype, subtype: subtype) ?? String(format: "cputype 0x%08x", cputype)
            return .image([MachOSliceRange(architecture: architecture, offset: 0, size: file.size)])
        default:
            return .notMachO
        }
    }

    private static func fat(_ file: ByteFile, head: [UInt8]) -> Probe {
        // A fat header is written big-endian; `swapped` says this one is the
        // other way round, so every field read below is turned back.
        let swapped = beU32(head, 0) == fatMagicSwapped
        guard let rawCount = beU32(head, 4) else {
            return .unsupported("its fat header is shorter than a fat header")
        }
        let count = Int(swapped ? rawCount.byteSwapped : rawCount)
        guard count > 0, count <= 1024 else {
            return .unsupported("its fat header claims \(count) slices, which is not a number this reader will believe")
        }
        let stride = 20
        let needed = 8 + count * stride
        var bytes = head
        if needed > bytes.count {
            guard file.size >= needed else {
                return .unsupported("its slice table runs past the end of the file")
            }
            bytes = file.read(at: 0, count: needed)
        }
        var slices: [MachOSliceRange] = []
        for index in 0 ..< count {
            let entry = 8 + index * stride
            guard let rawType = beU32(bytes, entry), let rawSubtype = beU32(bytes, entry + 4),
                  let rawOffset = beU32(bytes, entry + 8), let rawSize = beU32(bytes, entry + 12)
            else { return .unsupported("its slice table is cut short") }
            let cputype = swapped ? rawType.byteSwapped : rawType
            let cpusubtype = swapped ? rawSubtype.byteSwapped : rawSubtype
            let offset = Int(swapped ? rawOffset.byteSwapped : rawOffset)
            let size = Int(swapped ? rawSize.byteSwapped : rawSize)
            guard offset >= 0, size > 0, UInt64(offset) + UInt64(size) <= UInt64(file.size) else {
                return .unsupported("a slice in its table runs past the end of the file")
            }
            slices.append(MachOSliceRange(
                architecture: name(cputype: cputype, subtype: cpusubtype) ?? String(format: "cputype 0x%08x", cputype),
                offset: offset,
                size: size
            ))
        }
        guard !slices.isEmpty else { return .unsupported("its fat header names no slices") }
        return .image(slices)
    }

    static func name(cputype: UInt32, subtype: UInt32) -> String? {
        switch cputype {
        case cputypeArm64:
            // The arm64e subtype bit is the pointer-authentication ABI; a
            // kernel-only or library variant keeps the same name here.
            return subtype == cpusubtypeArm64e ? "arm64e" : "arm64"
        case cputypeX86_64:
            return "x86_64"
        default:
            return nil
        }
    }

    static func names(_ slices: [MachOSliceRange]) -> String {
        slices.isEmpty ? "none" : slices.map(\.architecture).joined(separator: ", ")
    }

    /// arm64e, then arm64, then the first slice there is.
    static func preferred(_ slices: [MachOSliceRange]) -> MachOSliceRange? {
        for wanted in defaultArchitectureOrder where wanted != "x86_64" {
            if let match = slices.first(where: { $0.architecture == wanted }) { return match }
        }
        return slices.first
    }

    static func choose(_ slices: [MachOSliceRange], architecture: String?) throws -> MachOSliceRange {
        guard let architecture else {
            guard let slice = preferred(slices) else {
                throw ToolFailure.invalidArguments("this file holds no Mach-O slice to read")
            }
            return slice
        }
        guard let match = slices.first(where: { $0.architecture == architecture }) else {
            throw ToolFailure.invalidArguments("there is no \(architecture) slice in this file; it holds \(names(slices))")
        }
        return match
    }

    // MARK: - The code signature

    static let codeSignatureMagic: UInt32 = 0xfade0cc0
    static let blobMagic: UInt32 = 0xfade0b01
    static let entitlementsMagic: UInt32 = 0xfade7171

    /// Read `LC_CODE_SIGNATURE` out of the slice's load commands.
    static func codeSignatureRange(of slice: MachOSliceRange, in file: ByteFile) -> (offset: Int, size: Int)? {
        let headerSize = 32
        guard slice.size >= headerSize else { return nil }
        let head = file.read(at: slice.offset, count: headerSize)
        guard let rawMagic = beU32(head, 0) else { return nil }
        let swapped: Bool
        switch rawMagic {
        case magic64, magic32:
            swapped = false
        case magic64Swapped, magic32Swapped:
            swapped = true
        default:
            return nil
        }
        guard let rawCommandBytes = u32(head, 20, swapped: swapped), rawCommandBytes > 0, rawCommandBytes <= 64 << 20 else { return nil }
        let available = slice.size - headerSize
        let commands = file.read(at: slice.offset + headerSize, count: min(available, Int(rawCommandBytes)))
        var position = 0
        while position + 8 <= commands.count {
            guard let rawCommand = u32(commands, position, swapped: swapped),
                  let rawSize = u32(commands, position + 4, swapped: swapped)
            else { break }
            let command = rawCommand & 0x7fff_ffff
            let size = Int(rawSize)
            if command == 0x1d { // LC_CODE_SIGNATURE
                guard size >= 16,
                      let rawOffset = u32(commands, position + 8, swapped: swapped),
                      let rawLength = u32(commands, position + 12, swapped: swapped)
                else { return nil }
                let offset = Int(rawOffset) + slice.offset
                let length = Int(rawLength)
                guard offset >= 0, length > 0, UInt64(offset) + UInt64(length) <= UInt64(file.size) else { return nil }
                return (offset, length)
            }
            if size <= 0 { break }
            position += size
        }
        return nil
    }

    /// The code signature is a SuperBlob, and every field in it is written
    /// big-endian whatever the file's own order is.
    static func signature(of slice: MachOSliceRange, in file: ByteFile) -> SliceSignature {
        var result = SliceSignature()
        guard let range = codeSignatureRange(of: slice, in: file), range.size >= 20 else { return result }
        let head = file.read(at: range.offset, count: 12)
        guard let rawMagic = beU32(head, 0), rawMagic == codeSignatureMagic,
              let rawLength = beU32(head, 4), let rawCount = beU32(head, 8)
        else { return result }
        result.hasSignature = true
        let length = min(range.size, Int(rawLength))
        let count = Int(rawCount)
        guard count > 0, count <= 4096, length >= 12 + count * 8 else {
            result.entitlementNote = "its code signature index is not a number this reader will believe"
            return result
        }
        let index = file.read(at: range.offset + 12, count: count * 8)
        for slot in 0 ..< count {
            let entry = slot * 8
            guard let rawType = beU32(index, entry), let rawOffset = beU32(index, entry + 4) else { break }
            let type = Int(rawType)
            let offset = Int(rawOffset)
            guard offset >= 12, offset + 8 <= length else { continue }
            switch type {
            case 0: // CSSLOT_CODEDIRECTORY: the flags and where the identifier is
                let directory = file.read(at: range.offset + offset, count: min(64, length - offset))
                if let rawFlags = beU32(directory, 12) {
                    result.isAdHoc = (rawFlags & 0x2) != 0
                }
                if let rawIdentifier = beU32(directory, 20) {
                    let identifierOffset = Int(rawIdentifier)
                    if identifierOffset > 0, identifierOffset < length - offset {
                        let text = file.read(
                            at: range.offset + offset + identifierOffset,
                            count: min(1024, length - offset - identifierOffset)
                        )
                        result.identifier = nullTerminated(text)
                    }
                }
            case 5: // CSSLOT_ENTITLEMENTS
                result.entitlements = entitlements(at: range.offset + offset, in: file)
                if result.entitlements == nil {
                    result.entitlementNote = "its entitlements blob could not be read"
                }
            default:
                break
            }
        }
        return result
    }

    static func entitlements(at offset: Int, in file: ByteFile) -> [String: String]? {
        guard let header = beU32(file.read(at: offset, count: 8), 0) else { return nil }
        guard header == entitlementsMagic || header == blobMagic else { return nil }
        guard let rawLength = beU32(file.read(at: offset + 4, count: 4), 0) else { return nil }
        let length = Int(rawLength)
        guard length > 8, length <= 1 << 20 else { return nil }
        var payload = file.read(at: offset + 8, count: length - 8)
        // The XML blob is sometimes written with a trailing NUL.
        while let last = payload.last, last == 0 { payload.removeLast() }
        guard !payload.isEmpty else { return nil }
        let data = Data(payload)
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dictionary = plist as? [String: Any]
        else { return nil }
        var result: [String: String] = [:]
        for (key, value) in dictionary {
            // A value is written as it is, and a nested one as JSON, so the
            // answer stays short and comparable.
            if let text = value as? String {
                result[key] = "\"\(text)\""
            } else if let flag = value as? Bool {
                result[key] = flag ? "true" : "false"
            } else if let number = value as? NSNumber {
                result[key] = number.stringValue
            } else if let array = value as? [Any] {
                result[key] = "[\(array.count) item(s)]"
            } else if let dictionary = value as? [String: Any] {
                result[key] = "{\(dictionary.count) key(s)}"
            } else {
                result[key] = "\(value)"
            }
        }
        return result
    }

    // MARK: - Bytes

    static func beU32(_ bytes: [UInt8], _ offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= bytes.count else { return nil }
        return (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    /// The same, in the order the file itself is written in: `swapped` comes
    /// from the file's own magic, so a little-endian Mach-O — every one on
    /// this device — reads back the numbers it means.
    static func u32(_ bytes: [UInt8], _ offset: Int, swapped: Bool) -> UInt32? {
        guard let value = beU32(bytes, offset) else { return nil }
        return swapped ? value.byteSwapped : value
    }

    static func nullTerminated(_ bytes: [UInt8]) -> String? {
        guard let end = bytes.firstIndex(of: 0) else {
            let text = String(decoding: bytes, as: UTF8.self)
            return text.isEmpty ? nil : text
        }
        guard end > 0 else { return nil }
        return String(decoding: bytes[0 ..< end], as: UTF8.self)
    }
}
