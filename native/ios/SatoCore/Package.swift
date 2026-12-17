// swift-tools-version: 5.10
// SatoCore: the MCP server that runs on the phone. No UIKit or SwiftUI, so it builds and tests on Linux;
// what only iOS has (the keychain, ImageIO, the runner launcher) comes in through CoreHost.
import PackageDescription

let package = Package(
    name: "SatoCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "SatoCore", targets: ["SatoCore"])],
    targets: [
        .target(name: "SatoCore"),
        .testTarget(name: "SatoCoreTests", dependencies: ["SatoCore"]),
        // Drives look/do against a real WebDriverAgent in the iOS Simulator (CI's simulator job).
        .executableTarget(name: "sato-sim-check", dependencies: ["SatoCore"]),
        // SatoCore on a Mac for an iOS Simulator, as a stdio MCP server that sato-mcp starts (#609).
        .executableTarget(name: "sato-core-mac", dependencies: ["SatoCore"]),
    ]
)
