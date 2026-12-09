import ApelinCore
import ApelinProtocol

/// An agent never operates Apelin's own screen: coordinate taps through
/// All Projects deleted a project with its chats, and the same taps could
/// approve a request, send a message as the user or change a setting. The
/// host names Apelin in every agent `uiAction` as an app it may not reach,
/// whatever the agent sent, and apelin-diagnostics refuses a target or a
/// foreground that is one: no approval or preset lifts it in Strict and
/// Relaxed. In Full mode the owner lets the agent reach Apelin's own screen
/// (owner, 2026-12-10), so the list is left off there. The screen and the
/// UI tree stay readable.
/// FORK-PERSONALISATION: full-reaches-apelin (owner, 2026-12-10)
enum AgentUIActionRules {
    static let refusedBundleIDs = [DataFolder.bundleIdentifier]

    /// `request` as apelin-diagnostics is to serve it: an agent's refusing
    /// Apelin, unless its session is in Full mode; anyone else's as it came.
    static func scoped(_ request: WireRequest, caller: Caller) async throws -> WireRequest {
        guard caller.isAgent else { return request }
        if case let .worker(.agent, session) = caller, let session {
            let entry = await AgentSessionTable.shared.entry(session)
            if entry?.mode == .full { return request }
        }
        var action = try request.decode(UIActionRequest.self)
        action.refusedBundleIDs = refusedBundleIDs
        var scoped = request
        scoped.payload = try JSONCoding.encode(action)
        return scoped
    }
}
