// A stand-in extension, never packaged: it exists so the build script, the
// signing and Scripts/host-harness.py can be checked on the device after any
// change to this folder, without waiting for a real tool.
//
//   Scripts/build-device.sh probe --print-path
//   Scripts/host-harness.py --binary <that path> --scenario Tests/probe.json

import Foundation
#if canImport(ApelinToolExtension)
import ApelinToolExtension
#endif
#if canImport(ToolboxSupport)
import ToolboxSupport
#endif

let tools: [ToolHandler] = [
    ToolHandler(
        ToolDescriptor(
            name: "probe",
            description: "Answer what this process is: its uid, its path, the bootstrap prefix it found and whether dpkg-deb is on it.",
            parameters: .object([
                "type": .string("object"),
                "properties": .object([:])
            ]),
            risk: .readOnly,
            timeoutSeconds: 10
        )
    ) { context in
        let arguments = Arguments(context.arguments)
        _ = arguments
        let prefix = Subprocess.bootstrapPrefix ?? "(none: this is not an installed extension)"
        let dpkg = Subprocess.which("dpkg-deb") ?? "(not found)"
        var lines = [
            "uid: \(getuid())",
            "executable: \(Bundle.main.executablePath ?? "(unknown)")",
            "bootstrap prefix: \(prefix)",
            "dpkg-deb: \(dpkg)"
        ]
        if let dpkgPath = Subprocess.which("dpkg-deb") {
            let version = try Subprocess.run(dpkgPath, ["--version"])
            lines.append("dpkg-deb status: \(version.status)")
            if let first = Formats.lines(of: version.standardOutput).first {
                lines.append("dpkg-deb says: \(first)")
            }
        }
        return ToolOutput.text(Output.joined(lines))
    }
]

let server = ToolExtensionServer(
    peer: ToolPeer(name: "wiki.qaq.apelin.agent-tools.probe", version: "0.0.1"),
    tools: tools
)
server.run()