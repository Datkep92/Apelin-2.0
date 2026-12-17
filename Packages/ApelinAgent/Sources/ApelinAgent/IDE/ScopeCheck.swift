// FORK-PERSONALISATION: IDE C4g — quyết định "không sửa ra ngoài vùng giao" (owner, 2026-12-16)
import Foundation

/// What a run's own check said about the files it was not supposed to touch.
///
/// A repair job is given some files. Everything else the project's own check
/// covers is sealed: the writer never saw those files, and the job is not done
/// if the check now finds an error in one of them. This is the decision alone —
/// it runs nothing, reads nothing and calls nothing. The caller hands it what
/// the check reported per file.
enum ScopeCheck {
    /// The decision, and what it rested on.
    struct Verdict: Equatable, Sendable {
        /// What the sealed files said.
        var decision: FinalDecision
        /// Sealed files the check reported an error in: what the change broke.
        var brokenOutside: [String]
        /// Sealed files the check did not report at all, which is how a check
        /// answers a file it has nothing to say about.
        var notReported: [String]

        /// Anything a reader has to be told, in one line each.
        var notes: [String] {
            var notes: [String] = []
            if !brokenOutside.isEmpty {
                notes.append("\(brokenOutside.count) tệp ngoài vùng giao đang có lỗi")
            }
            if !notReported.isEmpty {
                notes.append("\(notReported.count) tệp ngoài vùng giao không được bộ kiểm nhắc tới")
            }
            return notes
        }
    }

    /// Splits the check's scope into the files the writer was given and the
    /// ones it must not have broken, then decides with those.
    ///
    /// - Parameters:
    ///   - scope: the files the project's check covers, as it named them.
    ///   - changed: the files the writer was given.
    ///   - errorsByFile: what the check reported, per file: how many errors.
    /// - Returns: the verdict. A run whose change covers the whole scope has
    ///   nothing sealed to decide, and that is said as a pass with nothing
    ///   checked — not as a failure, and not silently as a pass either.
    static func decide(
        scope: [String],
        changed: [String],
        errorsByFile: [String: Int],
    ) -> Verdict {
        let given = Set(changed.map(normalised))
        var sealed: [String] = []
        for file in scope.map(normalised) where !given.contains(file) {
            if !sealed.contains(file) {
                sealed.append(file)
            }
        }
        let broken = sealed.filter { (errorsByFile[$0] ?? 0) > 0 }
        let notReported = sealed.filter { errorsByFile[$0] == nil }
        guard !sealed.isEmpty else {
            return Verdict(decision: .passed(checked: 0), brokenOutside: [], notReported: [])
        }
        let decision: FinalDecision = broken.isEmpty
            ? .passed(checked: sealed.count)
            : .failed(checked: sealed.count, failed: broken)
        return Verdict(decision: decision, brokenOutside: broken, notReported: notReported)
    }

    /// The verdict a project's own check gives for one change.
    ///
    /// The check's own answer is what is read: a run that ended badly, or
    /// printed something that is not the check's JSON, proves nothing and
    /// answers nil — which a caller must never read as a clean project.
    ///
    /// - Parameters:
    ///   - checkOutput: what the check printed.
    ///   - exitCode: how the check ended.
    ///   - changed: the files the writer was given.
    static func verdict(
        checkOutput: String,
        exitCode: Int32,
        changed: [String],
    ) -> Verdict? {
        guard exitCode == 0, let counts = ProjectCheckScript.errorCounts(fromOutput: checkOutput) else {
            return nil
        }
        return decide(scope: changed + Array(counts.keys), changed: changed, errorsByFile: counts)
    }

    /// A path as a check names it: no leading `./`, no doubled separator, no
    /// trailing slash. Two spellings of one file are one file.
    private static func normalised(_ path: String) -> String {
        var text = path.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasPrefix("./") {
            text.removeFirst(2)
        }
        while text.contains("//") {
            text = text.replacingOccurrences(of: "//", with: "/")
        }
        while text.hasSuffix("/") && text.count > 1 {
            text.removeLast()
        }
        return text
    }
}
