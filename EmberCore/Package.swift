// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EmberCore",
    platforms: [.macOS("14.2"), .iOS("17.0")],
    products: [.library(name: "EmberCore", targets: ["EmberCore"])],
    targets: [
        .target(name: "CGVirtualDisplayPrivate", linkerSettings: [.linkedFramework("CoreGraphics")]),
        .target(name: "EmberCore", dependencies: [.target(name: "CGVirtualDisplayPrivate", condition: .when(platforms: [.macOS]))]),
        .testTarget(
            name: "EmberCoreTests",
            dependencies: ["EmberCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
