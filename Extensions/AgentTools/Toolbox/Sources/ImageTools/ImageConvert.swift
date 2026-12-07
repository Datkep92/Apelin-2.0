import Foundation
#if canImport(ApelintToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

/// `image_convert`: one picture in, one picture out — cropped, scaled, and
/// written in a named format.
public let imageConvertDescriptor = ToolDescriptor(
    name: "image_convert",
    description: "Write one image as one new file, cropping, scaling and changing its format. Give output, which must not exist yet: this tool never overwrites a file, its own input included. Scale with scale, or with width and height (a single one keeps the picture's proportions); it never enlarges, so a target larger than the source is refused rather than stretched. crop takes x, y, width and height in the source's own pixels, as image_info reports them, and is taken first, so width and height size the crop. quality 0–1 applies to a lossy format and is ignored by a lossless one; without format the output's own name decides, and then the source's format. The answer names what was written, the size and format before and after, and how many bytes the file gained or lost.",
    parameters: .object([
        "type": .string("object"),
        "additionalProperties": .bool(false),
        "properties": .object([
            "path": .object([
                "type": .string("string"),
                "minLength": .number(1),
                "description": .string("Absolute path to the image to read. It is only ever read.")
            ]),
            "output": .object([
                "type": .string("string"),
                "minLength": .number(1),
                "description": .string("Absolute path of the file to write. It must not exist, and its folder must be there already. This tool writes exactly this one file and touches nothing else.")
            ]),
            "width": .object([
                "type": .string("integer"),
                "minimum": .number(1),
                "maximum": .number(20000),
                "description": .string("Width in pixels. With height, the exact size; alone, the height follows to keep the proportions.")
            ]),
            "height": .object([
                "type": .string("integer"),
                "minimum": .number(1),
                "maximum": .number(20000),
                "description": .string("Height in pixels. With width, the exact size; alone, the width follows to keep the proportions.")
            ]),
            "scale": .object([
                "type": .string("number"),
                "minimum": .number(0.01),
                "maximum": .number(8),
                "description": .string("Multiply the size by this. 0.5 halves it. Cannot be given with width or height. Above 1 is refused: this tool never enlarges.")
            ]),
            "format": .object([
                "type": .string("string"),
                "description": .string("jpeg, png, tiff, gif, heic, bmp or webp. Left out, the output's own name decides, and failing that the source keeps its format.")
            ]),
            "quality": .object([
                "type": .string("number"),
                "minimum": .number(0),
                "maximum": .number(1),
                "description": .string("0–1 for a lossy format such as jpeg, 1 keeping the most detail. Ignored by a lossless format. Left out, ImageIO's own default is used.")
            ]),
            "crop": .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "description": .string("A rectangle in the source's own pixels, taken out before any scaling and before width and height are applied. Its origin is the top left corner of the file as stored; with an orientation other than 1, run image_info first, because a quarter-turned file's pixels are not what the picture looks like."),
                "properties": .object([
                    "x": .object([
                        "type": .string("integer"),
                        "minimum": .number(0),
                        "description": .string("Distance in pixels from the left edge.")
                    ]),
                    "y": .object([
                        "type": .string("integer"),
                        "minimum": .number(0),
                        "description": .string("Distance in pixels from the top edge.")
                    ]),
                    "width": .object([
                        "type": .string("integer"),
                        "minimum": .number(1),
                        "description": .string("Width of the rectangle in pixels.")
                    ]),
                    "height": .object([
                        "type": .string("integer"),
                        "minimum": .number(1),
                        "description": .string("Height of the rectangle in pixels.")
                    ])
                ]),
                "required": .array([.string("x"), .string("y"), .string("width"), .string("height")])
            ])
        ]),
        "required": .array([.string("path"), .string("output")])
    ]),
    risk: .system,
    timeoutSeconds: 60
)

public func runImageConvert(_ context: ToolCallContext) throws -> ToolOutput {
    let arguments = Arguments(context.arguments)
    let path = try arguments.file("path")
    let output = try ImageSupport.writablePath(try arguments.string("output"), key: "output", replacing: false)
    let source = try ImageSupport.open(path)
    let format = try ImageSupport.formatFor(output: output, asked: arguments.optionalString("format"), source: source)

    var quality: Double?
    if let asked = arguments.root["quality"], !(asked == .null) {
        guard let value = asked.doubleValue else {
            throw ToolFailure.invalidArguments("quality must be a number between 0 and 1")
        }
        guard (0 ... 1).contains(value) else {
            throw ToolFailure.invalidArguments("quality must be between 0 and 1, where 1 keeps the most detail")
        }
        quality = value
    }

    var crop: PixelRect?
    if let asked = arguments.root["crop"], !(asked == .null) {
        let rect = try PixelRect(asked, key: "crop")
        try rect.checked(width: source.width, height: source.height, key: "crop")
        crop = rect
    }

    let baseWidth = crop?.width ?? source.width
    let baseHeight = crop?.height ?? source.height
    let askedWidth = arguments.optionalInteger("width")
    let askedHeight = arguments.optionalInteger("height")
    let askedScale = arguments.root["scale"]?.doubleValue

    if askedScale != nil, askedWidth != nil || askedHeight != nil {
        throw ToolFailure.invalidArguments("give either scale or width and height, not both: scale multiplies what is there, while width and height set the size")
    }

    var targetWidth = baseWidth
    var targetHeight = baseHeight
    if let scale = askedScale {
        guard scale > 0, scale <= 8 else {
            throw ToolFailure.invalidArguments("scale must be greater than 0 and at most 8")
        }
        targetWidth = max(1, Int((Double(baseWidth) * scale).rounded()))
        targetHeight = max(1, Int((Double(baseHeight) * scale).rounded()))
    } else if let width = askedWidth, let height = askedHeight {
        targetWidth = width
        targetHeight = height
    } else if let width = askedWidth {
        targetWidth = width
        targetHeight = max(1, Int((Double(baseHeight) * Double(width) / Double(baseWidth)).rounded()))
    } else if let height = askedHeight {
        targetHeight = height
        targetWidth = max(1, Int((Double(baseWidth) * Double(height) / Double(baseHeight)).rounded()))
    }

    guard targetWidth >= 1, targetHeight >= 1, targetWidth <= 20000, targetHeight <= 20000 else {
        throw ToolFailure.invalidArguments("\(ImageSupport.size(targetWidth, targetHeight)) is not a size this tool will write; each side must be between 1 and 20000 pixels")
    }
    guard targetWidth <= baseWidth, targetHeight <= baseHeight else {
        let cropped = crop == nil ? "" : " after the crop"
        throw ToolFailure.invalidArguments(
            "this tool never enlarges: the source is \(ImageSupport.size(baseWidth, baseHeight))\(cropped), and \(ImageSupport.size(targetWidth, targetHeight)) was asked for"
        )
    }

    var picture = try source.image()
    if let crop {
        guard let cut = picture.cropping(to: crop.rect) else {
            throw ToolFailure("this device could not cut \(crop.description) out of \(path)", code: .toolFailed)
        }
        picture = cut
    }
    if targetWidth != picture.width || targetHeight != picture.height {
        picture = try ImageSupport.scaled(
            picture,
            width: targetWidth,
            height: targetHeight,
            background: format.isOpaque ? ImageSupport.white() : nil
        )
    }

    try ImageSupport.write(picture, to: output, format: format, quality: quality, orientation: source.orientation)

    let writtenBytes = (try? Paths.byteCount(output)) ?? 0
    let delta = writtenBytes - source.byteCount

    var lines: [String] = []
    lines.append("wrote: \(output)")
    lines.append("source: \(path)")
    lines.append("pixels: \(ImageSupport.size(baseWidth, baseHeight)) → \(ImageSupport.size(targetWidth, targetHeight))")
    lines.append("format: \(source.format?.name ?? source.uti) → \(format.name)")
    lines.append(
        "byte size: \(Formats.bytes(source.byteCount)) (\(source.byteCount) bytes) → \(Formats.bytes(writtenBytes)) (\(writtenBytes) bytes), \(delta >= 0 ? "+" : "-")\(Formats.bytes(abs(delta)))"
    )
    if let crop {
        lines.append("crop: \(crop.description) taken out of \(ImageSupport.size(source.width, source.height))")
    }
    if let quality {
        lines.append(
            format.isLossy
                ? "quality: \(quality)"
                : "quality: \(quality) was given but \(format.name) is lossless, so it changed nothing"
        )
    }
    if source.orientation > 1 {
        lines.append("orientation: \(source.orientation) (\(ImageSupport.orientationName(source.orientation))), carried into the output so it looks as the source did")
    }
    if format.isOpaque, source.hasAlpha {
        lines.append("alpha: the source has one and \(format.name) has none, so transparent pixels were laid on white")
    }
    lines.append("nothing else was written or changed: this call made exactly one file.")
    return ToolOutput.text(Output.joined(lines))
}