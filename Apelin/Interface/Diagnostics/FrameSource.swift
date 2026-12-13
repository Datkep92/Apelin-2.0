import Foundation

// FORK-PERSONALISATION: IDE C2b — where a crash frame's source path points in
// the project (owner, 2026-12-14). Foundation only, no UIKit, so a plain swiftc
// run proves the matching rule on the device.

/// The project file a crash frame names, from the path a build machine wrote.
///
/// A dSYM records the path the compiler saw — a runner's `/Users/runner/work/…`
/// or a build folder — not the project's own layout. The match is therefore a
/// suffix of that path, and a suffix is a guess unless exactly one of them is a
/// file this project really has: `/a/b/x.swift` and `/a/x.swift` both ending in
/// an existing file means the frame could be either, and a guess would open
/// the wrong source. So nothing is answered unless the match is unambiguous.
enum FrameSource {
    /// The project-relative path `sourcePath` names: its **longest** suffix
    /// that `isProjectFile` accepts, and only when exactly one suffix is
    /// accepted. nil when none is, when more than one is, or when the path
    /// climbs out with `..` or is a bare file name.
    ///
    /// `isProjectFile` takes a project-relative path and answers whether it is
    /// a regular file inside the project (the caller canonicalises, refuses a
    /// symlink and a directory, and checks the project root).
    static func projectRelativePath(for sourcePath: String, isProjectFile: (String) -> Bool) -> String? {
        guard !sourcePath.isEmpty, !sourcePath.hasSuffix("/") else { return nil }
        let components = sourcePath.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard components.count >= 2, !components.contains("..") else { return nil }
        var matches: [String] = []
        for start in components.indices {
            let candidate = components[start...].joined(separator: "/")
            if components.count - start >= 2, isProjectFile(candidate) {
                matches.append(candidate)
            }
        }
        return matches.count == 1 ? matches[0] : nil
    }

    /// Whether a frame's path already lies inside the project root, spelled
    /// the same way, so the relative path is read off directly.
    static func relativePath(insideProject sourcePath: String, projectRoot: String) -> String? {
        let prefix = projectRoot.hasSuffix("/") ? projectRoot : projectRoot + "/"
        guard sourcePath.hasPrefix(prefix) else { return nil }
        let relative = String(sourcePath.dropFirst(prefix.count))
        return relative.isEmpty ? nil : relative
    }
}
