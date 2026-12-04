// swift-tools-version:5.9
// SPDX-License-Identifier: Apache-2.0
// For `swift build` and editors. Releases use build.sh, which calls swiftc directly for a small, universal binary.

import PackageDescription

let package = Package(
    name: "open0-relay",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "open0-relay", path: "Sources/open0-relay"),
    ],
    swiftLanguageVersions: [.v5]
)
