// The `binaries` agent tool: two read-only questions about a file on disk.
//
//   binary_strings  the printable runs in a file, in file order, with offsets
//   binary_diff     whether two files are the same, and where they are not
//
// Neither writes anything. Both answer about the bytes that are there, and
// say so when they cannot read part of what they were asked about.

import Foundation
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

public enum BinaryTools {
    public static let id = "wiki.qaq.apelin.agent-tools.binaries"
    public static let version = "1.0.0"

    // The bounds the schemas promise, and the defaults a call that does not ask
    // for them gets.
    static let architectures = ["arm64", "arm64e", "x86_64"]
    static let minimumStringLength = 3
    static let defaultMinimumLength = 6
    static let maximumMinimumLength = 200
    static let defaultStringLimit = 200
    static let maximumStrings = 5000
    /// A run longer than this is shown with its length and its head.
    static let maximumStringCharacters = 400
    static let defaultRunLimit = 20
    static let maximumRuns = 5000
    /// Of a differing run, how many bytes are laid out either side by side.
    static let maximumShownRunBytes = 32
    static let defaultContextBytes = 8
    static let maximumContextBytes = 64

    static let stringsDescription = """
    Printable strings in a file, in file order with the offset each one starts \
    at. A Mach-O is read slice by slice, so an architecture picks one exactly; \
    any other file is read as plain bytes, and the answer says so.
    """

    static let diffDescription = """
    Compare two files byte by byte: whether they are identical, how many bytes \
    differ and the runs where they do, and — when both are Mach-O — whether the \
    code signature identifier, the ad-hoc flag or the entitlements differ. Big \
    files are read in windows, so the answer is a summary and the first few \
    runs, never a whole hexdump.
    """

    // MARK: - What it offers

    public static func server() -> ToolExtensionServer {
        ToolExtensionServer(
            peer: ToolPeer(name: id, version: version),
            tools: tools
        )
    }

    static var tools: [ToolHandler] {
        [
            ToolHandler(stringsDescriptor) { context in try strings(context) },
            ToolHandler(diffDescriptor) { context in try diff(context) },
        ]
    }

    static let stringsDescriptor = ToolDescriptor(
        name: "binary_strings",
        description: stringsDescription,
        parameters: stringsParameters,
        risk: .readOnly,
        timeoutSeconds: 60
    )

    static let diffDescriptor = ToolDescriptor(
        name: "binary_diff",
        description: diffDescription,
        parameters: diffParameters,
        risk: .readOnly,
        timeoutSeconds: 60
    )

    static let pathParameter: JSONValue = .object([
        "type": .string("string"),
        "minLength": .number(1),
        "description": .string("An absolute path: this process runs outside the project, so a relative one means nothing here."),
    ])

    static let stringsParameters: JSONValue = .object([
        "type": .string("object"),
        "properties": .object([
            "path": pathParameter,
            "minimumLength": .object([
                "type": .string("integer"),
                "minimum": .number(Double(minimumStringLength)),
                "maximum": .number(Double(maximumMinimumLength)),
                "description": .string("Shortest printable run to report. Default \(defaultMinimumLength)."),
            ]),
            "filter": .object([
                "type": .string("string"),
                "description": .string("Report only runs that contain this text, ignoring case."),
            ]),
            "limit": .object([
                "type": .string("integer"),
                "minimum": .number(1),
                "maximum": .number(Double(maximumStrings)),
                "description": .string("How many runs to report. Default \(defaultStringLimit); the rest are counted and said to have been cut."),
            ]),
            "architecture": .object([
                "type": .string("string"),
                "enum": .array(architectures.map { .string($0) }),
                "description": .string("Which slice of a fat Mach-O to read: arm64e, then arm64, then the first slice, unless this names one."),
            ]),
        ]),
        "required": .array([.string("path")]),
        "additionalProperties": .bool(false),
    ])

    static let diffParameters: JSONValue = .object([
        "type": .string("object"),
        "properties": .object([
            "first": pathParameter,
            "second": pathParameter,
            "context": .object([
                "type": .string("integer"),
                "minimum": .number(0),
                "maximum": .number(Double(maximumContextBytes)),
                "description": .string("Bytes shown either side of a differing run. Default \(defaultContextBytes)."),
            ]),
            "limit": .object([
                "type": .string("integer"),
                "minimum": .number(1),
                "maximum": .number(Double(maximumRuns)),
                "description": .string("How many differing runs to report. Default \(defaultRunLimit); the rest are counted and said to have been cut."),
            ]),
        ]),
        "required": .array([.string("first"), .string("second")]),
        "additionalProperties": .bool(false),
    ])

    // MARK: - Shared

    /// `minimumLength`, held to what the schema allows. The host checks the
    /// schema before the call arrives; a wrong one is still refused here, and
    /// this is the door that catches it when a tool is driven directly.
    static func minimumLength(_ arguments: Arguments) throws -> Int {
        guard let asked = arguments.optionalInteger("minimumLength") else { return defaultMinimumLength }
        guard asked >= minimumStringLength, asked <= maximumMinimumLength else {
            throw ToolFailure.invalidArguments(
                "minimumLength must be between \(minimumStringLength) and \(maximumMinimumLength)"
            )
        }
        return asked
    }

    static func contextBytes(_ arguments: Arguments) throws -> Int {
        guard let asked = arguments.optionalInteger("context") else { return defaultContextBytes }
        guard asked >= 0, asked <= maximumContextBytes else {
            throw ToolFailure.invalidArguments("context must be between 0 and \(maximumContextBytes)")
        }
        return asked
    }

    static func checkArchitecture(_ architecture: String?) throws {
        guard let architecture else { return }
        guard architectures.contains(architecture) else {
            throw ToolFailure.invalidArguments(
                "architecture must be one of \(architectures.joined(separator: ", "))"
            )
        }
    }

    static func isPrintable(_ byte: UInt8) -> Bool {
        byte == 0x09 || (0x20 ... 0x7e).contains(byte)
    }

    /// A run that is longer than the answer should hold, kept by its head.
    static func shortened(_ text: String, showing: Int) -> String {
        guard text.count > showing else { return text }
        return String(text.prefix(showing)) + " …[\(text.count - showing) more characters in this string]"
    }
}
