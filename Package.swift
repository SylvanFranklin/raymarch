// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Raymarch",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "raymarch", targets: ["Raymarch"]),
    ],
    dependencies: [.package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.6", traits: [])],
    targets: [
        // Release builds optimize across the two modules, so the app's calls into the core are inlined
        // and its generics specialized as if they were one.
        .target(name: "RayLua"),
        .target(name: "RaymarchCore", dependencies: ["RayLua"], swiftSettings: [
            .unsafeFlags(["-cross-module-optimization"], .when(configuration: .release)),
        ]),
        .target(name: "RaymarchSpeech", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]),
        .executableTarget(name: "Raymarch", dependencies: ["RaymarchCore", "RaymarchSpeech"], swiftSettings: [
            .unsafeFlags(["-cross-module-optimization"], .when(configuration: .release)),
        ]),
        .testTarget(name: "RaymarchCoreTests", dependencies: ["RaymarchCore"]),
        .testTarget(name: "RaymarchSecurityTests", dependencies: ["Raymarch", "RaymarchCore"]),
        .testTarget(name: "RaymarchSpeechTests", dependencies: ["RaymarchSpeech"], resources: [.copy("Fixtures")]),
    ], swiftLanguageModes: [.v5]
)