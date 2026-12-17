import Foundation
import KWWKAI

// FORK-PERSONALISATION: kiểm cú pháp ngay sau khi sửa tệp (owner, 2026-12-18)

/// What a file write is followed by: the errors the file has right now, so
/// the model hears them without building. JSON and property lists are read in
/// this process; Swift and C-family sources go to the prepared toolchain
/// through the session host, which decides whether the command may run. A
/// check that could not run says so and never stands for a pass.
struct SyntaxCheck: Sendable {
    let root: ScopedRoot

    /// The longest a compiler is waited for.
    static let timeoutSeconds = 20
    /// The most error lines one answer carries.
    static let maximumLines = 8
    /// A larger file is left to the build.
    static let maximumBytes = 1 << 20

    enum Plan: Equatable {
        /// Settled in this process.
        case answer(String)
        case compile([String])
        /// Nothing this file's kind is checked by.
        case skip
    }

    func plan(for path: String) -> Plan {
        guard let real = try? root.resolveExisting(path),
              let size = (try? FileManager.default.attributesOfItem(atPath: real))?[.size] as? Int,
              size <= Self.maximumBytes
        else { return .skip }
        let relative = root.relative(real)
        let name = (relative as NSString).lastPathComponent.lowercased()
        switch (name as NSString).pathExtension {
        case "json":
            // These are JSON with comments by convention.
            if name.hasPrefix("tsconfig") || name.hasPrefix("jsconfig") || relative.hasPrefix(".vscode/") {
                return .skip
            }
            return .answer(Self.parsed(real) { _ = try JSONSerialization.jsonObject(with: $0, options: [.fragmentsAllowed]) })
        case "plist", "entitlements":
            return .answer(Self.parsed(real) { _ = try PropertyListSerialization.propertyList(from: $0, format: nil) })
        case "swift":
            return .compile(["swiftc", "-parse", relative])
        case "c", "m", "mm", "cc", "cpp", "cxx":
            return .compile(["clang", "-fsyntax-only", "-arch", "arm64", "-fno-color-diagnostics", "-Wno-everything"]
                + projectFlags(objectiveC: name.hasSuffix(".m") || name.hasSuffix(".mm"))
                + [relative])
        default:
            return .skip
        }
    }

    /// What the build would add that a parse cannot do without: the header
    /// search paths, ARC and the macros Apelin defines. The project's own
    /// `cFlags` are left out: a flag may load a plugin, and this runs unasked.
    private func projectFlags(objectiveC: Bool) -> [String] {
        var flags = [
            "-DAPELIN_BUILD_ID=\"check\"", "-DAPELIN_PACKAGE_ID=\"check\"", "-DAPELIN_VERSION=\"0\"",
            "-DAPELIN_PRODUCT_NAME=\"check\"", "-DAPELIN_CONFIGURATION_DEBUG=1",
        ]
        guard let data = FileManager.default.contents(atPath: (root.path as NSString).appendingPathComponent("apelin-project.json")),
              let document = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let products = document["products"] as? [[String: Any]]
        else { return flags }
        if objectiveC, products.contains(where: { $0["objcARC"] as? Bool == true }) {
            flags.append("-fobjc-arc")
        }
        var seen = Set<String>()
        for product in products {
            for path in product["headerSearchPaths"] as? [String] ?? [] where seen.insert(path).inserted {
                if let real = try? root.resolveExisting(path) {
                    flags.append("-I" + root.relative(real))
                }
            }
        }
        return flags
    }

    private static func parsed(_ path: String, _ read: (Data) throws -> Void) -> String {
        guard let data = FileManager.default.contents(atPath: path) else { return "Syntax: not checked (unreadable)" }
        do {
            try read(data)
            return "Syntax: ok"
        } catch {
            let detail = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String ?? error.localizedDescription
            return "Syntax: error — \(detail)"
        }
    }

    /// What the compiler's run means. Only its own `error:` lines are a
    /// verdict against the file; a missing header or a compiler that would
    /// not start is the check's limit, not the file's fault.
    static func verdict(_ response: RunCodeResponse, path: String) -> String {
        if response.exitCode == 0 {
            return "Syntax: ok (\(path), parse only; not a build)"
        }
        let errors = response.stderr.split(separator: "\n").map(String.init)
            .filter { $0.contains("error:") }
        if let missing = errors.first(where: { $0.contains("file not found") }) {
            return "Syntax: not checked — a header was not found, build to check: \(missing)"
        }
        guard !errors.isEmpty else {
            return "Syntax: not checked (no compiler ran on this device)"
        }
        var shown = errors.prefix(maximumLines).joined(separator: "\n")
        if errors.count > maximumLines {
            shown += "\n… \(errors.count - maximumLines) more"
        }
        return "Syntax: \(errors.count) error(s)\n\(shown)"
    }
}
