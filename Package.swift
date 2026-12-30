// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Proxy",
    platforms: [.macOS("26.0")],
    targets: [
        .target(name: "ProxyCore"),
        .executableTarget(name: "Proxy", dependencies: ["ProxyCore"]),
        .testTarget(name: "ProxyCoreTests", dependencies: ["ProxyCore"]),
    ],
    swiftLanguageModes: [.v5]
)
