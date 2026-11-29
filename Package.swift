// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tunnelglass",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Tunnelglass", targets: ["Tunnelglass"]),
    ],
    targets: [
        // Discovery and parsing: no UI, unit tested.
        .target(name: "TunnelKit"),
        // The menu bar app.
        .executableTarget(name: "Tunnelglass", dependencies: ["TunnelKit"]),
        .testTarget(name: "TunnelKitTests", dependencies: ["TunnelKit"]),
    ]
)
