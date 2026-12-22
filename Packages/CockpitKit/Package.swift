// swift-tools-version: 6.2
// CockpitKit holds the logic of Canopy, so it can be tested on the Mac with `swift test`.

import PackageDescription

let package = Package(
    name: "CockpitKit",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "OBDKit", targets: ["OBDKit"]),
        .library(name: "OBDSimulator", targets: ["OBDSimulator"]),
        .library(name: "Telemetry", targets: ["Telemetry"]),
        .library(name: "PositionLink", targets: ["PositionLink"]),
    ],
    targets: [
        // Adapter commands, answers and the conversation with the car. Depends on nothing else here.
        .target(name: "OBDKit"),
        // A pretend adapter and car that answer the same text commands.
        .target(name: "OBDSimulator", dependencies: ["OBDKit"]),
        // Signals, the hub that holds them, computed values, car profiles, rates and the event log.
        .target(name: "Telemetry", dependencies: ["OBDKit"], resources: [.copy("Profiles")]),
        // iPhone → iPad position messages over the local network.
        .target(name: "PositionLink"),

        .testTarget(name: "OBDKitTests", dependencies: ["OBDKit", "OBDSimulator"]),
        .testTarget(name: "TelemetryTests", dependencies: ["Telemetry", "OBDSimulator"]),
        .testTarget(name: "PositionLinkTests", dependencies: ["PositionLink"]),
    ],
    swiftLanguageModes: [.v6]
)
