import KWWKAgent
import KWWKAI

/// A faux provider over a model whose context window is wide enough that
/// kwwk's own compaction never fires inside a test.
///
/// kwwk compacts a conversation by itself once it fills a share of the
/// model's window (`AgentSession.autoCompactThreshold`, 0.7), and the faux
/// model's own window is 128k. A test that scripts a deliberately long
/// conversation — three replies of about 10k tokens each — sits near that
/// share, so a compaction kwwk runs on its own spends one of the scripted
/// replies and moves every later one: a change anywhere in the system prompt
/// or the tool list then turns the test red for a reason it is not about
/// (that is what happened when a memory's sources grew the prompt by about a
/// kilobyte in 0.4.191).
///
/// These two tests are about the compaction the app asks for, so the window
/// is set wide here and that one is the only compaction in the run. Nothing
/// else about the model changes: `maxTokens` stays 16,384, which the long
/// replies fit under, and the app-asked compaction reads the recent-token
/// budget from `AgentContextCompactionConfig`, not from the window.
func registerSpaciousFauxProvider() async -> FauxProviderRegistration {
    await registerFauxProvider(RegisterFauxProviderOptions(
        models: [FauxModelDefinition(id: "spacious-faux", name: "Spacious faux", contextWindow: 4_000_000)],
    ))
}