import CoreGraphics
import Foundation
import ImageIO
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

/// What the four image tools share: opening an image the way ImageIO sees it,
/// cropping and scaling it, and writing it back in a named format. CoreGraphics
/// and ImageIO only — no third-party library, and no `Process`.
public enum ImageSupport {
    /// A format this tool can write. `uti` is what ImageIO is given; the
    /// device decides whether it can actually encode it, and says so when it
    /// cannot.
    public enum Format: String, CaseIterable, Sendable {
        case jpeg
        case png
        case tiff
        case gif
        case heic
        case bmp
        case webp

        public var uti: String {
            switch self {
            case .jpeg: "public.jpeg"
            case .png: "public.png"
            case .tiff: "public.tiff"
            case .gif: "com.compuserve.gif"
            case .heic: "public.heic"
            case .bmp: "com.microsoft.bmp"
            case .webp: "org.webmproject.webp"
            }
        }

        public var name: String {
            switch self {
            case .jpeg: "JPEG"
            case .png: "PNG"
            case .tiff: "TIFF"
            case .gif: "GIF"
            case .heic: "HEIC"
            case .bmp: "BMP"
            case .webp: "WebP"
            }
        }

        public var fileExtension: String {
            switch self {
            case .jpeg: "jpg"
            case .png: "png"
            case .tiff: "tiff"
            case .gif: "gif"
            case .heic: "heic"
            case .bmp: "bmp"
            case .webp: "webp"
            }
        }

        /// A lossy format takes `quality`; a lossless one ignores it.
        public var isLossy: Bool {
            self == .jpeg || self == .heic || self == .webp
        }

        /// A format with no alpha channel is written onto white instead of
        /// onto transparent black, so a transparent picture does not turn
        /// into a black one.
        public var isOpaque: Bool {
            self == .jpeg || self == .bmp
        }

        /// `png`, `.png`, `image/png` — however a caller spells it.
        public init?(named name: String) {
            var token = name.lowercased().trimmingCharacters(in: .whitespaces)
            if token.hasPrefix(".") { token.removeFirst() }
            if let slash = token.lastIndex(of: "/") { token = String(token[token.index(after: slash)...]) }
            switch token {
            case "jpg", "jpeg", "jpe", "image/jpeg": self = .jpeg
            case "png": self = .png
            case "tif", "tiff": self = .tiff
            case "gif": self = .gif
            case "heic", "heif": self = .heic
            case "bmp": self = .bmp
            case "webp": self = .webp
            default:
                if let match = Format.allCases.first(where: { $0.fileExtension == token || $0.rawValue == token }) {
                    self = match
                } else {
                    return nil
                }
            }
        }

        public init?(uti: String) {
            if let match = Format.allCases.first(where: { $0.uti == uti }) {
                self = match
            } else {
                return nil
            }
        }

        /// The names a caller may use, for an error that teaches.
        public static var nameList: String {
            allCases.map(\.rawValue).joined(separator: ", ")
        }
    }

    /// One image as `ImageIO` describes it, plus the file's own size.
    public struct Opened {
        public var path: String
        public var source: CGImageSource
        /// The UTI ImageIO read the file as, e.g. `public.jpeg`.
        public var uti: String
        /// The same, as one of the formats this tool knows, when it knows it.
        public var format: Format?
        public var width: Int
        public var height: Int
        /// EXIF orientation: 1 is upright.
        public var orientation: Int
        public var hasAlpha: Bool
        public var colorModel: String?
        public var depth: Int?
        public var profile: String?
        public var dpi: (width: Double, height: Double)?
        public var byteCount: Int
        /// Pages, frames or images in the file.
        public var imageCount: Int

        /// The first image, decoded.
        public func image() throws -> CGImage {
            guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw ToolFailure("\(path): ImageIO cannot decode this image", code: .toolFailed)
            }
            return image
        }
    }

    public static func open(_ path: String) throws -> Opened {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else {
            throw ToolFailure("\(path) is not an image this device can read", code: .toolFailed)
        }
        let imageCount = CGImageSourceGetCount(source)
        guard imageCount > 0 else {
            throw ToolFailure("\(path) holds no image", code: .toolFailed)
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] ?? [:]
        func number(_ key: CFString) -> Double? {
            (properties[key as String] as? NSNumber)?.doubleValue
        }
        func text(_ key: CFString) -> String? {
            properties[key as String] as? String
        }

        var width = Int(number(kCGImagePropertyPixelWidth) ?? 0)
        var height = Int(number(kCGImagePropertyPixelHeight) ?? 0)
        if width <= 0 || height <= 0, let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            width = decoded.width
            height = decoded.height
        }
        guard width > 0, height > 0 else {
            throw ToolFailure("\(path): ImageIO does not say how large this image is", code: .toolFailed)
        }

        let uti = (CGImageSourceGetType(source) as String?) ?? "public.data"
        var dpi: (width: Double, height: Double)?
        if let x = number(kCGImagePropertyDPIWidth), let y = number(kCGImagePropertyDPIHeight), x > 0, y > 0 {
            dpi = (x, y)
        }
        return Opened(
            path: path,
            source: source,
            uti: uti,
            format: Format(uti: uti),
            width: width,
            height: height,
            orientation: Int(number(kCGImagePropertyOrientation) ?? 1),
            hasAlpha: (properties[kCGImagePropertyHasAlpha as String] as? NSNumber)?.boolValue ?? false,
            colorModel: text(kCGImagePropertyColorModel),
            depth: number(kCGImagePropertyDepth).map { Int($0) },
            profile: text(kCGImagePropertyProfileName),
            dpi: dpi,
            byteCount: (try? Paths.byteCount(path)) ?? 0,
            imageCount: imageCount
        )
    }

    /// How an orientation number reads to a person.
    public static func orientationName(_ value: Int) -> String {
        switch value {
        case 1: "up"
        case 2: "up, mirrored"
        case 3: "upside down (180°)"
        case 4: "upside down, mirrored"
        case 5: "left, mirrored"
        case 6: "right (90° clockwise)"
        case 7: "right, mirrored"
        case 8: "left (90° anticlockwise)"
        default: "unstated"
        }
    }

    public static func size(_ width: Int, _ height: Int) -> String {
        "\(width) × \(height)"
    }

    /// Scale an image to exactly this size, never touching the original.
    /// `background` fills the target first, so an opaque format does not turn
    /// transparent pixels black.
    public static func scaled(_ image: CGImage, width: Int, height: Int, background: CGColor?) throws -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let keepsAlpha = background == nil && hasAlpha(image)
        let alpha: CGImageAlphaInfo = keepsAlpha ? .premultipliedLast : .noneSkipLast
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: alpha.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            throw ToolFailure("this device cannot make a \(size(width, height)) bitmap", code: .toolFailed)
        }
        if let background {
            context.setFillColor(background)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let result = context.makeImage() else {
            throw ToolFailure("scaling to \(size(width, height)) produced no image", code: .toolFailed)
        }
        return result
    }

    public static func hasAlpha(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    public static func white() -> CGColor? {
        CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), components: [1, 1, 1, 1])
    }

    /// Write one image as one file. A file that cannot be finished is removed,
    /// so a failed call leaves no half-written picture behind.
    public static func write(
        _ image: CGImage,
        to path: String,
        format: Format,
        quality: Double?,
        orientation: Int
    ) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: path) as CFURL,
            format.uti as CFString,
            1,
            nil
        ) else {
            throw ToolFailure(
                "this device's ImageIO cannot write \(format.name); it is not one of the formats it encodes",
                code: .toolFailed
            )
        }
        var properties: [String: Any] = [:]
        if orientation > 1, orientation <= 8 {
            properties[kCGImagePropertyOrientation as String] = orientation
        }
        if let quality, format.isLossy {
            properties[kCGImageDestinationLossyCompressionQuality as String] = quality
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(atPath: path)
            throw ToolFailure("\(path) could not be written: ImageIO refused to finish the file", code: .toolFailed)
        }
    }

    /// The format a written file should be: what the caller asked for, else
    /// what the output's own name says, else what the source already is.
    public static func formatFor(output: String, asked: String?, source: Opened) throws -> Format {
        if let asked {
            guard let format = Format(named: asked) else {
                throw ToolFailure.invalidArguments("format must be one of \(Format.nameList), not \(asked)")
            }
            return format
        }
        let extensionName = (output as NSString).pathExtension
        if !extensionName.isEmpty, let format = Format(named: extensionName) {
            return format
        }
        if let format = source.format {
            return format
        }
        throw ToolFailure.invalidArguments(
            "the output \(output) does not name a format this tool writes, and the source's own format is \(source.uti): say format = one of \(Format.nameList)"
        )
    }

    /// A path the caller asked to write. It is never created: its folder must
    /// already exist, so a mistyped path does not build a tree by accident.
    public static func writablePath(_ path: String, key: String, replacing: Bool) throws -> String {
        guard path.hasPrefix("/") else {
            throw ToolFailure.invalidArguments("\(key) must be an absolute path; this process runs outside the project, so a relative path means nothing here")
        }
        guard !path.contains("\0") else {
            throw ToolFailure.invalidArguments("\(key) holds a NUL byte")
        }
        let parent = (path as NSString).deletingLastPathComponent
        let exists = Paths.info(path).exists
        if exists, !replacing {
            throw ToolFailure.invalidArguments("\(key): \(path) already exists, and this tool never overwrites a file it did not write")
        }
        guard Paths.isDirectory(parent) else {
            throw ToolFailure.invalidArguments("\(key): the folder \(parent.isEmpty ? "/" : parent) does not exist; this tool writes into a folder that is there")
        }
        return path
    }
}

/// A rectangle in the source image's own pixels, origin at the top left.
public struct PixelRect {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(_ value: JSONValue, key: String) throws {
        guard let object = value.objectValue else {
            throw ToolFailure.invalidArguments("\(key) must be an object with x, y, width and height, all whole numbers of pixels")
        }
        func whole(_ name: String) throws -> Int {
            guard let member = object[name] else {
                throw ToolFailure.invalidArguments("\(key).\(name) is required")
            }
            guard let number = member.intValue else {
                throw ToolFailure.invalidArguments("\(key).\(name) must be a whole number of pixels")
            }
            return number
        }
        x = try whole("x")
        y = try whole("y")
        width = try whole("width")
        height = try whole("height")
        guard x >= 0, y >= 0 else {
            throw ToolFailure.invalidArguments("\(key).x and \(key).y cannot be negative")
        }
        guard width >= 1, height >= 1 else {
            throw ToolFailure.invalidArguments("\(key).width and \(key).height must be at least 1 pixel")
        }
        guard x + width <= 100_000, y + height <= 100_000 else {
            throw ToolFailure.invalidArguments("\(key) reaches past any image this tool will handle")
        }
    }

    public var rect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    public var description: String {
        "x=\(x) y=\(y) \(width) × \(height)"
    }

    /// Refuses a rectangle that leaves the image, instead of silently cutting
    /// it to what fits: the caller asked for a region, and a different one is
    /// not the answer.
    public func checked(width imageWidth: Int, height imageHeight: Int, key: String) throws {
        guard x + width <= imageWidth, y + height <= imageHeight else {
            throw ToolFailure.invalidArguments(
                "\(key) reaches past the image: \(description) does not fit in \(ImageSupport.size(imageWidth, imageHeight))"
            )
        }
    }
}