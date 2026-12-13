import ApelinProtocol
import Foundation

// FORK-PERSONALISATION: the IDE's diagnostics list — one item per diagnostic,
// with the project file it names and the content hash (revision) the file had
// when the check ran, so an item belonging to older content is marked stale
// and never pinned onto what is on disk now (owner, 2026-12-14). Foundation
// only, no UIKit, so a plain swiftc run proves the mapping and the staleness
// rule on the device.

/// How a diagnostic's position stands against the file on disk now.
enum DiagnosticStaleness: Equatable {
    /// The item's revision is the file's: the position still fits.
    case fresh
    /// The item names a revision the file no longer has: the position may
    /// have shifted.
    case stale
    /// The item carries no revision, so nothing can be said about it.
    case unknown
}

/// One diagnostic from a check, ready to show and to open.
struct DiagnosticItem {
    let code: String
    let severity: DiagnosticSeverity
    let message: String
    /// The file the diagnostic names, as the check wrote it: relative to the
    /// project root, or an absolute path outside it.
    let file: String?
    /// 1-based line and column, either optional.
    let line: Int?
    let column: Int?
    /// `sha256:<hex>` of the file's contents when the check ran, or nil.
    let revision: String?
    let fixes: [String]

    init(_ diagnostic: ProjectDiagnostic) {
        code = diagnostic.code
        severity = diagnostic.severity
        message = diagnostic.message
        file = diagnostic.file
        line = diagnostic.line
        column = diagnostic.column
        revision = diagnostic.revision
        fixes = diagnostic.fixes
    }

    /// The path of the named file from the project root, when the diagnostic
    /// names a file inside it. nil for no file, an absolute path, or a path
    /// that climbs out with `..`.
    var projectRelativePath: String? {
        guard let file, !file.isEmpty else { return nil }
        if file.hasPrefix("/") { return nil }
        if file.split(separator: "/").contains("..") { return nil }
        return file
    }

    /// Whether the item can open an editor: it names a file inside the project.
    var canOpen: Bool { projectRelativePath != nil }

    /// The item's standing against `currentRevision`, the file's content hash
    /// now (nil when it cannot be read).
    func staleness(currentRevision: String?) -> DiagnosticStaleness {
        guard let revision else { return .unknown }
        guard let currentRevision else { return .stale }
        return revision == currentRevision ? .fresh : .stale
    }
}

extension DiagnosticItem {
    /// Maps a check's diagnostics to items, keeping their order.
    static func list(_ diagnostics: [ProjectDiagnostic]) -> [DiagnosticItem] {
        diagnostics.map(DiagnosticItem.init)
    }
}
