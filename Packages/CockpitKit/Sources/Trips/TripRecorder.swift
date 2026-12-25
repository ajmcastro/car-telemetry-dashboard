import Foundation
import Telemetry

/// Turns a stream of seconds into trips.
public actor TripRecorder {
    public enum Event: Sendable, Equatable { case started(Trip), resumed(Trip), ended(Trip) }

    private let store: TripStore
    private var detector = TripDetector()
    private var meter = TripMeter()
    private var vehicle = "unknown"
    private var written: [Signal: Double] = [:]
    public private(set) var current: Trip?

    public init(store: TripStore) { self.store = store }

    /// Continues the trip that was running when the app was closed or crashed, or ends it if that is long ago.
    public func resume(at time: Double) async throws -> Event? {
        guard current == nil, var t = try await store.unfinished() else { return nil }
        if time - t.last <= TripDetector.endAfter {
            current = t
            vehicle = t.vehicle
            detector = TripDetector(lastAlive: t.last)
            return .resumed(t)
        }
        t.ended = true
        try await store.save(t)
        return .ended(t)
    }

    public func setVehicle(_ id: String) {
        vehicle = id
        // The trip may have begun by position before the car said which one it is.
        if current?.vehicle == "unknown" { current?.vehicle = id }
    }

    public func tick(_ t: Tick) async throws -> Event? {
        var event: Event?
        // Another car is another trip, however short the pause.
        let otherCar = current.map { $0.vehicle != "unknown" && vehicle != "unknown" && $0.vehicle != vehicle } ?? false
        var step = detector.step(alive: t.isAlive, running: current != nil, at: t.time)
        if otherCar { step = .end }
        switch step {
        case .idle: return nil
        case .end:
            let done = try await finish()
            event = done.map { .ended($0) }
            return event
        case .start:
            let trip = try await store.begin(vehicle: vehicle, at: t.time)
            current = trip
            meter = TripMeter()
            written = [:]
            event = .started(trip)
        case .go: break
        }
        guard var trip = current else { return event }
        meter.add(t, to: &trip)
        current = trip
        // A value that didn't change needs no new row.
        let changed = t.values.filter { written[$0.key] != $0.value }
        written.merge(changed) { $1 }
        try await store.write(t, changed: changed, trip: trip)
        return event
    }

    /// Ends the trip now, for example by hand.
    public func finish() async throws -> Trip? {
        guard var t = current else { return nil }
        t.ended = true
        current = nil
        detector = TripDetector()
        try await store.save(t)
        return t
    }
}
