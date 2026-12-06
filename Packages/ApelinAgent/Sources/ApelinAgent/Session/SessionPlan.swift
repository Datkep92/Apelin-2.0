import ApelinProtocol
import Foundation

/// One step's own change, as `plan_update` names it apart from the whole
/// plan: the step's id, where it now stands, and what says so. It is what a
/// step moving from `pending` to `running` and then to `done` is sent as, so
/// the plan grows with the work instead of being rewritten at its ends.
public struct AgentPlanChange: Sendable, Hashable {
    public var id: String
    public var status: AgentPlanStepStatus
    public var evidence: String?

    public init(id: String, status: AgentPlanStepStatus, evidence: String? = nil) {
        self.id = id
        self.status = status
        self.evidence = evidence
    }
}

/// The session's plan, and the only place one is written: the steps of the
/// work the model is doing, where each one stands, and what it may write
/// next. The model reaches it through `plan_update`; the user through the
/// conversation's plan bar (`AgentPlanAction`). Both leave a `plan` event in
/// the session's log, so the plan is not the model's memory: a compaction, a
/// model switch, a restart of Apelin or a conversation opened again reads
/// the same steps back.
///
/// Three rules make it worth resuming instead of a note the model keeps to
/// itself:
///
/// - A plan is written whole, never a step at a time, and a step that ended
///   stays ended: a new plan replaces the old one but cannot revive what was
///   done, failed or skipped.
/// - A step is only `done` with evidence naming a tool that really ran in
///   this session (`noteRan`, called where a tool finished without an error)
///   and what it answered. A step the model merely believes it finished is
///   refused, with the reason to tell it.
/// - The user's pause holds: a `plan_update` arriving while the plan is
///   paused is refused, so the model stops taking steps instead of racing
///   the hand that stopped it.
///
/// Evidence kept this way is short on purpose: the tool's name and one line
/// of what it said. The full output is in the session's own tool events, a
/// tap away in the transcript, and a plan that pasted its output would cost
/// more context than it saves.
public actor SessionPlan {
    private var plan: AgentPlan?
    /// The tools that finished in this session without an error: what a
    /// `done` step's evidence has to name.
    private var ranTools: Set<String> = []
    private let record: @Sendable (AgentSessionEvent) async -> Void
    /// Where the plan is kept so a restart reads the same steps back; the
    /// session writes it beside its transcript.
    private let save: @Sendable (AgentPlan?) async -> Void

    public init(
        plan: AgentPlan? = nil,
        record: @escaping @Sendable (AgentSessionEvent) async -> Void,
        save: @escaping @Sendable (AgentPlan?) async -> Void = { _ in },
    ) {
        self.plan = plan
        self.record = record
        self.save = save
    }

    public func current() -> AgentPlan? {
        plan
    }

    /// What `<system-state>` carries, or nil when there is no plan: the steps
    /// and where they stand, so the turn after a compaction, a model switch
    /// or a reopened conversation goes on from the right step.
    public func stateLine() -> String? {
        plan?.promptBlock
    }

    /// A tool finished, without an error, in this session. Called from the
    /// one place every tool goes through, so it counts what ran and not what
    /// was asked for.
    public func noteRan(_ tool: AgentToolName) {
        // The plan's own tool is not evidence of anything done.
        guard tool != .planUpdate else { return }
        ranTools.insert(tool.rawValue)
    }

    /// Writes the whole plan, refusing one that breaks a rule or claims an
    /// ended step it cannot back. The violation's `message` is what the model
    /// is told.
    public func update(_ steps: [AgentPlanStep]) async throws -> AgentPlan {
        try await write(steps)
    }

    /// Moves the steps `changes` names, and only those: the way one step is
    /// marked `running` the moment its work starts and settled the moment it
    /// ends, without restating the plan. The same rules hold — an ended step
    /// never moves, `done` needs evidence naming a tool that ran here — and
    /// the plan that comes out is written exactly as `update` writes one, so
    /// the app's plan bar follows each step as it moves.
    public func change(_ changes: [AgentPlanChange]) async throws -> AgentPlan {
        guard !changes.isEmpty else {
            throw AgentPlanViolation(message: "plan_update was sent changes with no step in it: name the step or steps that moved, and where they now stand.")
        }
        guard let current = plan else {
            throw AgentPlanViolation(message: "This conversation is on no plan yet: write the whole plan with steps first, then move one step with changes.")
        }
        var steps = current.steps
        for change in changes {
            let id = change.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let index = steps.firstIndex(where: { $0.id == id }) else {
                let known = steps.map(\.id).joined(separator: ", ")
                throw AgentPlanViolation(message: "The plan has no step \"\(id)\" (it has: \(known)). Write the whole plan with steps to add one.")
            }
            var step = steps[index]
            step.status = change.status
            let evidence = change.evidence?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let evidence, !evidence.isEmpty {
                step.evidence = evidence
            } else if !change.status.isSettled {
                // What a step being done now carries is where it stands, not
                // what an earlier state of it said.
                step.evidence = nil
            }
            steps[index] = step
        }
        return try await write(steps)
    }

    /// The one place a plan is written: the rules, the revision, the file
    /// beside the transcript, and the `plan` event the app's bar follows.
    private func write(_ steps: [AgentPlanStep]) async throws -> AgentPlan {
        let steps = try AgentPlanRules.validate(steps)
        let previous = plan
        if previous?.state == .paused {
            throw AgentPlanViolation(message: "The user paused this plan in the plan bar: do not change it and take no step of it. Say where the work stopped and what would come next, and wait for the user to resume it.")
        }
        let earlier = Dictionary((previous?.steps ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for step in steps {
            if let old = earlier[step.id] {
                if let refusal = AgentPlanRules.refusesChange(from: old.status, to: step.status) {
                    throw AgentPlanViolation(message: refusal)
                }
                if step.status == .done, old.status != .done, !namesARanTool(step.evidence) {
                    throw AgentPlanViolation(message: "Step \"\(step.id)\" is done only with evidence naming a tool that really ran here and what it answered, such as \"file_read: showed ToolRunner.swift, 240 lines\". This session ran: \(ranLine()).")
                }
            } else if step.status == .done, !namesARanTool(step.evidence) {
                throw AgentPlanViolation(message: "Step \"\(step.id)\" is done only with evidence naming a tool that really ran here and what it answered. This session ran: \(ranLine()).")
            }
            if step.status.isSettled, (step.evidence ?? "").isEmpty {
                throw AgentPlanViolation(message: "Step \"\(step.id)\" is \(step.status.rawValue) with no evidence: say in evidence what says so — for done, the tool that ran and what it answered; for failed or skipped, why.")
            }
        }
        let next = AgentPlan(
            steps: steps,
            state: .active,
            revision: (previous?.revision ?? 0) + 1,
            updatedAt: Date(),
        )
        plan = next
        await save(next)
        await record(.plan(next))
        return next
    }

    /// Forgets the plan on the model's own word: a `plan_update` sent with no
    /// steps does what the user's Clear does, and says so in the log the same
    /// way. Answers whether there was a plan to clear.
    @discardableResult
    public func clear() async -> Bool {
        guard plan != nil else { return false }
        plan = nil
        await save(nil)
        await record(.planCleared)
        return true
    }

    /// What the user asked for in the bar. Answers the plan as it stands
    /// afterwards: nil once cleared, and nil for a session that never had
    /// one.
    @discardableResult
    public func apply(_ action: AgentPlanAction) async -> AgentPlan? {
        guard let current = plan else { return nil }
        if action == .clear {
            await clear()
            return nil
        }
        var next = current
        switch action {
        case .pause:
            next.state = .paused
        case .resume:
            next.state = .active
        case .cancel:
            next.state = .cancelled
            next.steps = current.steps.map { step in
                guard !step.status.isSettled else { return step }
                return AgentPlanStep(
                    id: step.id,
                    title: step.title,
                    status: .skipped,
                    evidence: step.evidence ?? "The user cancelled the plan.",
                )
            }
        case .clear:
            return nil
        }
        guard next != current else { return current }
        next.revision = current.revision + 1
        next.updatedAt = Date()
        plan = next
        await save(next)
        await record(.plan(next))
        return next
    }

    /// Whether `evidence` names a tool that finished here without an error.
    private func namesARanTool(_ evidence: String?) -> Bool {
        guard let evidence else { return false }
        let known = Set(AgentToolName.allCases.map(\.rawValue))
        return AgentPlanRules.tools(in: evidence, known: known).contains { ranTools.contains($0) }
    }

    /// The tools that ran, for the refusal to name them: what the model can
    /// cite honestly instead of guessing.
    private func ranLine() -> String {
        let names = ranTools.sorted()
        guard !names.isEmpty else { return "nothing yet — run the step's own tool first, then mark it done" }
        let shown = names.prefix(12).joined(separator: ", ")
        return names.count > 12 ? "\(shown), and \(names.count - 12) more" : shown
    }
}