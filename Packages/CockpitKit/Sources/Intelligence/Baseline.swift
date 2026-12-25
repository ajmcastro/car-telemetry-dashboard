import Foundation
import Telemetry

/// Something that isn't as it usually is in this car.
public struct Anomaly: Sendable, Equatable {
    public var signal: Signal
    public var value: Double
    /// The middle of the earlier trips in the same condition.
    public var usual: Double
    public var trips: Int
}

/// Learns what is normal for this car: one typical value per trip, signal and speed range. A new trip is compared with
/// the middle of the earlier ones. Medians instead of averages, so that one odd trip changes little.
public struct Baseline: Sendable {
    public static let minimumTrips = 5
    /// Smallest difference worth mentioning, and the spread to assume when earlier trips agree more than chance allows.
    static let watched: [Signal: (gap: Double, spread: Double)] = [
        .coolant: (7, 1.5), .oil: (12, 3), .voltage: (0.7, 0.15), .longTrim: (7, 1.5), .chargeAir: (20, 5), .filterPressure: (3, 0.6),
    ]

    public enum Condition: String, Sendable, CaseIterable {
        case town, road, motorway
        static func of(_ speed: Double) -> Condition? { speed < 5 ? nil : speed < 60 ? .town : speed < 100 ? .road : .motorway }
    }

    /// Values of the running trip.
    private var values: [Signal: [Condition: [Double]]] = [:]
    private var recent: [Signal: [Double]] = [:]
    private var condition: Condition?
    private var warmFor = 0
    /// One value per earlier trip.
    public var earlier: [String: [String: [Double]]]

    public init(earlier: [String: [String: [Double]]] = [:]) { self.earlier = earlier }

    /// Once per second.
    public mutating func add(_ v: [Signal: Double]) -> [Anomaly] {
        guard (v[.rpm] ?? 0) > 400, let speed = v[.speed] else { return [] }
        // Warming up is different every day, and takes long in winter. Only ten minutes with a warm engine make trips
        // comparable; counted from the start, short cold trips would teach that 60 °C is usual and 90 °C isn't.
        if (v[.coolant] ?? 90) >= 80 { warmFor += 1 }
        guard warmFor > 600, let c = Condition.of(speed) else { return [] }
        if c != condition { condition = c; recent = [:] }
        var out: [Anomaly] = []
        for (s, limits) in Self.watched {
            guard let x = v[s] else { continue }
            values[s, default: [:]][c, default: []].append(x)
            recent[s, default: []].append(x)
            if recent[s]!.count > 120 { recent[s]!.removeFirst() }
            guard recent[s]!.count == 120, let past = earlier[s.rawValue]?[c.rawValue], past.count >= Self.minimumTrips else { continue }
            let now = Self.median(recent[s]!), usual = Self.median(past)
            let spread = max(limits.spread, 1.4826 * Self.median(past.map { abs($0 - usual) }))
            // A cooler engine or a lower filter pressure than usual is no reason to speak, except for voltage and trim.
            let gap = s == .voltage || s == .longTrim ? abs(now - usual) : now - usual
            if gap > max(limits.gap, 4 * spread) { out.append(Anomaly(signal: s, value: now, usual: usual, trips: past.count)) }
        }
        return out.sorted { $0.signal.rawValue < $1.signal.rawValue }
    }

    /// What this trip adds to the memory. Conditions with less than two minutes don't count.
    public var summary: [String: [String: Double]] {
        var out: [String: [String: Double]] = [:]
        for (s, by) in values { for (c, list) in by where list.count >= 120 { out[s.rawValue, default: [:]][c.rawValue] = Self.median(list) } }
        return out
    }

    /// How many earlier trips there are to compare with.
    public var tripsKnown: Int { earlier.values.flatMap(\.values).map(\.count).max() ?? 0 }
    public var isLearning: Bool { tripsKnown < Self.minimumTrips }

    static func median(_ x: [Double]) -> Double {
        guard !x.isEmpty else { return 0 }
        let s = x.sorted(), n = s.count
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }
}
