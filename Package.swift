// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NamiNiwa",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "GardenCore"),
        .executableTarget(name: "NamiNiwa", dependencies: ["GardenCore"]),
        .testTarget(name: "GardenCoreTests", dependencies: ["GardenCore"]),
        .testTarget(name: "NamiNiwaTests", dependencies: ["NamiNiwa", "GardenCore"])
    ]
)
