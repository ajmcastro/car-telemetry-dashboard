import Foundation
import RouteWeather
import Telemetry

/// Everything the rules may look at, at one moment. The app fills it from its parts, the replay tool from a file.
public struct Situation: Sendable {
    /// Seconds since 1970.
    public var now: Double
    /// Only values that are current.
    public var values: [Signal: Double]
    public var profile: CarProfile
    /// Seconds since the car last answered while the engine was running. Nil when all is well or the car is parked.
    public var carSilent: Double?
    /// The adapter itself is stuck: no new connection has helped so far.
    public var adapterStuck = false
    /// Seconds since the last position, if there has been one on this trip.
    public var positionSilent: Double?
    public var threats: [Threat] = []
    public var warnings: [OfficialWarning] = []
    /// Litres expected in the tank at the destination, and the driver's reserve.
    public var fuelOnArrival: Double?
    public var reserve = 8.0
    /// Seconds of driving since the last real pause.
    public var drivingFor = 0.0
    public var anomalies: [Anomaly] = []
    public var iPadHot = false

    public init(now: Double, values: [Signal: Double], profile: CarProfile = .unknown) { self.now = now; self.values = values; self.profile = profile }

    var running: Bool { (values[.rpm] ?? 0) > 400 }
}
