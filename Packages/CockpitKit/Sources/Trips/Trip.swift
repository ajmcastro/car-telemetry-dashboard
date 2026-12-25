import Foundation
import Geo
import Telemetry

/// What is known about a trip without reading its samples.
public struct Trip: Sendable, Identifiable, Equatable {
    public var id: Int64
    public var vehicle: String
    /// Name of the car's profile, for lists.
    public var carName = ""
    /// Seconds since 1970.
    public var start: Double
    public var last: Double
    public var ended = false
    /// Metres.
    public var distance = 0.0
    /// Litres.
    public var fuel = 0.0
    /// Seconds with the car rolling.
    public var moving = 0.0
    public var maxSpeed = 0.0
    /// Metres climbed.
    public var climb = 0.0
    public var fuelKnown = false

    public var duration: Double { last - start }
    public var kilometres: Double { distance / 1000 }
    public var litresPer100: Double? { fuelKnown && distance > 500 ? fuel / kilometres * 100 : nil }
    public var averageSpeed: Double? { moving > 30 ? kilometres / (moving / 3600) : nil }
}

public struct TripPosition: Sendable, Equatable {
    public var time: Double
    public var place: Coordinate
    public var altitude: Double?
    /// km/h
    public var speed: Double?
    public var accuracy: Double
    /// Bridged with the car's speed, for example in a tunnel.
    public var estimated: Bool

    public init(time: Double, place: Coordinate, altitude: Double? = nil, speed: Double? = nil, accuracy: Double = 5, estimated: Bool = false) {
        self.time = time; self.place = place; self.altitude = altitude; self.speed = speed; self.accuracy = accuracy; self.estimated = estimated
    }
}

/// Everything known in one second of driving.
public struct Tick: Sendable {
    /// Seconds since 1970.
    public var time: Double
    /// Only values that are current; old ones are left out.
    public var values: [Signal: Double]
    public var position: TripPosition?
    public init(time: Double, values: [Signal: Double], position: TripPosition? = nil) { self.time = time; self.values = values; self.position = position }

    /// Something shows that the car is being driven. Speed counts too: the engine of a hybrid stops at lights, and the
    /// adapter may stall while the position goes on.
    var isAlive: Bool { (values[.rpm] ?? 0) > 0 || (values[.speed] ?? 0) > 0 || (position.flatMap(\.speed) ?? 0) > 12 }
}

/// Adds one second at a time to the totals of a trip.
struct TripMeter {
    private var previous: Tick?
    private var altitude: Double?

    mutating func add(_ t: Tick, to trip: inout Trip) {
        defer { previous = t }
        trip.last = t.time
        let speed = t.values[.speed] ?? t.position?.speed ?? 0
        trip.maxSpeed = max(trip.maxSpeed, speed)
        if let a = t.position?.altitude, t.position?.estimated == false {
            // GPS height trembles by a few metres. Only a change of 8 m counts as hill.
            if let base = altitude { if a - base >= 8 { trip.climb += a - base; altitude = a } else if base - a >= 8 { altitude = a } } else { altitude = a }
        }
        guard let p = previous, t.time > p.time else { return }
        let dt = t.time - p.time
        if t.values[.fuelRate] != nil { trip.fuelKnown = true }
        // After a longer gap, only the distance between two positions is certain.
        if dt > 5 {
            if let a = p.position, let b = t.position { trip.distance += a.place.distance(to: b.place) }
            return
        }
        let before = p.values[.speed] ?? p.position?.speed ?? speed
        trip.distance += (speed + before) / 2 / 3.6 * dt
        if speed > 1 { trip.moving += dt }
        if let rate = t.values[.fuelRate] { trip.fuel += (rate + (p.values[.fuelRate] ?? rate)) / 2 / 3600 * dt }
    }
}

/// Decides when a trip begins and ends.
public struct TripDetector: Sendable {
    /// Off for this long ends a trip. Shorter stops, such as refuelling, belong to it.
    public static let endAfter = 180.0
    private var lastAlive: Double?
    public init(lastAlive: Double? = nil) { self.lastAlive = lastAlive }

    public enum Step: Sendable, Equatable { case idle, start, go, end }

    public mutating func step(alive: Bool, running: Bool, at time: Double) -> Step {
        guard running else {
            guard alive else { return .idle }
            lastAlive = time
            return .start
        }
        if let l = lastAlive, time - l > Self.endAfter {
            // Also when the next sign of life comes after a long pause with the app asleep.
            if alive { lastAlive = time }
            return .end
        }
        if alive { lastAlive = time }
        return .go
    }
}
