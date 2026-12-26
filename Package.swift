// swift-tools-version:5.9
// Only for running the tests of the non-UI code: `swift test`. The app itself is built from project.yml.
import PackageDescription

let package = Package(
    name: "CouchCore",
    platforms: [.macOS(.v13), .tvOS(.v17)],
    targets: [
        .target(name: "CouchCore", path: "Core"),
        .testTarget(name: "CouchCoreTests", dependencies: ["CouchCore"], path: "Tests/CouchCoreTests"),
    ]
)
