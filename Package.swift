// swift-tools-version: 5.9
// Copyright © 2026 Hal Mueller

import PackageDescription

let package = Package(
    name: "TimeTracker",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "TimeTrackerCore"),
        .executableTarget(name: "TimeTracker", dependencies: ["TimeTrackerCore"]),
        .testTarget(name: "TimeTrackerCoreTests", dependencies: ["TimeTrackerCore"]),
    ]
)
