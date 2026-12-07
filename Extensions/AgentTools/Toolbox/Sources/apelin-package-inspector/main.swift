// The package inspector extension: three read-only tools that say what a .deb
// holds and what a binary's signature claims, before anything is installed.
//
//   Scripts/build-device.sh package-inspector --print-path
//   Scripts/host-harness.py --binary <that path> --check-manifest Packaging/package-inspector/manifest.json
//   Scripts/host-harness.py --binary <that path> --scenario Tests/package-inspector.json

import Foundation
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(PackageTools)
import PackageTools
#endif

let server = ToolExtensionServer(
    peer: ToolPeer(name: PackageInspectorTools.id, version: PackageInspectorTools.version),
    tools: PackageTools.handlers()
)
server.run()
