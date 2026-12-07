// apelin-translation-tools — the translation agent tool extension.
//
// A tool source file may be read on its own; this one wires the tools this
// extension implements to the wire. `--describe` prints the same descriptor
// Packaging/translations/manifest.json must carry.

import Foundation

#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(TranslationTools)
import TranslationTools
#endif

let tools: [ToolHandler] = [
    ToolHandler(translationGapsDescriptor) { context in
        try runTranslationGaps(context)
    }
]

let server = ToolExtensionServer(
    peer: ToolPeer(name: "wiki.qaq.apelin.agent-tools.translations", version: "1.0.0"),
    tools: tools
)
server.run()
