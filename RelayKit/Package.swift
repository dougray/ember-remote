// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RelayKit",
    platforms: [.macOS("14.2"), .iOS("17.0"), .watchOS("10.0")],
    products: [.library(name: "RelayKit", targets: ["RelayKit"])],
    targets: [
        .target(name: "RelayKit"),
        .testTarget(name: "RelayKitTests", dependencies: ["RelayKit"]),
    ]
)
