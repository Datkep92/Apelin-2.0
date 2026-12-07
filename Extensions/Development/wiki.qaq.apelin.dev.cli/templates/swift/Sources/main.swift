// SPDX-License-Identifier: MIT
// Copyright (c) 2026 OwnGoal Studio
//
// From Apelin's Swift command-line template. The build hands Swift the
// bootstrap and configuration as compilation conditions
// (APELIN_BOOTSTRAP_ROOTLESS, APELIN_CONFIGURATION_DEBUG, …); the version
// below is yours to keep in step with the package version, because a Swift
// build receives no APELIN_VERSION string. Exit codes follow sysexits(3):
// 0 on success, 64 for a usage error, 78 for a configuration error.
import Foundation

let toolName = "{{productName}}"
let toolVersion = "0.0.1"

private let exOK: Int32 = 0
private let exUsage: Int32 = 64

private var buildFlavour: String {
    #if APELIN_CONFIGURATION_DEBUG
    return "debug"
    #else
    return "release"
    #endif
}

private var bootstrapName: String {
    #if APELIN_BOOTSTRAP_ROOTHIDE
    return "roothide"
    #elseif APELIN_BOOTSTRAP_ROOTLESS
    return "rootless"
    #else
    return "unknown"
    #endif
}

private func usage(to stream: UnsafeMutablePointer<FILE>) {
    fputs("usage: \(toolName) [--version] [--help] [name]\n", stream)
}

private func complain(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    usage(to: stderr)
    exit(exUsage)
}

/// Runs the tool. Kept in a function so the file stays one statement long at
/// top level, which is what a `main.swift` with an early `exit` wants.
private func run() -> Int32 {
    var name = "world"
    for argument in CommandLine.arguments.dropFirst() {
        switch argument {
        case "--version":
            print("\(toolName) \(toolVersion) (\(buildFlavour), \(bootstrapName))")
            return exOK
        case "--help", "-h":
            usage(to: stdout)
            return exOK
        default:
            if argument.hasPrefix("-") {
                complain("\(toolName): unknown option \(argument)")
            }
            name = argument
        }
    }
    let os = ProcessInfo.processInfo.operatingSystemVersion
    // NSHomeDirectory, not FileManager.homeDirectoryForCurrentUser: the latter
    // is marked unavailable on iOS and fails the build.
    print("Hello, \(name)! This is iOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion).")
    print("Home is \(NSHomeDirectory()).")
    return exOK
}

exit(run())