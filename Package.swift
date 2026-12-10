// swift-tools-version:6.2
import Foundation
import PackageDescription

// The password manager is an optional git submodule (git submodule update --init). Without it the app is
// built without the passwords extension, which compiles only where VaultKit can be imported.
let hasVault = FileManager.default.fileExists(atPath: Context.packageDirectory + "/Vault/Package.swift")

let package = Package(
    name: "Raymarch",
    // macOS 14 and tools 6.2 are what FluidAudio asks for (6.2 to turn its traits off).
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "raymarch", targets: ["Raymarch"]),
    ],
    dependencies: [
        // Speech to text for the dictation extension. No traits: its speech recognition only, without
        // text to speech, diarization or the prebuilt text normalization binary.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.6", traits: []),
    ] + (hasVault ? [.package(path: "Vault")] : []),
    targets: [
        // Release builds optimize across the two modules, so the app's calls into the core are inlined
        // and its generics specialized as if they were one.
        .target(name: "RaymarchCore", swiftSettings: [
            .unsafeFlags(["-cross-module-optimization"], .when(configuration: .release)),
        ]),
        // Recording and transcribing for the dictation extension, apart from the app so it can be tested.
        .target(name: "RaymarchSpeech", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]),
        .executableTarget(name: "Raymarch", dependencies: ["RaymarchCore", "RaymarchSpeech"] + (hasVault ? [.product(name: "VaultKit", package: "Vault")] : []), swiftSettings: [
            .unsafeFlags(["-cross-module-optimization"], .when(configuration: .release)),
        ]),
        .testTarget(name: "RaymarchCoreTests", dependencies: ["RaymarchCore"]),
        .testTarget(name: "RaymarchSpeechTests", dependencies: ["RaymarchSpeech"], resources: [.copy("Fixtures")]),
    ],
    swiftLanguageModes: [.v5]
)
