// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FreeModelMenuBar",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(
            name: "FreeModel",
            targets: ["FreeModel"]
        )
    ],
    targets: [
        .executableTarget(
            name: "FreeModel",
            path: "FreeModelMenuBar",
            exclude: [
                "router_sidecar.js",
                "Assets.xcassets",
                "Info.plist"
            ]
        ),
        .testTarget(
            name: "FreeModelMenuBarTests",
            dependencies: ["FreeModel"],
            path: "FreeModelMenuBarTests"
        )
    ]
)
