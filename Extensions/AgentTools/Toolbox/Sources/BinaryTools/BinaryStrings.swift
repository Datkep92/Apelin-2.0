// `binary_strings` — the printable runs in a file.

import Foundation
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

extension BinaryTools {
    /// One printable run: where it starts, how long it is, and its head as
    /// text.
    struct StringRun {
        var offset: Int
        var length: Int
        var text: String
    }

    static func strings(_ context: ToolCallContext) throws -> ToolOutput {
        let arguments = Arguments(context.arguments)
        let path = try arguments.file("path")
        let minimum = try minimumLength(arguments)
        let filter = arguments.optionalString("filter")
        let limit = try arguments.count("limit", default: defaultStringLimit, maximum: maximumStrings)
        let architecture = arguments.optionalString("architecture")
        try checkArchitecture(architecture)

        let file = try ByteFile(path: path)
        var lines: [String] = []
        var scanOffset = 0
        var scanSize = file.size
        var isMachO = false

        switch MachOImage.probe(file) {
        case .notMachO:
            lines.append("\(path) — \(Formats.bytes(file.size)), not a Mach-O; read as a plain file")
        case let .unsupported(reason):
            lines.append("\(path) — \(Formats.bytes(file.size)), a Mach-O that \(reason); read as a plain file")
        case let .image(slices):
            let slice = try MachOImage.choose(slices, architecture: architecture)
            isMachO = true
            scanOffset = slice.offset
            scanSize = slice.size
            var headline = "\(path) — \(Formats.bytes(file.size)), Mach-O"
            if slices.count > 1 {
                headline += " of \(slices.count) slices (\(MachOImage.names(slices)))"
            }
            headline += ", read the \(slice.architecture) slice at \(BinaryFormat.hexOffset(slice.offset))"
            headline += " (\(Formats.bytes(slice.size)))"
            lines.append(headline)
        }
        if let architecture, !isMachO {
            lines.append("architecture \(architecture) was not used: this file is not a Mach-O")
        }

        var scanner = StringsScanner(file: file, minimumLength: minimum, filter: filter, limit: limit)
        scanner.scan(offset: scanOffset, size: scanSize)

        var summary = "\(scanner.total) string(s) of at least \(minimum) characters"
        if let filter {
            summary += " containing \"\(filter)\""
        }
        lines.append(summary)
        if scanner.total == 0 {
            lines.append("nothing matched")
        } else {
            lines.append("showing the first \(scanner.runs.count) of them, in file order")
            lines.append(Output.table(
                scanner.runs.map { [BinaryFormat.hexOffset($0.offset), $0.text] },
                headers: ["offset", "string"]
            ))
            if scanner.total > scanner.runs.count {
                lines.append("… \(scanner.total - scanner.runs.count) more string(s) were cut by limit \(limit); raise limit to see them")
            }
        }
        return ToolOutput.text(Output.joined(lines))
    }

    /// Walk a window at a time, keeping the run of printable bytes that is open
    /// across the window's edge. A run is ended by any byte that is not
    /// printable, so a string that spans a window boundary is still one string.
    struct StringsScanner {
        let file: ByteFile
        let minimumLength: Int
        let filter: String?
        let limit: Int
        private(set) var total = 0
        private(set) var runs: [StringRun] = []
        private var pending: [UInt8] = []
        private var pendingStart = 0

        init(file: ByteFile, minimumLength: Int, filter: String?, limit: Int) {
            self.file = file
            self.minimumLength = minimumLength
            self.filter = filter
            self.limit = limit
        }

        mutating func scan(offset: Int, size: Int) {
            let window = 1 << 20
            pending = []
            pendingStart = 0
            var position = offset
            let end = offset + size
            while position < end {
                let chunk = file.read(at: position, count: min(window, end - position))
                if chunk.isEmpty { break }
                for (index, byte) in chunk.enumerated() {
                    if BinaryTools.isPrintable(byte) {
                        if pending.isEmpty { pendingStart = position + index }
                        pending.append(byte)
                    } else {
                        finishRun()
                    }
                }
                position += chunk.count
            }
            finishRun()
        }

        private mutating func finishRun() {
            guard pending.count >= minimumLength else {
                pending.removeAll(keepingCapacity: true)
                return
            }
            let length = pending.count
            let text = String(decoding: pending, as: UTF8.self)
            let matches = filter.map { text.lowercased().contains($0.lowercased()) } ?? true
            if matches {
                total += 1
                if runs.count < limit {
                    runs.append(StringRun(
                        offset: pendingStart,
                        length: length,
                        text: BinaryTools.shortened(text, showing: BinaryTools.maximumStringCharacters)
                    ))
                }
            }
            pending.removeAll(keepingCapacity: true)
        }
    }
}
