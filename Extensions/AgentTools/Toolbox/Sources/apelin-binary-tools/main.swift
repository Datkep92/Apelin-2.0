// apelin-binary-tools — the `binaries` agent tool, run as its own process by
// Apelin's tool host.
//
//   apelin-binary-tools --describe    what it offers, as JSON
//
// On a device the tool and this main are one module; through SwiftPM the tool
// is a library the executable imports, and the guard below covers both.

import Foundation
#if canImport(BinaryTools)
import BinaryTools
#endif

BinaryTools.server().run()
