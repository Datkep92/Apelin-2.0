// FORK-PERSONALISATION: việc nền cho lệnh dài (owner, 2026-12-10)
import Darwin
import enum ApelinProtocol.AgentToolName
import Foundation

/// The commands one session handed to the background: `shell_run` and
/// `code_run` with `background: true` start here instead of holding the turn,
/// and `apelin_background_result` reads a job's answer later.
///
/// A job is the same host call the foreground one makes
/// (`AgentHostBackend.runCode`), off the turn's critical path. Its answer
/// waits here until it is collected, so a finished job never blocks the turn
/// and a forgotten one is dropped rather than kept. The registry lives in the
/// worker's process for as long as the session does: closing the session
/// cancels every job still running (`cancelAll`), and the host kills a
/// command's process group when the session is stopped (`AgentRunCode.stop`),
/// so no command is left an orphan.
actor BackgroundJobs {
    /// How many run at once in one conversation. The device is a phone with a
    /// few cores, and a handful of compilers at once is what it takes; a job
    /// over the limit is refused with the limit named, which the model
    /// answers by collecting a finished one first.
    static let maximumRunning = 4
    /// How many finished jobs' answers are kept before the oldest goes.
    static let maximumKept = 16
    /// How long a finished job's answer waits to be collected.
    static let retention: TimeInterval = 60 * 60

    /// What a job answered, or why it did not run.
    struct Outcome: Sendable {
        var exitCode: Int32
        var stdout: String
        var stderr: String
        var truncated: Bool
        /// Non-nil when the call produced no ordinary answer: the host
        /// refused a preset (the user must be asked), the turn was stopped,
        /// or the transport failed.
        var failure: String?

        /// The host's answer, as the foreground tool would show it.
        static func answer(_ response: RunCodeResponse) -> Outcome {
            Outcome(
                exitCode: response.exitCode,
                stdout: response.stdout,
                stderr: response.stderr,
                truncated: response.truncated,
                failure: nil,
            )
        }

        /// A job that never produced an answer, with the reason.
        static func failed(_ reason: String) -> Outcome {
            Outcome(exitCode: -1, stdout: "", stderr: "", truncated: false, failure: reason)
        }
    }

    /// One job: what was handed over, when it started, and its answer once it
    /// has one. `outcome` is nil while it runs.
    struct Job: Sendable {
        var id: String
        var tool: AgentToolName
        var label: String
        var started: Date
        var finished: Date?
        var outcome: Outcome?

        var running: Bool { outcome == nil }
    }

    /// Too many jobs already run: the caller names the limit to the model.
    struct TooManyRunning: Error {
        var limit: Int
    }

    /// Where each job's record is kept, when the session gave a folder: a job
    /// started here is still accounted for after the app is restarted, and one
    /// left running by a process that is gone is reported, never shown as
    /// running. Without a folder the jobs live in memory alone, as before.
    private let records: BackgroundJobDirectory?
    private let owner: String

    init(records: BackgroundJobDirectory? = nil, owner: String = "") {
        self.records = records
        self.owner = owner
    }

    private var jobs: [String: Job] = [:]
    /// The ids in the order they were started, so a listing reads oldest
    /// first and a pruning drops the oldest finished one.
    private var order: [String] = []
    /// The running job of each id; it goes when the job finishes.
    private var tasks: [String: Task<Void, Never>] = [:]
    private var counter = 0
    /// This registry's own tag. Job ids restart at 1 in every session, so the
    /// tag is what keeps two sessions' records in the same folder apart: one
    /// session's job is never written over another's.
    private let tag = String(UUID().uuidString.prefix(6)).lowercased()

    /// How many jobs run now.
    var runningCount: Int { tasks.count }

    /// Hands `run` to the background and answers its job at once. `run` is
    /// the same host call the foreground tool makes; what it throws becomes
    /// the job's own answer, never this call's.
    func start(
        tool: AgentToolName,
        label: String,
        run: @escaping @Sendable () async throws -> RunCodeResponse,
    ) throws -> Job {
        guard tasks.count < Self.maximumRunning else { throw TooManyRunning(limit: Self.maximumRunning) }
        counter += 1
        let id = "bg\(counter)-\(tag)"
        let job = Job(id: id, tool: tool, label: label, started: Date(), finished: nil, outcome: nil)
        jobs[id] = job
        order.append(id)
        keepRecord(job, status: .running)
        // Detached: the host call must not run on this actor's executor, or
        // it would hold the runner while it waits.
        tasks[id] = Task.detached { [weak self] in
            let outcome: Outcome
            do {
                outcome = .answer(try await run())
            } catch is CancellationError {
                outcome = .failed("the session closed or the run was stopped before this job finished")
            } catch let refusal as HostRefusedPresetError {
                outcome = .failed(
                    "\(refusal.message) Start it again without background, so the user is asked and it can run in the foreground.",
                )
            } catch {
                outcome = .failed(error.localizedDescription)
            }
            await self?.finish(id: id, outcome: outcome)
        }
        return job
    }

    private func finish(id: String, outcome: Outcome) {
        tasks[id] = nil
        guard var job = jobs[id] else { return }
        job.outcome = outcome
        job.finished = Date()
        jobs[id] = job
        keepRecord(job, status: Self.status(of: outcome), failureReason: outcome.failure)
        prune()
    }

    /// What a job's own answer says about it: a reason it never ran, or a
    /// non-zero exit, is a failure; anything else finished.
    private static func status(of outcome: Outcome) -> BackgroundJobRecord.Status {
        if outcome.failure != nil { return .failed }
        return outcome.exitCode == 0 ? .done : .failed
    }

    /// Writes one job's record, when the session gave a folder. A record that
    /// cannot be written is not the caller's problem: the job still ran, and
    /// the folder is only there so the job is accounted for later.
    private func keepRecord(
        _ job: Job,
        status: BackgroundJobRecord.Status,
        failureReason: String? = nil,
    ) {
        guard let records else { return }
        var record = (try? records.read(id: job.id))
            ?? BackgroundJobRecord(id: job.id, owner: owner, started: job.started)
        record.status = status
        if !owner.isEmpty { record.owner = owner }
        record.started = job.started
        record.finished = job.finished
        if status == .running {
            // A job starting now carries nothing over from the record it
            // replaces: its own reason is none yet, and the process running it
            // is this one — with the moment it started, so a pid the system
            // hands to somebody else later is not mistaken for it.
            record.failureReason = nil
            record.pid = getpid()
            record.pidStarted = Self.startTime(of: getpid())
        } else {
            record.failureReason = failureReason ?? record.failureReason
        }
        try? records.save(record)
    }

    /// Whether the process that started `record` may still be running it. A
    /// job of this session is alive only while it runs here; another session's
    /// is alive only while the process that wrote it is, which the record's own
    /// pid says. A record naming no process and no session here is left alone:
    /// nothing can be said about it either way, and guessing `stopped` would
    /// hide a job that is still going.
    private static func isAlive(
        _ record: BackgroundJobRecord,
        owner: String,
        running: Bool,
        me: Int32,
    ) -> Bool {
        if !owner.isEmpty, record.owner == owner { return running }
        guard let pid = record.pid else { return true }
        if pid == me { return running }
        if kill(pid, 0) != 0, errno != EPERM { return false }
        // A process this one may not signal is still alive: refusing to signal
        // is not the same as being gone, and calling it stopped would hide a
        // job that is still going.
        //
        // The number alone is not proof either: the system hands a dead pid to
        // somebody else. When the record kept the moment its process started,
        // the process now holding that number must be the same one.
        guard let started = record.pidStarted else { return true }
        guard let now = Self.startTime(of: pid) else { return true }
        return now == started
    }

    /// When a process started, in microseconds since 1970, or nil when the
    /// system will not say — a caller that cannot tell must not conclude.
    private static func startTime(of pid: Int32) -> UInt64? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let started = info.kp_proc.p_starttime
        return UInt64(started.tv_sec) * 1_000_000 + UInt64(started.tv_usec)
    }

    /// Every record the folder holds, newest first. A record this build cannot
    /// read is left out rather than guessed at, and a session with no folder
    /// answers none.
    func listRecords(limit: Int) -> [BackgroundJobRecord] {
        guard let records, let listed = try? records.list() else { return [] }
        return listed
            .sorted { $0.started > $1.started }
            .prefix(max(0, limit))
            .map { $0 }
    }

    /// Keeps one record a caller assembled itself, in the same folder as the
    /// jobs this session ran, so a job a tool recorded is read back with them.
    /// A record naming no owner takes this session's.
    /// Answers whether the record really reached the disk: a caller that says
    /// it kept a record must be able to rely on that.
    @discardableResult
    func saveRecord(_ record: BackgroundJobRecord) -> Bool {
        guard let records else { return false }
        var stored = record
        if stored.owner.isEmpty { stored.owner = owner }
        // The assembly is pure and stamps a fixed epoch; here is the first
        // place a real clock is known, so the record says when it was written.
        if stored.started == Date(timeIntervalSince1970: 0) { stored.started = Date() }
        do {
            try records.save(stored)
            return true
        } catch {
            return false
        }
    }

    /// What the folder says about jobs this process did not start: one left
    /// running when the app last stopped is reconciled to `stopped` and
    /// answered, so a caller can tell the user rather than let a dead job look
    /// alive. Records this process is running are left alone.
    @discardableResult
    func reconcileRecords() -> [BackgroundJobRecord] {
        guard let records, let listed = try? records.list() else { return [] }
        let me = getpid()
        let outcome = BackgroundJobRecovery.reconcile(listed) { record in
            Self.isAlive(record, owner: owner, running: jobs[record.id]?.running == true, me: me)
        }
        for record in outcome.stopped { try? records.save(record) }
        return outcome.stopped
    }

    /// Every job, in the order it was started.
    func all() -> [Job] {
        order.compactMap { jobs[$0] }
    }

    /// One job as it stands. A finished one is handed over and forgotten, so
    /// its answer is read once; a running one is kept. Nil for an id this
    /// session never started, or one already collected.
    func collect(_ id: String) -> Job? {
        guard let job = jobs[id] else { return nil }
        if !job.running { forget(id) }
        return job
    }

    /// Waits up to `seconds` for the job to finish, then answers it as it
    /// stands without forgetting it, so the wait and the read are separate.
    func waitFor(
        _ id: String,
        seconds: Int,
        cancelled: @escaping @Sendable () -> Bool,
    ) async -> Job? {
        for _ in 0 ..< max(0, seconds) * 5 {
            guard let job = jobs[id], job.running else { break }
            if cancelled() { break }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return jobs[id]
    }

    /// The session is closing or its run was stopped: every job still running
    /// is cancelled and marked failed, so none is left behind.
    func cancelAll() {
        for (id, task) in tasks {
            task.cancel()
            guard var job = jobs[id], job.running else { continue }
            job.outcome = .failed("the session closed or the run was stopped before this job finished")
            job.finished = Date()
            jobs[id] = job
            keepRecord(job, status: .stopped, failureReason: job.outcome?.failure)
        }
        tasks.removeAll()
        prune()
    }

    private func forget(_ id: String) {
        jobs[id] = nil
        order.removeAll { $0 == id }
        tasks[id] = nil
    }

    /// Drops finished jobs past their retention or over the kept limit,
    /// oldest first; a running job is never dropped.
    private func prune() {
        let now = Date()
        for id in order {
            guard let job = jobs[id], let finished = job.finished,
                  now.timeIntervalSince(finished) > Self.retention
            else { continue }
            jobs[id] = nil
            order.removeAll { $0 == id }
        }
        var excess = order.filter { jobs[$0]?.running == false }.count - Self.maximumKept
        while excess > 0, let id = order.first(where: { jobs[$0]?.running == false }) {
            jobs[id] = nil
            order.removeAll { $0 == id }
            excess -= 1
        }
    }
}

/// What `apelin_jobs_list` answers with: the records the folder holds, newest
/// first, as they were written.
struct BackgroundJobRecordList: Encodable {
    var records: [BackgroundJobRecord]
}

/// One background job as `apelin_background_result` answers it.
struct BackgroundJobReport: Encodable {
    var jobID: String
    var state: String
    var tool: String
    var label: String
    var elapsedMilliseconds: Int
    var exitCode: Int32? = nil
    var stdout: String? = nil
    var stderr: String? = nil
    var truncated: Bool? = nil
    /// Why a job did not produce an ordinary answer: the host refused it, the
    /// turn was stopped, or the transport failed.
    var reason: String? = nil
}

/// The list `apelin_background_result` answers when it names no job.
struct BackgroundJobListing: Encodable {
    var running: Int
    var jobs: [BackgroundJobReport]
}
