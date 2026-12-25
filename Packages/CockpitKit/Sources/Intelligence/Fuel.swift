import Foundation
import Telemetry

/// Predicts the fuel for a stretch of road from physics, and corrects itself with one factor learned from this car.
///
/// Simple on purpose: with few trips, a model with many learned numbers would fit the noise.
public struct FuelPredictor: Sendable, Equatable {
    public struct Stretch: Sendable {
        /// Metres and seconds.
        public var distance: Double
        public var time: Double
        /// Metres up and down.
        public var climb = 0.0
        public var descent = 0.0
        /// km/h, negative from behind
        public var headwind = 0.0
        public var temperature = 15.0
        public init(distance: Double, time: Double, climb: Double = 0, descent: Double = 0, headwind: Double = 0, temperature: Double = 15) {
            self.distance = distance; self.time = time; self.climb = climb; self.descent = descent; self.headwind = headwind; self.temperature = temperature
        }
    }

    /// What this car really uses, divided by what the physics says.
    public private(set) var factor = 1.0
    public private(set) var trips = 0
    let diesel: Bool
    let mass: Double
    let drag: Double

    public init(_ profile: CarProfile) {
        diesel = profile.fuel == .diesel
        mass = profile.mass ?? 1600
        drag = profile.dragArea ?? 0.75
    }

    /// Litres according to physics alone.
    func physics(_ s: Stretch) -> Double {
        guard s.distance > 0, s.time > 0 else { return 0 }
        let v = s.distance / s.time
        // Air is about 1 % denser per 3 °C less.
        let density = 1.225 * 288 / (273 + s.temperature)
        let air = max(0, v + s.headwind / 3.6)
        // The energy to move the air grows with the square of speed. Real speed varies around the mean, which costs more.
        let push = 0.5 * density * drag * air * air * 1.15 * s.distance
        let roll = 0.011 * mass * 9.81 * s.distance
        // Braking wastes energy, mostly in town. About one full stop from 50 km/h per 700 m at 25 km/h, few at speed.
        let stops = mass * 0.5 * 190 * s.distance / 700 * exp(-max(0, v - 7) / 6)
        // Downhill gives back only a part.
        let hills = mass * 9.81 * (s.climb - 0.7 * s.descent)
        let work = max(0, push + roll + stops + hills)
        let useful = diesel ? 0.40 * 35.9e6 : 0.35 * 32.0e6
        let idle = (diesel ? 0.55 : 0.75) * s.time / 3600
        return work / useful + idle
    }

    public func litres(_ s: Stretch) -> Double { physics(s) * factor }

    /// Learns from finished trips. Longer ones say more; very short ones are all warm-up.
    public mutating func learn(_ done: [(Stretch, litres: Double)]) {
        let useful = done.filter { $0.0.distance > 3_000 && $0.litres > 0 }
        trips = useful.count
        let expected = useful.reduce(0) { $0 + physics($1.0) }, used = useful.reduce(0) { $0 + $1.litres }
        // Starts from "as the physics says" with the weight of 3 litres, so that the first trip doesn't decide everything.
        factor = min(2, max(0.5, (used + 3) / (expected + 3)))
    }
}

/// The tank gauge trembles and has steps. This keeps a steady figure in litres.
public struct TankGauge: Sendable {
    public private(set) var litres: Double?
    private var last: Double?
    private var highSince: Double?
    public init() {}

    /// - Parameters:
    ///   - percent: the car's gauge.
    ///   - used: litres burnt since the last call.
    public mutating func update(percent: Double, capacity: Double, used: Double, at now: Double) -> Double {
        let gauge = percent / 100 * capacity
        defer { last = now }
        guard let l = litres, let last else { litres = gauge; return gauge }
        // Refuelled: much more than before, for a while.
        if gauge > l + 0.08 * capacity {
            highSince = highSince ?? now
            if now - highSince! > 20 { litres = gauge; highSince = nil; return gauge }
        } else { highSince = nil }
        let k = 1 - exp(-min(60, max(0, now - last)) / 300)
        let next = max(0, (l - used) + (highSince == nil ? (gauge - (l - used)) * k : 0))
        litres = next
        return next
    }
}
