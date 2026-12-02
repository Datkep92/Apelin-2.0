import ApelinCore
import ApelinProtocol
import Foundation

/// The turn a conversation an agent opened has just ended, told to the
/// session that opened it: the opener carries on with the work it was
/// waiting on there, instead of sitting idle until the user writes to it.
///
/// The message the opener takes is marked as coming from the child
/// (`AgentPromptRequest.fromSessionID`), exactly as one an agent sends with
/// `agentPrompt`, and the child's worker queues it like any other prompt it
/// is given mid-turn (`AgentSession.prompt`).
///
/// `maximumInARow` is the host's rail (`AgentParentResumeText`): two
/// conversations that keep answering each other's turns stop after that many
/// in a row with nothing from the user in between, and the app's own message
/// to the opener starts the count again (`spoke`).
actor AgentParentResume {
    static let shared = AgentParentResume()

    /// The last message each agent task wrote in the turn it is in.
    private var lastMessage: [TaskID: String] = [:]
    /// Turns relayed to each opener since the user last wrote to it.
    private var streaks: [String: Int] = [:]

    /// The app wrote to `session`: the next turn it is told about starts a
    /// new streak.
    func spoke(_ session: String) {
        streaks[session] = nil
    }

    /// One event the host relayed into an agent task, in order, after the
    /// registry has it and `AgentNotices` has read it.
    func relayed(_ record: TaskRegistry.Record, kind: String, payload: JSONValue?, host: SessionHost) async {
        guard let session = record.ownerKey else { return }
        if kind == TaskEvent.stateKind {
            // A task that ended some other way is not heard of again.
            if let name = payload?["state"]?.stringValue, TaskState(rawValue: name)?.isTerminal == true {
                lastMessage[record.id] = nil
            }
            return
        }
        switch kind {
        case "prompt":
            lastMessage[record.id] = nil
            return
        case "message":
            if let text = payload?["text"]?.stringValue, !text.isEmpty {
                lastMessage[record.id] = text
            }
            return
        case "finished":
            break
        default:
            return
        }
        // Read before the message is dropped: the turn's own words, if any.
        let excerpt = lastMessage[record.id]
        lastMessage[record.id] = nil
        // `aborted`: the reader stopped the turn, and knows.
        guard let reason = AgentParentResumeText.reason(payload) else { return }
        // The conversation that opened this one, still open and able to take
        // a message from an agent: the same rule as `AgentHandler.deliver`,
        // and no temporary chat, which takes messages only from the user
        // (`AgentConversationRules.childPrompt`).
        guard let child = await AgentSessionTable.shared.entry(session),
              let parentID = child.parentSessionID else { return }
        let opener = await AgentSessionTable.shared.entry(parentID)
        guard let opener, !opener.project.isTemporary,
              streaks[parentID, default: 0] < AgentParentResumeText.maximumInARow,
              let worker = await host.workers.existing(.agent, instance: parentID), !worker.channel.isClosed,
              let wire = try? WireRequest(AgentPromptRequest(
                  sessionID: parentID,
                  text: AgentParentResumeText.text(title: child.title, reason: reason, excerpt: excerpt),
                  messageID: UUID(),
                  fromSessionID: session,
              ))
        else { return }
        streaks[parentID, default: 0] += 1
        guard (try? await worker.call(wire, descriptors: [])) != nil else { return }
        // A message reached that conversation, as the app's own does.
        await AgentHostRun.shared.messageReached(parentID)
    }
}
