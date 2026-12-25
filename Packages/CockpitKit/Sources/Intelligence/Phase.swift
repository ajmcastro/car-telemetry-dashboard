import Foundation
import Telemetry

/// What the car is doing, to show the right page at the right moment.
public enum DrivingPhase: String, Sendable, CaseIterable { case parked, start, warmUp, town, cruise, arrival }

public struct PhaseDetector: Sendable {
    public private(set) var phase = DrivingPhase.parked
    private var candidate = DrivingPhase.parked
    private var since: Double?
    private var averageSpeed = 0.0
    private var last: Double?
    /// A phase must hold this long: a traffic light isn't parking.
    static func hold(_ p: DrivingPhase) -> Double { switch p { case .start: 2; case .parked: 45; case .town: 40; case .cruise: 60; case .warmUp: 5; case .arrival: 10 } }

    public init() {}

    /// - Parameter toGo: metres to the destination, if there is one.
    public mutating func update(_ values: [Signal: Double], toGo: Double?, at now: Double) -> DrivingPhase {
        let speed = values[.speed] ?? 0, running = (values[.rpm] ?? 0) > 400
        // Smoothed over about a minute, so that one roundabout doesn't end a cruise.
        if let last, now > last { averageSpeed += (speed - averageSpeed) * (1 - exp(-(now - last) / 60)) }
        last = now
        let cold = (values[.coolant] ?? 90) < 60
        let next: DrivingPhase = if !running, speed < 1 { .parked }
            // Standing at the destination with the engine on is still arriving.
            else if let toGo, toGo < 2_000, averageSpeed > 3 || phase == .arrival { .arrival }
            else if speed < 5, averageSpeed < 4, phase == .parked || phase == .start { .start }
            else if averageSpeed > 75 { .cruise }
            else if cold { .warmUp }
            else { .town }
        // A moving car isn't parked, however short it has been moving.
        if next != candidate { candidate = next; since = now }
        if next != phase, now - (since ?? now) >= Self.hold(next) || (phase == .parked && speed >= 5) { phase = next }
        return phase
    }
}

/// Seconds of driving since the last pause that deserves the name.
public struct RestTimer: Sendable {
    public private(set) var driving = 0.0
    private var still = 0.0
    private var last: Double?
    static let pause = 600.0
    public init() {}

    public mutating func update(moving: Bool, at now: Double) {
        defer { last = now }
        guard let last, now > last else { return }
        let dt = now - last
        if moving { still = 0; if dt < 60 { driving += dt } else if dt >= Self.pause { driving = 0 } }
        else { still += dt; if still >= Self.pause { driving = 0 } else if driving > 0, dt < 60 { driving += dt } }
    }
}
