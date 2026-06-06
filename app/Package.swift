// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BuildInX",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "BuildInX", targets: ["BuildInX"]),
    ],
    targets: [
        .executableTarget(
            name: "BuildInX",
            path: "Sources/BuildInX"
        ),
    ]
)
