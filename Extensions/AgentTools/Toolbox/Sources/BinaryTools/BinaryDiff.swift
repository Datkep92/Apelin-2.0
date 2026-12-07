// `binary_diff` — whether two files are the same, and where they are not.

import Foundation
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

extension BinaryTools {
    /// A run of bytes that differ.
    struct ByteRange {
        var offset: Int
        var length: Int
    }

    static func diff(_ context: ToolCallContext) throws -> ToolOutput {
        let arguments = Arguments(context.arguments)
        let first = try arguments.file("first")
        let second = try arguments.file("second")
        let context = try contextBytes(arguments)
        let limit = try arguments.count("limit", default: defaultRunLimit, maximum: maximumRuns)

        let left = try ByteFile(path: first)
        let right = try ByteFile(path: second)

        var lines = [
            "\(first) — \(Formats.bytes(left.size))",
            "\(second) — \(Formats.bytes(right.size))",
        ]

        let shared = min(left.size, right.size)
        var differing = 0
        var runCount = 0
        var ranges: [ByteRange] = []
        var runStart = -1
        var runLength = 0

        func closeRun() {
            if ranges.count < limit {
                ranges.append(ByteRange(offset: runStart, length: runLength))
            }
            runCount += 1
            runStart = -1
            runLength = 0
        }

        let window = 1 << 20
        var position = 0
        while position < shared {
            let count = min(window, shared - position)
            let leftBytes = left.read(at: position, count: count)
            let rightBytes = right.read(at: position, count: count)
            let compared = min(leftBytes.count, rightBytes.count)
            if compared == 0 { break }
            for index in 0 ..< compared {
                if leftBytes[index] != rightBytes[index] {
                    differing += 1
                    if runStart < 0 { runStart = position + index }
                    runLength += 1
                } else if runStart >= 0 {
                    closeRun()
                }
            }
            position += compared
        }
        if runStart >= 0 { closeRun() }

        if differing == 0 && left.size == right.size {
            lines.append("identical: yes — all \(Formats.bytes(left.size)) are the same, byte for byte")
            return ToolOutput.text(Output.joined(lines))
        }

        lines.append("identical: no")
        lines.append("\(Formats.bytes(differing)) differ, in \(runCount) run(s)")
        if left.size == right.size {
            lines.append("both files are \(Formats.bytes(shared))")
        } else {
            lines.append(
                "the files are of different lengths, so only their first \(Formats.bytes(shared)) are compared;"
                    + " the extra \(Formats.bytes(abs(left.size - right.size))) of the longer one are not in that comparison"
            )
        }
        for range in ranges {
            lines.append(contentsOf: describe(range: range, context: context, left: left, right: right))
        }
        if runCount > ranges.count {
            lines.append("… \(runCount - ranges.count) more differing run(s) were cut by limit \(limit); raise limit to see them")
        }
        switch (MachOImage.probe(left), MachOImage.probe(right)) {
        case let (.image(leftSlices), .image(rightSlices)):
            guard let leftSlice = MachOImage.preferred(leftSlices),
                  let rightSlice = MachOImage.preferred(rightSlices)
            else { break }
            let leftNames = MachOImage.names(leftSlices)
            let rightNames = MachOImage.names(rightSlices)
            lines.append(leftNames == rightNames
                ? "architectures: both \(leftNames)"
                : "architectures: first \(leftNames), second \(rightNames) — different")
            lines.append(contentsOf: signatureComparison(
                MachOImage.signature(of: leftSlice, in: left),
                MachOImage.signature(of: rightSlice, in: right)
            ))
        default:
            lines.append("code signature: not compared — this is only read when both files are Mach-O")
        }
        return ToolOutput.text(Output.joined(lines))
    }

    /// One differing run, with a few bytes either side so the change can be
    /// placed. The bar separates the bytes that differ from the bytes that do
    /// not; the run is laid out whole only while it is short.
    static func describe(range: ByteRange, context: Int, left: ByteFile, right: ByteFile) -> [String] {
        let shown = min(range.length, maximumShownRunBytes)
        let start = max(0, range.offset - context)
        let prefix = range.offset - start
        let count = prefix + shown + context
        let leftBytes = left.read(at: start, count: count)
        let rightBytes = right.read(at: start, count: count)
        var lines = ["  at \(BinaryFormat.hexOffset(range.offset)) — \(range.length) byte(s) differ"]
        lines.append("    first:  " + BinaryFormat.hexBytes(leftBytes, differing: prefix ..< prefix + shown, marking: context > 0))
        lines.append("    second: " + BinaryFormat.hexBytes(rightBytes, differing: prefix ..< prefix + shown, marking: context > 0))
        if range.length > shown {
            lines.append("    (only the first \(shown) bytes of the run are laid out)")
        }
        return lines
    }

    /// What the two files say about their code signature, when both are Mach-O
    /// and a slice could be read on each side.
    static func signatureComparison(_ first: SliceSignature, _ second: SliceSignature) -> [String] {
        var lines: [String] = []
        if !first.hasSignature && !second.hasSignature {
            lines.append("code signature: neither file carries one")
            return lines
        }
        if !first.hasSignature || !second.hasSignature {
            lines.append("code signature: only the \(first.hasSignature ? "first" : "second") file carries one")
        } else if first.identifier == second.identifier {
            lines.append("code signature identifier: \(first.identifier ?? "(none)") — the same")
        } else {
            lines.append("code signature identifier: \(first.identifier ?? "(none)") vs \(second.identifier ?? "(none)") — different")
        }
        if first.hasSignature, second.hasSignature, first.isAdHoc != second.isAdHoc {
            lines.append("ad-hoc signing: only the \(first.isAdHoc ? "first" : "second") file")
        }
        if let note = first.entitlementNote ?? second.entitlementNote {
            lines.append("entitlements: not compared — \(note)")
            return lines
        }
        let left = first.entitlements ?? [:]
        let right = second.entitlements ?? [:]
        if left == right {
            lines.append(left.isEmpty ? "entitlements: none on either file" : "entitlements: the same \(left.count) key(s)")
            return lines
        }
        lines.append("entitlements: different")
        let onlyLeft = left.keys.filter { right[$0] == nil }.sorted()
        let onlyRight = right.keys.filter { left[$0] == nil }.sorted()
        let changed = left.keys.filter { right[$0] != nil && right[$0] != left[$0] }.sorted()
        if !onlyLeft.isEmpty {
            lines.append("  only in the first: \(onlyLeft.joined(separator: ", "))")
        }
        if !onlyRight.isEmpty {
            lines.append("  only in the second: \(onlyRight.joined(separator: ", "))")
        }
        for key in changed {
            lines.append("  \(key): \(left[key] ?? "") → \(right[key] ?? "")")
        }
        return lines
    }
}
