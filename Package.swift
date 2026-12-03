// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Raymarch",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "raymarch", targets: ["Raymarch"]),
    ],
    targets: [
        .target(name: "RaymarchCore"),
        .executableTarget(name: "Raymarch", dependencies: ["RaymarchCore"]),
        .testTarget(name: "RaymarchCoreTests", dependencies: ["RaymarchCore"]),
    ]
)
