import ApelinCore
import ApelinProtocol
import Foundation

// What a finished turn of a conversation an agent opened says to the session
// that opened it (Apelind/Session/Agent/AgentParentResumeText.swift): which
// endings are relayed, the words the opener reads, and their bounds. The
// sender itself (`AgentParentResume`) needs a session host, and is not in
// this harness.

private func payload(_ fields: [String: JSONValue]) -> JSONValue {
    .object(fields)
}

func agentParentResumeChecks() {
    // MARK: The endings that go back

    check(AgentParentResumeText.reason(payload(["reason": .string("completed")])) == "completed", "a completed turn goes to the opener")
    check(AgentParentResumeText.reason(payload(["reason": .string("failed")])) == "failed", "a failed one too")
    check(AgentParentResumeText.reason(payload(["reason": .string("aborted")])) == nil, "a turn the reader stopped does not")
    check(AgentParentResumeText.reason(payload(["reason": .string("done")])) == nil, "nor a reason the host does not write")
    check(AgentParentResumeText.reason(payload([:])) == nil, "nor a payload with no reason")
    check(AgentParentResumeText.reason(nil) == nil, "nor no payload at all")

    // MARK: What the opener reads

    let told = AgentParentResumeText.text(title: "Fix the dock", reason: "completed", excerpt: "It builds and runs.")
    check(told.contains("\u{201C}Fix the dock\u{201D}"), "the conversation is named: \(told)")
    check(told.contains("finished its last turn"), "a completed turn says so")
    check(told.contains("It builds and runs."), "and carries the child's own words")
    check(told.hasSuffix("Carry on with the work you were waiting on it for."), "it asks the opener to carry on")
    check(told.components(separatedBy: "\n\n").count == 3, "three paragraphs: the ending, the words, the ask")

    let failed = AgentParentResumeText.text(title: "Build it", reason: "failed", excerpt: nil)
    check(failed.contains("ended its last turn with an error"), "a failed turn says so: \(failed)")
    check(failed.components(separatedBy: "\n\n").count == 2, "no words is no empty paragraph")

    let untitled = AgentParentResumeText.text(title: nil, reason: "completed", excerpt: "  \n ")
    check(untitled.contains("the one you were waiting on"), "a conversation with no name is described: \(untitled)")
    check(untitled.components(separatedBy: "\n\n").count == 2, "blank words add nothing")

    // MARK: Bounds

    check(AgentParentResumeText.bounded("  Done.  ") == "Done.", "the words are trimmed")
    check(AgentParentResumeText.bounded(" \n\t ") == nil, "whitespace alone is nothing")
    let long = String(repeating: "a", count: AgentParentResumeText.maximumExcerpt + 500)
    check(AgentParentResumeText.bounded(long)?.count == AgentParentResumeText.maximumExcerpt, "the words are cut to the bound")
    check(AgentParentResumeText.maximumInARow == 6, "and turns in a row stop at six")
}
