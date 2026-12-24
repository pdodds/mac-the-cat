// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MacTheCat",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "MacTheCat", path: "Sources/MacTheCat")]
)
