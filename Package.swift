// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Kore",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Kore", path: "Sources/Kore"),
        .testTarget(name: "KoreTests", dependencies: ["Kore"], path: "Tests/KoreTests"),
    ]
)
