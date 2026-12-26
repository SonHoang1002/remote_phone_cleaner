// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PhoneCleaner",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CleanerCore"),
        .executableTarget(name: "PhoneCleaner", dependencies: ["CleanerCore"]),
        .executableTarget(name: "cleaner-cli", dependencies: ["CleanerCore"]),
        .testTarget(name: "CleanerCoreTests", dependencies: ["CleanerCore"]),
    ]
)
