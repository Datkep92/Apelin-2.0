import Foundation
#if canImport(ApelintToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

/// The size Apelin's own `AppIcon.appiconset` holds: one 1024 × 1024 render per
/// variant, which iOS scales down itself.
private let standardIconSize = 1024

/// A file this tool wrote, for the answer.
private struct IconWrite {
    let path: String
    let pixels: Int
    let bytes: Int
}

/// `app_icon`: an app's icon set, rendered from the pictures that are the icon.
public let appIconDescriptor = ToolDescriptor(
    name: "app_icon",
    description: "Write an app icon set (an AppIcon.appiconset, and optionally the small AppIconMark it is shown with inside the app) from square source renders. Each variant is written only when its source is given: source_any is required, source_dark and source_tinted are not, and a variant without a source keeps whatever file is already there. The defaults match Apelin's own icon set — one 1024 × 1024 JPEG per variant — and sizes asks for other pixel sizes as well; a size larger than a source is refused rather than stretched. Output is always JPEG, named AppIcon.jpg, AppIcon-dark.jpg, AppIcon-tinted.jpg (with -<size> before .jpg for a size other than 1024), because an Icon Composer source has no alpha and a JPEG is a fraction of the size. mark names a folder for the small in-app icon: mark-light and (with source_dark) mark-dark at 1×, 2× and 3× of 88 pt. The answer lists every file written, and every file of the set left as it was.",
    parameters: .object([
        "type": .string("object"),
        "additionalProperties": .bool(false),
        "properties": .object([
            "directory": .object([
                "type": .string("string"),
                "minLength": .number(1),
                "description": .string("Absolute path of the folder to write the icon set into — the app target's Assets.xcassets/AppIcon.appiconset. It must already exist; the files in it other than this tool's own are left alone.")
            ]),
            "source_any": .object([
                "type": .string("string"),
                "minLength": .number(1),
                "description": .string("Absolute path of the square picture the icon is drawn from — the any (light) render of the Icon Composer source. Required: it is the one variant an icon set cannot do without.")
            ]),
            "source_dark": .object([
                "type": .string("string"),
                "minLength": .number(1),
                "description": .string("Absolute path of the square picture for the dark appearance. Left out, no dark variant is written.")
            ]),
            "source_tinted": .object([
                "type": .string("string"),
                "minLength": .number(1),
                "description": .string("Absolute path of the square picture for the tinted appearance. Left out, no tinted variant is written.")
            ]),
            "sizes": .object([
                "type": .string("array"),
                "maxItems": .number(40),
                "description": .string("Pixel sizes of each side to write, such as [1024] or [1024, 180, 120]. Left out, 1024 alone, which is what Apelin's own app icon set holds."),
                "items": .object([
                    "type": .string("integer"),
                    "minimum": .number(16),
                    "maximum": .number(4096)
                ])
            ]),
            "mark": .object([
                "type": .string("string"),
                "minLength": .number(1),
                "description": .string("Absolute path of the folder to write the small in-app icon into — the AppIconMark.imageset. It must already exist. Left out, no mark is written. The mark is 88 pt, so 88, 176 and 264 pixels.")
            ])
        ]),
        "required": .array([.string("directory"), .string("source_any")])
    ]),
    risk: .system,
    timeoutSeconds: 60
)

public func runAppIcon(_ context: ToolCallContext) throws -> ToolOutput {
    let arguments = Arguments(context.arguments)
    let directory = try arguments.directory("directory")
    let anyPath = try arguments.file("source_any")

    func optionalFile(_ key: String) throws -> String? {
        guard arguments.optionalString(key) != nil else { return nil }
        return try arguments.file(key)
    }

    let darkPath = try optionalFile("source_dark")
    let tintedPath = try optionalFile("source_tinted")
    let markDirectory = arguments.optionalString("mark") != nil ? try arguments.directory("mark") : nil

    var sizes = (arguments.root["sizes"]?.arrayValue ?? []).compactMap { $0.intValue }
    if sizes.isEmpty {
        sizes = [standardIconSize]
    }
    sizes = Array(Set(sizes)).sorted()
    for size in sizes where size < 16 || size > 4096 {
        throw ToolFailure.invalidArguments("\(size) is not an icon size this tool writes; each side must be between 16 and 4096 pixels")
    }

    let variants: [(title: String, base: String, path: String?)] = [
        ("any", "AppIcon", anyPath),
        ("dark", "AppIcon-dark", darkPath),
        ("tinted", "AppIcon-tinted", tintedPath)
    ]

    func folder(_ name: String, in root: String) -> String {
        (root as NSString).appendingPathComponent(name)
    }

    var written: [IconWrite] = []
    var sources: [(title: String, path: String, pixels: Int)] = []
    let largest = sizes.max() ?? standardIconSize

    for variant in variants {
        guard let path = variant.path else { continue }
        let source = try ImageSupport.open(path)
        guard source.width == source.height else {
            throw ToolFailure.invalidArguments(
                "\(path) is \(ImageSupport.size(source.width, source.height)); an icon source has to be square, so that every size of it is the same shape"
            )
        }
        guard largest <= source.width else {
            throw ToolFailure.invalidArguments(
                "\(variant.title) is \(source.width) pixels a side and \(largest) was asked for; this tool never enlarges a picture, so ask for \(source.width) or less"
            )
        }
        sources.append((variant.title, path, source.width))

        let picture = try source.image()
        for size in sizes {
            let name = size == standardIconSize ? "\(variant.base).jpg" : "\(variant.base)-\(size).jpg"
            let target = folder(name, in: directory)
            let resized = size == source.width
                ? picture
                : try ImageSupport.scaled(picture, width: size, height: size, background: ImageSupport.white())
            try ImageSupport.write(resized, to: target, format: .jpeg, quality: nil, orientation: 1)
            written.append(IconWrite(path: target, pixels: size, bytes: (try? Paths.byteCount(target)) ?? 0))
        }
    }

    var markWritten: [IconWrite] = []
    if let markDirectory {
        // 88 pt is the size the app draws its own mark at, so 1×, 2× and 3× are
        // the three screens a phone or a pad has.
        let scales = [(name: "1x", points: 88), (name: "2x", points: 176), (name: "3x", points: 264)]
        let markSources: [(name: String, path: String)] = [
            ("light", anyPath)
        ] + (darkPath.map { [("dark", $0)] } ?? [])

        for mark in markSources {
            let source = try ImageSupport.open(mark.path)
            guard source.width == source.height, source.width >= 264 else {
                throw ToolFailure.invalidArguments(
                    "the mark is 264 pixels a side at 3×, and \(mark.path) is \(ImageSupport.size(source.width, source.height)); it has to be square and at least 264 a side"
                )
            }
            let picture = try source.image()
            for scale in scales {
                let target = folder("mark-\(mark.name)@\(scale.name).jpg", in: markDirectory)
                let resized = scale.points == source.width
                    ? picture
                    : try ImageSupport.scaled(picture, width: scale.points, height: scale.points, background: ImageSupport.white())
                try ImageSupport.write(resized, to: target, format: .jpeg, quality: nil, orientation: 1)
                markWritten.append(IconWrite(path: target, pixels: scale.points, bytes: (try? Paths.byteCount(target)) ?? 0))
            }
        }
    }

    var lines: [String] = []
    for variant in variants {
        if let source = sources.first(where: { $0.title == variant.title }) {
            lines.append("\(variant.title): \(source.path) — \(source.pixels) pixels a side")
        } else {
            lines.append("\(variant.title): no source was given, so no \(variant.title) file was written")
        }
    }
    lines.append(
        sizes.count == 1 && sizes[0] == standardIconSize
            ? "sizes: 1024, which is all Apelin's own app icon set holds — iOS scales it down itself"
            : "sizes: \(sizes.map(String.init).joined(separator: ", ")) pixels a side"
    )
    lines.append("folder: \(directory)")

    lines.append("wrote \(written.count) file(s):")
    lines.append(Output.table(written.map { [$0.path, "\($0.pixels) × \($0.pixels)", Formats.bytes($0.bytes)] }))

    if let markDirectory {
        lines.append("mark: \(markDirectory) — 88 pt at 1×, 2× and 3×")
        lines.append("wrote \(markWritten.count) mark file(s):")
        lines.append(Output.table(markWritten.map { [$0.path, "\($0.pixels) × \($0.pixels)", Formats.bytes($0.bytes)] }))
    }

    func untouched(in root: String, of ours: [IconWrite]) -> [String] {
        let mine = Set(ours.map(\.path))
        let present = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        return present
            .filter { $0.hasPrefix("AppIcon") || $0.hasPrefix("mark-") }
            .map { folder($0, in: root) }
            .filter { !mine.contains($0) }
            .sorted()
    }

    let leftOver = untouched(in: directory, of: written)
    if !leftOver.isEmpty {
        lines.append("left as it was, \(leftOver.count) file(s) of the set with no source this time:")
        lines.append(Output.table(leftOver.map { [$0] }))
    }
    if let markDirectory {
        let markLeftOver = untouched(in: markDirectory, of: markWritten)
        if !markLeftOver.isEmpty {
            lines.append("left as it was in the mark folder, \(markLeftOver.count) file(s):")
            lines.append(Output.table(markLeftOver.map { [$0] }))
        }
    }
    return ToolOutput.text(Output.joined(lines))
}