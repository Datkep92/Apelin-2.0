import Foundation
#if canImport(ApelintToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

/// `image_info`: what a picture is, without changing it.
public let imageInfoDescriptor = ToolDescriptor(
    name: "image_info",
    description: "Report what an image file is: its pixel size, colour model, whether it carries an alpha channel, its format, its EXIF orientation, its colour profile if any, and how many bytes it takes. Reads only — nothing is written and the file is never changed. Call it before image_convert or image_text to know what the source is: a crop is given in the pixels this call reports, and an orientation other than 1 means the file's pixels are not the picture's upright shape.",
    parameters: .object([
        "type": .string("object"),
        "additionalProperties": .bool(false),
        "properties": .object([
            "path": .object([
                "type": .string("string"),
                "minLength": .number(1),
                "description": .string("Absolute path to the image file to inspect.")
            ])
        ]),
        "required": .array([.string("path")])
    ]),
    risk: .readOnly,
    timeoutSeconds: 30
)

public func runImageInfo(_ context: ToolCallContext) throws -> ToolOutput {
    let arguments = Arguments(context.arguments)
    let path = try arguments.file("path")
    let opened = try ImageSupport.open(path)

    func number(_ value: Double) -> String {
        String(format: "%g", value)
    }

    var lines: [String] = []
    lines.append("file: \(path)")
    lines.append("format: \(opened.format.map { "\($0.name) (\($0.uti))" } ?? "not one of the formats this tool knows (\(opened.uti))")")
    lines.append("pixels: \(ImageSupport.size(opened.width, opened.height))")
    lines.append("colour model: \(opened.colorModel ?? "unstated")")
    lines.append("alpha: \(opened.hasAlpha ? "yes" : "no")")
    lines.append("orientation: \(opened.orientation) (\(ImageSupport.orientationName(opened.orientation)))")
    if (5 ... 8).contains(opened.orientation) {
        lines.append("upright: \(ImageSupport.size(opened.height, opened.width)) — the pixels above are the file's own, which EXIF turns a quarter turn")
    }
    if let depth = opened.depth {
        lines.append("depth: \(depth) bit(s) per channel")
    }
    if let profile = opened.profile {
        lines.append("colour profile: \(profile)")
    }
    if let dpi = opened.dpi {
        lines.append("resolution: \(number(dpi.width)) × \(number(dpi.height)) dpi")
    }
    if opened.imageCount > 1 {
        lines.append("frames: \(opened.imageCount) — the first is the one reported here, and the only one the other image tools act on")
    }
    lines.append("byte size: \(Formats.bytes(opened.byteCount)) (\(opened.byteCount) bytes)")
    return ToolOutput.text(Output.joined(lines))
}