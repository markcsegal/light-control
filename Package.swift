// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "keylight-control",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "KeyLightKit", targets: ["KeyLightKit"]),
        .executable(name: "keylightctl", targets: ["keylightctl"]),
        .executable(name: "KeyLightStreamDeck", targets: ["KeyLightStreamDeck"]),
    ],
    targets: [
        // Bonjour discovery + the light's local HTTP API. Apple frameworks only.
        .target(name: "KeyLightKit"),
        .executableTarget(name: "keylightctl", dependencies: ["KeyLightKit"]),
        // Stream Deck plugin (native binary). Package with scripts/build-plugin.sh.
        .executableTarget(name: "KeyLightStreamDeck", dependencies: ["KeyLightKit"]),
    ]
)
