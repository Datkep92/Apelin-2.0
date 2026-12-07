import CoreGraphics
import Foundation
#if canImport(ApelintToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

/// One line of recognised text, as tesseract's tsv output groups it.
private struct RecognisedLine {
    let text: String
    let confidence: Double
}

/// `image_text`: the words in a picture, read by the device's own tesseract.
public let imageTextDescriptor = ToolDescriptor(
    name: "image_text",
    description: "Read the text in a screenshot, a photo of a page or any other picture, with the tesseract installed in the bootstrap, and answer the words it found. Reads only: nothing is written in the folder you name, and any temporary file it needs is removed before it answers. languages is a '+'-joined list such as vie+eng (the default: Vietnamese then English); a language the device's tesseract has no data for is refused, and the answer then lists the ones it has. region takes x, y, width and height in the source's own pixels — as image_info reports them — and reads only that part, which is the way to reach small text. confidence, from 0 to 100, also reports each line tesseract was less sure of than that, so a bad reading can be seen instead of trusted. Every picture tesseract cannot open itself, such as HEIC or WebP, is decoded into a temporary PNG first.",
    parameters: .object([
        "type": .string("object"),
        "additionalProperties": .bool(false),
        "properties": .object([
            "path": .object([
                "type": .string("string"),
                "minLength": .number(1),
                "description": .string("Absolute path of the picture to read.")
            ]),
            "languages": .object([
                "type": .string("string"),
                "minLength": .number(1),
                "description": .string("Languages for tesseract, '+'-joined: vie+eng by default. Each one must be data the device's tesseract has; the answer lists them when one is not.")
            ]),
            "region": .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "description": .string("Read only this rectangle, in the source's own pixels, from its top left corner. Small text in a large screenshot is far more often read correctly this way."),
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
            ]),
            "confidence": .object([
                "type": .string("number"),
                "minimum": .number(0),
                "maximum": .number(100),
                "description": .string("Report every line tesseract was less sure of than this, in percent. Left out, only the text is answered, and tesseract runs once instead of twice.")
            ])
        ]),
        "required": .array([.string("path")])
    ]),
    risk: .readOnly,
    timeoutSeconds: 120
)

public func runImageText(_ context: ToolCallContext) throws -> ToolOutput {
    let arguments = Arguments(context.arguments)
    let path = try arguments.file("path")
    let asked = arguments.optionalString("languages") ?? "vie+eng"
    let wanted = asked
        .split(whereSeparator: { $0 == "+" || $0 == "," || $0 == " " })
        .map(String.init)
        .filter { !$0.isEmpty }
    guard !wanted.isEmpty else {
        throw ToolFailure.invalidArguments("languages must name at least one language, such as vie+eng")
    }

    let tesseract = try Subprocess.require("tesseract")
    let listed = try Subprocess.run(tesseract, ["--list-langs"], timeout: 30)
    let installed = Set(
        (Formats.lines(of: listed.standardOutput) + Formats.lines(of: listed.standardError))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                !line.isEmpty && line.rangeOfCharacter(from: CharacterSet(charactersIn: " /\\\"():,.")) == nil
            }
    )
    guard !installed.isEmpty else {
        throw ToolFailure(
            "the device's tesseract has no language data at all, so it cannot read anything: \(listed.failureDescription)",
            code: .toolFailed
        )
    }
    let missing = wanted.filter { !installed.contains($0) }
    guard missing.isEmpty else {
        throw ToolFailure(
            "the device's tesseract has no data for \(missing.joined(separator: ", ")). It has \(installed.sorted().joined(separator: ", ")). Install that language's data into the bootstrap's tessdata folder, or ask for one of these.",
            code: .toolFailed
        )
    }
    let languageArgument = wanted.joined(separator: "+")

    let source = try ImageSupport.open(path)

    var temporary: [String] = []
    defer {
        for file in temporary {
            try? FileManager.default.removeItem(atPath: file)
        }
    }

    func temporaryPNG(of image: CGImage) throws -> String {
        let name = "apelin-image-text-\(UUID().uuidString).png"
        let target = (NSTemporaryDirectory() as NSString).appendingPathComponent(name)
        try ImageSupport.write(image, to: target, format: .png, quality: nil, orientation: 1)
        temporary.append(target)
        return target
    }

    // Leptonica, which tesseract reads pictures with, opens PNG, JPEG, TIFF, BMP
    // and GIF; anything else is decoded here and handed over as a PNG.
    let readable: Set<String> = ["jpeg", "png", "tiff", "gif", "bmp"]
    var input = path
    var inputNote = "the file itself"

    var crop: PixelRect?
    if let askedRegion = arguments.root["region"], !(askedRegion == .null) {
        let rect = try PixelRect(askedRegion, key: "region")
        try rect.checked(width: source.width, height: source.height, key: "region")
        crop = rect
    }

    if let crop {
        let image = try source.image()
        guard let cut = image.cropping(to: crop.rect) else {
            throw ToolFailure("this device could not cut \(crop.description) out of \(path)", code: .toolFailed)
        }
        input = try temporaryPNG(of: cut)
        inputNote = "a temporary PNG of \(crop.description) in \(ImageSupport.size(source.width, source.height)), removed before this answer"
    } else if !(source.format.map { readable.contains($0.rawValue) } ?? false) {
        let image = try source.image()
        input = try temporaryPNG(of: image)
        inputNote = "a temporary PNG made from the file, because tesseract does not open \(source.format?.name ?? source.uti) itself; removed before this answer"
    }

    let result = try Subprocess.run(tesseract, [input, "stdout", "-l", languageArgument], timeout: 100)
    guard result.succeeded else {
        throw ToolFailure("tesseract could not read \(path): \(result.failureDescription)", code: .toolFailed)
    }
    let text = result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)

    var lines: [String] = []
    lines.append("file: \(path)")
    lines.append("languages: \(wanted.joined(separator: ", "))")
    lines.append("read from: \(inputNote)")
    if text.isEmpty {
        lines.append("text: none — tesseract found no text in this picture. A small region around the text, or a larger source, is usually what makes it readable.")
    } else {
        let lineCount = Formats.lines(of: text).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        lines.append("text, \(text.count) character(s) in \(lineCount) line(s):")
        lines.append(Output.clamp(text))
    }

    if let askedConfidence = arguments.root["confidence"], !(askedConfidence == .null) {
        guard let threshold = askedConfidence.doubleValue, (0 ... 100).contains(threshold) else {
            throw ToolFailure.invalidArguments("confidence is a percentage: a number from 0 to 100")
        }
        let tsv = try Subprocess.run(tesseract, [input, "stdout", "-l", languageArgument, "tsv"], timeout: 100)
        guard tsv.succeeded else {
            throw ToolFailure("tesseract read the text but could not report how sure it was: \(tsv.failureDescription)", code: .toolFailed)
        }
        let recognised = recognisedLines(in: tsv.standardOutput)
        let unsure = recognised.filter { $0.confidence < threshold }
        if recognised.isEmpty {
            lines.append("confidence: tesseract found no line to be sure or unsure about")
        } else if unsure.isEmpty {
            lines.append("confidence: every one of the \(recognised.count) line(s) was read at \(format(threshold))% or better")
        } else {
            lines.append("\(unsure.count) of \(recognised.count) line(s) below \(format(threshold))% confidence, least sure first:")
            lines.append(Output.table(
                unsure.sorted { $0.confidence < $1.confidence }.map { ["\(format($0.confidence))%", $0.text] }
            ))
        }
    }

    return ToolOutput.text(Output.joined(lines))
}

private func format(_ number: Double) -> String {
    String(format: "%.0f", number)
}

/// tesseract's `tsv` output, one row per word, grouped into the lines it saw.
/// A word tesseract gave a negative confidence is one it did not really place.
private func recognisedLines(in tsv: String) -> [RecognisedLine] {
    var result: [RecognisedLine] = []
    var current: [String] = []
    var words: [(text: String, confidence: Double)] = []

    func finish() {
        defer { words = [] }
        guard !words.isEmpty else { return }
        result.append(RecognisedLine(
            text: words.map { $0.text }.joined(separator: " "),
            confidence: words.reduce(0.0) { $0 + $1.confidence } / Double(words.count)
        ))
    }

    for line in Formats.lines(of: tsv).dropFirst() {
        let columns = line.components(separatedBy: "\t")
        // level page_num block_num par_num line_num word_num left top width height conf text
        guard columns.count >= 12, columns[0] == "5", let confidence = Double(columns[10]) else { continue }
        let key = Array(columns[1 ... 4])
        if key != current {
            finish()
            current = key
        }
        if confidence >= 0 {
            let word = columns[11].trimmingCharacters(in: .whitespacesAndNewlines)
            if !word.isEmpty {
                words.append((word, confidence))
            }
        }
    }
    finish()
    return result
}