// FORK-PERSONALISATION: IDE C6f — loi nhac ngan gon ve viec nen (owner, 2026-12-15)
@testable import ApelinAgent
import Foundation
import Testing

/// The notice is pure: a record goes in, one short Vietnamese sentence or
/// nothing comes out. No disk, network or clock is involved.
@Suite("Background job notice")
struct BackgroundJobNoticeTests {
    private func record(
        status: BackgroundJobRecord.Status,
        reason: String? = nil,
    ) -> BackgroundJobRecord {
        BackgroundJobRecord(
            id: "job-1",
            status: status,
            owner: "mobile",
            started: Date(timeIntervalSince1970: 1_800_000_000),
            failureReason: reason,
        )
    }

    /// A job left stopped by a relaunch says it stopped and is explicitly not
    /// a failure.
    @Test func `a stopped job says it stopped and is not a failure`() {
        let text = BackgroundJobNotice.message(for: record(status: .stopped))

        guard let text else {
            Issue.record("a stopped job must be reported")
            return
        }
        #expect(text.contains("dừng"))
        #expect(!text.contains("thất bại"))
        #expect(!text.contains("hỏng"))
        #expect(text.utf8.count < 120)
        #expect(!text.contains("/"))
    }

    /// A failed job says it failed and carries the reason written in the
    /// record.
    @Test func `a failed job says it failed and carries its reason`() {
        let text = BackgroundJobNotice.message(
            for: record(status: .failed, reason: "Hết dung lượng ổ đĩa"),
        )

        guard let text else {
            Issue.record("a failed job must be reported")
            return
        }
        #expect(text.contains("thất bại"))
        #expect(text.contains("Hết dung lượng ổ đĩa"))
        #expect(text.count < 120)
    }

    /// A job that finished needs no notice.
    @Test func `a done job has no notice`() {
        #expect(BackgroundJobNotice.message(for: record(status: .done)) == nil)
    }

    /// A job still running needs no notice.
    @Test func `a running job has no notice`() {
        #expect(BackgroundJobNotice.message(for: record(status: .running)) == nil)
    }

    /// A queued job has not failed either, so it stays quiet.
    @Test func `a queued job has no notice`() {
        #expect(BackgroundJobNotice.message(for: record(status: .queued)) == nil)
    }

    /// A failure with no reason still says it failed, without inventing one.
    @Test func `a failed job without a reason still says it failed`() {
        let text = BackgroundJobNotice.message(for: record(status: .failed))

        guard let text else {
            Issue.record("a failed job must be reported")
            return
        }
        #expect(text.contains("thất bại"))
        #expect(!text.contains("[đã ẩn]"))
    }

    /// A reason carrying an absolute path, a named secret and a token is
    /// cleaned before it is shown.
    @Test func `a reason with a path and a secret is cleaned`() {
        let reason = "Lỗi tại /var/mobile/Documents/app, token=ghp_abcdefghijklmnopqrstuvwxyz012345"
        let text = BackgroundJobNotice.message(for: record(status: .failed, reason: reason))

        guard let text else {
            Issue.record("a failed job must be reported")
            return
        }
        #expect(text.contains("thất bại"))
        #expect(text.contains("Lỗi tại"))
        #expect(!text.contains("/var/mobile"))
        #expect(!text.contains("ghp_abcdefghijklmnopqrstuvwxyz012345"))
        #expect(!text.contains("/"))
        #expect(text.count < 120)
    }

    /// An over-long reason is cut so the notice stays short.
    @Test func `a very long reason is cut short`() {
        let reason = String(repeating: "Lỗi ", count: 200)
        let text = BackgroundJobNotice.message(for: record(status: .failed, reason: reason))

        guard let text else {
            Issue.record("a failed job must be reported")
            return
        }
        #expect(text.count < 120)
        #expect(text.contains("thất bại"))
    }

    /// Both public names give the same sentence.
    @Test func `both names give the same notice`() {
        let job = record(status: .stopped)
        #expect(BackgroundJobNotice.notice(for: job) == BackgroundJobNotice.message(for: job))
    }
}
