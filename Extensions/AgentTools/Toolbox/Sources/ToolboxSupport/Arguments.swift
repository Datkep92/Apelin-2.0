import Foundation
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif

/// One call's arguments, read with the shape the schema promised. Every
/// failure is `invalidArguments`, so the host shows the model what it got
/// wrong instead of a tool that failed.
public struct Arguments {
    public let root: JSONValue

    public init(_ root: JSONValue) {
        self.root = root
    }

    public func string(_ key: String) throws -> String {
        guard let value = root[key]?.stringValue, !value.isEmpty else {
            throw ToolFailure.invalidArguments("\(key) is required and must be a non-empty string")
        }
        return value
    }

    public func optionalString(_ key: String) -> String? {
        guard let value = root[key]?.stringValue, !value.isEmpty else { return nil }
        return value
    }

    public func integer(_ key: String) throws -> Int {
        guard let value = root[key]?.intValue else {
            throw ToolFailure.invalidArguments("\(key) is required and must be a whole number")
        }
        return value
    }

    public func optionalInteger(_ key: String) -> Int? {
        root[key]?.intValue
    }

    public func boolean(_ key: String, default fallback: Bool = false) -> Bool {
        root[key]?.boolValue ?? fallback
    }

    public func stringList(_ key: String) -> [String] {
        (root[key]?.arrayValue ?? []).compactMap { $0.stringValue }
    }

    /// A count that a caller may ask for, kept between 1 and `maximum`.
    public func count(_ key: String, default fallback: Int, maximum: Int) throws -> Int {
        guard let asked = optionalInteger(key) else { return fallback }
        guard asked >= 1, asked <= maximum else {
            throw ToolFailure.invalidArguments("\(key) must be between 1 and \(maximum)")
        }
        return asked
    }

    /// A path, named as the model must name it: absolute, resolved through
    /// every symlink, and checked to be the kind of file it claims.
    public func file(_ key: String) throws -> String {
        try path(key, kind: .file)
    }

    public func directory(_ key: String) throws -> String {
        try path(key, kind: .directory)
    }

    public enum Kind {
        case file
        case directory
        case any
    }

    public func path(_ key: String, kind: Kind) throws -> String {
        let named = try string(key)
        guard named.hasPrefix("/") else {
            throw ToolFailure.invalidArguments("\(key) must be an absolute path; this process runs outside the project, so a relative path means nothing here")
        }
        let resolved: String
        do {
            resolved = try Paths.canonical(named)
        } catch {
            throw ToolFailure.invalidArguments("\(key): \(named) cannot be resolved (\(Paths.describe(error)))")
        }
        let info = Paths.info(resolved)
        guard info.exists else {
            throw ToolFailure.invalidArguments("\(key): \(resolved) does not exist")
        }
        switch kind {
        case .file where !info.isRegularFile:
            throw ToolFailure.invalidArguments("\(key): \(resolved) is not a regular file")
        case .directory where !info.isDirectory:
            throw ToolFailure.invalidArguments("\(key): \(resolved) is not a directory")
        default:
            break
        }
        return resolved
    }
}
