import enum ApelinProtocol.AgentPlanStepStatus
import struct ApelinProtocol.AgentPlan
import struct ApelinProtocol.AgentPlanStep
import Foundation
import KWWKAI

/// `plan_update`'s arguments, read as the plan they describe, and the line
/// the model is answered with. The plan itself is the session's
/// (`SessionPlan`): these are only the two translations at the tool's edge.
enum PlanArguments {
    /// The steps, in the order sent. A step is `pending` when it names no
    /// status, which is how a plan is written before any of it is done. No
    /// steps at all — the key absent, `null`, or an empty list — is read as
    /// none, which the tool turns into clearing the plan: a model that means
    /// to forget the plan has nothing to send, and a tool that refused that
    /// would leave the bar standing over finished work.
    static func steps(in arguments: JSONValue) throws -> [AgentPlanStep] {
        guard case let .object(fields) = arguments else {
            throw ToolArgumentError("plan_update takes an object of steps or changes.")
        }
        let items: [JSONValue]
        switch fields["steps"] {
        case nil, .some(.null):
            items = []
        case let .some(.array(list)):
            items = list
        case .some:
            throw ToolArgumentError("steps must be an array of steps, each with an id, a title and a status.")
        }
        return try items.map { item in
            guard case let .object(fields) = item else {
                throw ToolArgumentError("Every step of the plan is an object with an id, a title and a status.")
            }
            guard let id = string(fields["id"]), !id.isEmpty else {
                throw ToolArgumentError("Every step of the plan needs an id.")
            }
            guard let title = string(fields["title"]), !title.isEmpty else {
                throw ToolArgumentError("Step \"\(id)\" needs a title saying what it does.")
            }
            let raw = string(fields["status"]) ?? AgentPlanStepStatus.pending.rawValue
            guard let status = AgentPlanStepStatus(rawValue: raw) else {
                throw ToolArgumentError("Step \"\(id)\" has status \"\(raw)\": use one of \(AgentPlanStepStatus.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            return AgentPlanStep(id: id, title: title, status: status, evidence: string(fields["evidence"]))
        }
    }

    /// The steps `changes` names, or nil when the arguments carry none: the
    /// mid-plan form of `plan_update`, where only the steps that moved are
    /// sent and the rest of the plan stands as it was. The plan these land
    /// on is the session's own (`SessionPlan.change`), which refuses an id
    /// the plan does not hold.
    static func changes(in arguments: JSONValue) throws -> [AgentPlanChange]? {
        guard case let .object(fields) = arguments, case let .array(items)? = fields["changes"] else {
            return nil
        }
        return try items.map { item in
            guard case let .object(fields) = item else {
                throw ToolArgumentError("Every step in changes is an object with the id of a step the plan has, and its status.")
            }
            guard let id = string(fields["id"]), !id.isEmpty else {
                throw ToolArgumentError("Every step in changes needs the id of a step the plan already holds.")
            }
            guard let raw = string(fields["status"]) else {
                throw ToolArgumentError("Step \"\(id)\" in changes needs a status: where it now stands.")
            }
            guard let status = AgentPlanStepStatus(rawValue: raw) else {
                throw ToolArgumentError("Step \"\(id)\" has status \"\(raw)\": use one of \(AgentPlanStepStatus.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            return AgentPlanChange(id: id, status: status, evidence: string(fields["evidence"]))
        }
    }

    /// What the model reads back: the plan as it now stands, one line a
    /// step, so a wrong status in a long list is visible where it was made —
    /// and, while steps are left to do, the one line that keeps the bar
    /// moving with the work instead of at the start and the end of it.
    static func answer(_ plan: AgentPlan, changed: Bool = false) -> String {
        var lines = ["\(changed ? "Plan updated" : "Plan written"): \(plan.progressLine)"]
        for (index, step) in plan.steps.enumerated() {
            var line = "\(step.status.mark) \(index + 1). \(step.title) [\(step.id)]"
            if let evidence = step.evidence {
                line += " — \(evidence)"
            }
            lines.append(line)
        }
        if plan.state == .active, plan.steps.contains(where: { !$0.status.isSettled }) {
            lines.append("Send changes again the moment the next step starts (running) or settles (done, with evidence naming the tool that ran): name only the steps that moved.")
        }
        return lines.joined(separator: "\n")
    }

    private static func string(_ value: JSONValue?) -> String? {
        guard case let .string(text)? = value else { return nil }
        return text
    }
}