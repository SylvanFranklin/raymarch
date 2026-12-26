// swift-tools-version:5.9
import Foundation
import PackageDescription

// The Makefile sets this when extensions/hemogram is checked out and Blood is in use.
let hemogram = ProcessInfo.processInfo.environment["RAYMARCH_HEMOGRAM"] == "1"

let package = Package(
    name: "Raymarch",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "raymarch", targets: ["Raymarch"]),
    ],
    targets: [
        // Release builds optimize across the two modules, so the app's calls into the core are inlined
        // and its generics specialized as if they were one.
        .target(name: "RayLua"),
        .target(name: "RaymarchCore", dependencies: ["RayLua"], swiftSettings: [
            .unsafeFlags(["-cross-module-optimization"], .when(configuration: .release)),
        ]),
        .executableTarget(name: "Raymarch", dependencies: ["RaymarchCore"] + (hemogram ? ["Hemogram"] : []), swiftSettings: [
            .unsafeFlags(["-cross-module-optimization"], .when(configuration: .release)),
        ]),
        .testTarget(name: "RaymarchCoreTests", dependencies: ["RaymarchCore"]),
        .testTarget(name: "RaymarchSecurityTests", dependencies: ["Raymarch", "RaymarchCore"]),
    ] + (hemogram ? [.target(name: "Hemogram", path: "extensions/hemogram/Sources")] : [])
)