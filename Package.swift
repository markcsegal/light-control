// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "light-control",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "KeyLightKit", targets: ["KeyLightKit"]),
        .executable(name: "lightctl", targets: ["lightctl"]),
        .executable(name: "LightControlStreamDeck", targets: ["LightControlStreamDeck"]),
    ],
    targets: [
        // Bonjour discovery + the light's local HTTP API. Apple frameworks only.
        .target(name: "KeyLightKit"),
        .executableTarget(name: "lightctl", dependencies: ["KeyLightKit"]),
        // Stream Deck plugin (native binary). Package with scripts/build-plugin.sh.
        .executableTarget(name: "LightControlStreamDeck", dependencies: ["KeyLightKit"]),
    ]
)
