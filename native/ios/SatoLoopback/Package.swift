// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SatoLoopback",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "SatoLoopback", targets: ["SatoLoopback"])],
    targets: [
        .target(name: "SatoLoopback"),
        .testTarget(name: "SatoLoopbackTests", dependencies: ["SatoLoopback"]),
    ]
)
