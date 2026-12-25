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
        .library(name: "Geo", targets: ["Geo"]),
        .library(name: "Trips", targets: ["Trips"]),
        .library(name: "RouteWeather", targets: ["RouteWeather"]),
        .library(name: "Intelligence", targets: ["Intelligence"]),
        .executable(name: "canopy-replay", targets: ["canopy-replay"]),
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
        // Points on the Earth, routes, and where the sun stands.
        .target(name: "Geo"),
        // Recording, storage in SQLite, export.
        .target(name: "Trips", dependencies: ["Telemetry", "Geo"]),
        // The weather at each point of a route when the car gets there.
        .target(name: "RouteWeather", dependencies: ["Geo"]),
        // Alerts, driving phase, fuel, what is normal for this car, and the words for all of it.
        .target(name: "Intelligence", dependencies: ["OBDKit", "Telemetry", "Trips", "RouteWeather", "Geo"]),
        // Mac command: runs the alert rules over a recorded drive.
        .executableTarget(name: "canopy-replay", dependencies: ["Intelligence", "Trips", "Telemetry"]),

        .testTarget(name: "OBDKitTests", dependencies: ["OBDKit", "OBDSimulator"]),
        .testTarget(name: "TelemetryTests", dependencies: ["Telemetry", "OBDSimulator"]),
        .testTarget(name: "PositionLinkTests", dependencies: ["PositionLink"]),
        .testTarget(name: "TripsTests", dependencies: ["Trips", "Geo", "Telemetry"]),
        .testTarget(name: "RouteWeatherTests", dependencies: ["RouteWeather", "Geo"]),
        .testTarget(name: "IntelligenceTests", dependencies: ["Intelligence", "OBDSimulator"]),
    ],
    swiftLanguageModes: [.v6]
)
