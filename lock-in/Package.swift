// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "lock-in",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LockInCore"),
        .executableTarget(name: "lock-in", dependencies: ["LockInCore"]),
        // Plain executable test runner: works with Command Line Tools alone (no Xcode / XCTest).
        .executableTarget(name: "core-tests", dependencies: ["LockInCore"], path: "Tests/core-tests"),
    ]
)
