import Foundation
import OBDKit

/// The one place where all values meet. Every signal has a value, a time and a quality.
///
/// Swift note: a `struct` is copied when handed over, so whoever draws a frame works on a snapshot that
/// can't change halfway.
public struct TelemetryHub: Sendable {
    public enum Quality: Sendable, Equatable {
        /// Measured by the car, and recent.
        case live
        /// Worked out with an assumption, such as the energy in the fuel.
        case estimated
        /// Too old to be shown as current.
        case stale
    }

    public struct Reading: Sendable, Equatable {
        public let value: Double
        public let age: Double
        public let quality: Quality
    }

    public struct Point: Sendable, Equatable {
        public let time: Double
        public let value: Double
        public init(time: Double, value: Double) { self.time = time; self.value = value }
    }

    struct Sample { var time: Double; var value: Double; var estimated: Bool }

    private(set) var latest: [Signal: Sample] = [:]
    private var past: [Signal: [Point]] = [:]
    private var plan: SignalPlan?
    public private(set) var profile = CarProfile.unknown
    /// Values thrown away because they can't be true.
    public private(set) var rejected = 0
    static let historySeconds = 120.0

    public init() {}

    /// A car was identified. Another car's values must not linger.
    public mutating func start(plan: SignalPlan, profile: CarProfile) {
        if profile != self.profile || plan != self.plan { latest = [:]; past = [:] }
        self.plan = plan
        self.profile = profile
    }

    /// Takes in what one answer of the car contained.
    /// - Parameter time: seconds on a clock that never jumps.
    public mutating func add(_ readings: [FieldID: Double], at time: Double) {
        guard let plan else { return }
        for (signal, field) in plan.sources {
            guard let raw = readings[field], let value = converted(signal, field, raw) else { continue }
            put(signal, value, at: time)
        }
        compute(at: time)
    }

    /// For sources other than the car, and for tests.
    public mutating func put(_ signal: Signal, _ value: Double, at time: Double, estimated: Bool = false) {
        guard value.isFinite, signal.info.range.contains(value) else { rejected += 1; return }
        latest[signal] = Sample(time: time, value: value, estimated: estimated)
        past[signal, default: []].append(Point(time: time, value: value))
        // Trimmed in batches, because removing from the front moves everything behind it.
        if let first = past[signal]?.first, time - first.time > Self.historySeconds * 1.25 {
            past[signal]?.removeAll { time - $0.time > Self.historySeconds }
        }
    }

    public func reading(_ signal: Signal, at now: Double) -> Reading? {
        guard let s = latest[signal] else { return nil }
        let age = max(0, now - s.time)
        return Reading(value: s.value, age: age, quality: age > Self.lifetime(signal) ? .stale : s.estimated ? .estimated : .live)
    }

    /// The value, only if it still holds.
    public func current(_ signal: Signal, at now: Double) -> Double? {
        reading(signal, at: now).flatMap { $0.quality == .stale ? nil : $0.value }
    }

    /// The last two minutes, oldest first, for trend lines.
    public func history(_ signal: Signal, at now: Double) -> [Point] {
        (past[signal] ?? []).filter { now - $0.time <= Self.historySeconds }
    }

    public var known: [Signal] { Signal.allCases.filter { latest[$0] != nil } }

    /// How long a value may be shown as current: a few missed turns. Slow values get more, because a car that takes
    /// only one value per request reaches them about every 15 to 20 s.
    static func lifetime(_ s: Signal) -> Double {
        switch s.pace { case .fast: 1.5; case .page, .computed: 3; case .slow: 25; case .once: .infinity }
    }

    private func converted(_ signal: Signal, _ field: FieldID, _ raw: Double) -> Double? {
        switch signal {
        // Grams per second into litres per hour.
        case .fuelRate where field.pid == 0x9D: raw * 3.6 / FuelModel(profile.fuel ?? .petrol).gramsPerMillilitre
        // Shown as positive when the battery charges. Without knowing the car's convention it would be a guess.
        case .hybridCurrent: profile.chargingCurrentIsNegative.map { $0 ? -raw : raw }
        default: raw
        }
    }
}

struct FuelModel {
    let gramsPerMillilitre: Double
    /// Kilograms of air that burn one kilogram of fuel, for pump fuel with some ethanol or biodiesel.
    let airPerFuel: Double

    init(_ fuel: CarProfile.Fuel) {
        switch fuel {
        case .petrol: gramsPerMillilitre = 0.745; airPerFuel = 14.1
        case .diesel: gramsPerMillilitre = 0.832; airPerFuel = 14.4
        }
    }
}

// MARK: Computed values

extension TelemetryHub {
    private mutating func compute(at now: Double) {
        /// Computes only when an ingredient is new, so that a computed value is never younger than its sources.
        func fresh(_ s: Signal) -> Bool { latest[s]?.time == now }

        if fresh(.torquePercent) || fresh(.rpm), let percent = current(.torquePercent, at: now),
           let reference = current(.referenceTorque, at: now), let rpm = current(.rpm, at: now) {
            // The car reports the torque made in the cylinders. Friction takes its share before the clutch.
            let friction = current(.frictionPercent, at: now)
            let torque = (percent - (friction ?? 0)) / 100 * reference
            put(.torque, rpm > 0 ? torque : 0, at: now, estimated: friction == nil)
            put(.power, max(0, torque * rpm / 9549), at: now, estimated: friction == nil)
        }
        if fresh(.intakePressure), let p = current(.intakePressure, at: now), let b = current(.barometer, at: now) {
            put(.boost, p - b, at: now)
        }
        if plan?.sources[.fuelRate] == nil, profile.fuel == .petrol, fresh(.airFlow) || fresh(.lambda),
           let air = current(.airFlow, at: now), let lambda = current(.lambda, at: now), let rpm = current(.rpm, at: now) {
            let fuel = FuelModel(.petrol)
            // The sensor stops at 2: pure air, because the injection is off while rolling.
            let grams = rpm == 0 || lambda >= 1.95 || lambda <= 0 ? 0 : air / (fuel.airPerFuel * lambda)
            put(.fuelRate, grams * 3.6 / fuel.gramsPerMillilitre, at: now, estimated: true)
        }
        if fresh(.fuelRate) || fresh(.speed), let rate = latest[.fuelRate], let speed = current(.speed, at: now),
           now - rate.time <= Self.lifetime(.fuelRate) {
            // Below 5 km/h litres per distance mean nothing; pages show litres per hour instead.
            if speed >= 5 { put(.consumption, min(200, rate.value / speed * 100), at: now, estimated: rate.estimated) }
            else { latest[.consumption] = nil }
        }
        if plan?.sources[.gear] == nil, let ratios = profile.rpmPerKmhByGear, fresh(.rpm) || fresh(.speed),
           let rpm = current(.rpm, at: now), let speed = current(.speed, at: now) {
            if let gear = Self.gear(rpm: rpm, speed: speed, ratios: ratios) { put(.gear, Double(gear), at: now, estimated: true) }
            else { latest[.gear] = nil }
        }
    }

    /// The gear whose ratio fits, or nothing while changing gear, with the clutch down or nearly stopped.
    static func gear(rpm: Double, speed: Double, ratios: [Double]) -> Int? {
        guard speed >= 10, rpm >= 900 else { return nil }
        let measured = rpm / speed
        let best = ratios.enumerated().min { abs(log($0.element / measured)) < abs(log($1.element / measured)) }
        guard let best, abs(log(best.element / measured)) < 0.09 else { return nil }
        return best.offset + 1
    }
}
