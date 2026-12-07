// swift-tools-version:6.2
//
// Four agent-tool extensions for Apelin, built from this one folder and
// shipped as four packages, each in a roothide and a rootless deb:
//
// - apelin-package-inspector (wiki.qaq.apelin.agent-tools.package-inspector):
//   what a .deb contains, what its control says, whether its checksums match,
//   and what a Mach-O's code signature entitles it to.
// - apelin-image-tools (wiki.qaq.apelin.agent-tools.images): image size,
//   format conversion and scaling, the app icon set, and reading text out of
//   an image with the device's own tesseract (vie, eng).
// - apelin-translation-tools (wiki.qaq.apelin.agent-tools.translations): which
//   catalogue keys are missing their Vietnamese text.
// - apelin-binary-tools (wiki.qaq.apelin.agent-tools.binaries): strings out of
//   a binary, and a byte-level difference between two files.
//
// Nothing here links a third-party library: what each tool needs it finds on
// the device (dpkg-deb, tesseract) or reads itself (Mach-O, ar, tar, xcstrings).

import PackageDescription

let package = Package(
    name: "ApelinAgentToolbox",
    platforms: [
        .iOS(.v16),
        .macOS(.v13)
    ],
    products: [
        .executable(name: "apelin-package-inspector", targets: ["apelin-package-inspector"]),
        .executable(name: "apelin-image-tools", targets: ["apelin-image-tools"]),
        .executable(name: "apelin-translation-tools", targets: ["apelin-translation-tools"]),
        .executable(name: "apelin-binary-tools", targets: ["apelin-binary-tools"])
    ],
    dependencies: [
        .package(path: "../../../Packages/ApelinToolHost")
    ],
    targets: [
        .target(
            name: "ToolboxSupport",
            dependencies: [
                .product(name: "ApelinToolExtension", package: "ApelinToolHost")
            ],
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ImageIO")
            ]
        ),
        .target(name: "PackageTools", dependencies: ["ToolboxSupport"]),
        .target(name: "ImageTools", dependencies: ["ToolboxSupport"]),
        .target(name: "TranslationTools", dependencies: ["ToolboxSupport"]),
        .target(name: "BinaryTools", dependencies: ["ToolboxSupport"]),
        .executableTarget(name: "apelin-package-inspector", dependencies: ["PackageTools"]),
        .executableTarget(name: "apelin-image-tools", dependencies: ["ImageTools"]),
        .executableTarget(name: "apelin-translation-tools", dependencies: ["TranslationTools"]),
        .executableTarget(name: "apelin-binary-tools", dependencies: ["BinaryTools"])
    ],
    swiftLanguageModes: [.v5]
)
