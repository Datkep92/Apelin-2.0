// apelin-image-tools — the `images` agent tool extension: what a picture is,
// converting it, an app's icon set, and the text inside it.
//
// A tool source file may be read on its own; this one wires the four tools to
// the wire. `--describe` prints the same descriptor Packaging/images/manifest.json
// must carry.

import Foundation

#if canImport(ApelintToolExtension)
import ApelinToolExtension
#endif
#if canImport(ImageTools)
import ImageTools
#endif

let tools: [ToolHandler] = [
    ToolHandler(imageInfoDescriptor) { context in
        try runImageInfo(context)
    },
    ToolHandler(imageConvertDescriptor) { context in
        try runImageConvert(context)
    },
    ToolHandler(appIconDescriptor) { context in
        try runAppIcon(context)
    },
    ToolHandler(imageTextDescriptor) { context in
        try runImageText(context)
    }
]

let server = ToolExtensionServer(
    peer: ToolPeer(name: "wiki.qaq.apelin.agent-tools.images", version: "1.0.0"),
    tools: tools
)
server.run()