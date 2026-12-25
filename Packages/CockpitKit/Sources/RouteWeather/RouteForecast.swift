import Foundation
import Geo

public enum ThreatKind: String, Sendable, CaseIterable, Codable { case rain, snow, fog, crosswind, ice, heat, glare }

/// How much it asks of the driver: 1 worth knowing, 2 worth acting on.
public struct Threat: Sendable, Equatable, Identifiable {
    public var kind: ThreatKind
    public var level: Int
    /// Metres along the route from its start. Zero for both when no route is known.
    public var from: Double
    public var to: Double
    /// When the car gets there and when it leaves it, seconds since 1970.
    public var start: Double
    public var end: Double
    /// The strongest value met: mm/h, cm/h, metres of view, km/h or °C, depending on the kind.
    public var peak: Double
    public var id: String { "\(kind.rawValue)-\(Int(from / 1000))-\(Int(start / 600))" }
}

/// The weather at one point when the car gets there.
public struct RouteSample: Sendable, Equatable {
    public var along: Double
    public var place: Coordinate
    public var heading: Double?
    public var eta: Double
    public var weather: HourForecast
    public var sun: (elevation: Double, azimuth: Double)
    public static func == (a: Self, b: Self) -> Bool { a.along == b.along && a.eta == b.eta && a.weather == b.weather }

    public var headwind: Double? { heading.map { HourForecast.split(wind: weather.wind, from: weather.windFrom, heading: $0).head } }
    public var crosswind: Double? { heading.map { HourForecast.split(wind: weather.gust, from: weather.windFrom, heading: $0).cross } }

    /// What this point asks of the driver.
    var findings: [(ThreatKind, Int, Double)] {
        var out: [(ThreatKind, Int, Double)] = []
        let w = weather
        if w.snow >= 0.1 { out.append((.snow, w.snow >= 0.5 ? 2 : 1, w.snow)) }
        // The usual limits for moderate and heavy rain.
        else if w.rain >= 7.6 { out.append((.rain, 2, w.rain)) } else if w.rain >= 1 { out.append((.rain, 1, w.rain)) }
        if let v = w.visibility, v < 1000 { out.append((.fog, v < 200 ? 2 : 1, v)) }
        // Without a route the direction is unknown, so the full gust counts.
        let across = heading == nil ? w.gust : crosswind ?? 0
        if across >= 50 { out.append((.crosswind, across >= 70 ? 2 : 1, across)) }
        // The road can be colder than the air by some degrees on a clear night.
        let wet = w.rain > 0 || w.humidity >= 90
        if w.temperature <= 3, wet { out.append((.ice, w.temperature <= 1 ? 2 : 1, w.temperature)) }
        if w.temperature >= 38 { out.append((.heat, 1, w.temperature)) }
        if let heading, w.cloud < 60, w.rain < 0.5, sun.elevation > 0, sun.elevation < 15, abs(Angle.difference(heading, sun.azimuth)) < 25 {
            out.append((.glare, 1, sun.elevation))
        }
        return out
    }
}

public struct RouteForecast: Sendable, Equatable {
    public let samples: [RouteSample]
    public let threats: [Threat]
    /// When the forecast was fetched. Old forecasts stay useful for a while, but must say how old they are.
    public let made: Double
    public let hasRoute: Bool

    /// Points to ask the weather for: every 10 km, or at most 40.
    public static func places(on path: RoutePath, from start: Double) -> [Double] {
        let rest = max(0, path.length - start)
        let n = min(40, max(2, Int(((rest - 100) / 10_000).rounded(.up)) + 1))
        return (0..<n).map { start + rest * Double($0) / Double(n - 1) }
    }

    /// - Parameters:
    ///   - hours: the forecast at each of `points`.
    ///   - speed: metres per second expected on the rest of the route. Being slower than planned moves every arrival.
    public init(path: RoutePath, points: [Double], hours: [[HourForecast]], position: Double, speed: Double, now: Double, made: Double) {
        samples = zip(points, hours).compactMap { along, list in
            guard along >= position - 5_000, let place = path.point(at: along) else { return nil }
            let eta = now + max(0, along - position) / max(speed, 1)
            guard let w = Self.weather(at: eta, in: list) else { return nil }
            return RouteSample(along: along, place: place, heading: path.bearing(at: along), eta: eta, weather: w,
                               sun: Sun.position(at: place, Date(timeIntervalSince1970: eta)))
        }
        threats = Self.merge(samples, last: path.length)
        self.made = made
        hasRoute = true
    }

    /// Without a destination: the coming hours at the place where the car is. The app doesn't pretend to know the road.
    public init(here place: Coordinate, hours: [HourForecast], now: Double, made: Double) {
        samples = (0...6).compactMap { h in
            let t = now + Double(h) * 3600
            guard let w = Self.weather(at: t, in: hours) else { return nil }
            return RouteSample(along: 0, place: place, heading: nil, eta: t, weather: w, sun: Sun.position(at: place, Date(timeIntervalSince1970: t)))
        }
        threats = Self.merge(samples, last: 0)
        self.made = made
        hasRoute = false
    }

    /// Rain belongs to its whole hour; the rest changes gradually between hours.
    static func weather(at t: Double, in hours: [HourForecast]) -> HourForecast? {
        guard let i = hours.firstIndex(where: { $0.time >= t }) else {
            // Up to an hour past the end the last value still says something.
            return hours.last.flatMap { t - $0.time <= 3600 ? $0 : nil }
        }
        var w = hours[i]
        guard i > 0 else { return w.time - t <= 3600 ? w : nil }
        let a = hours[i - 1], k = (t - a.time) / (w.time - a.time)
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * k }
        w.temperature = mix(a.temperature, w.temperature)
        w.humidity = mix(a.humidity, w.humidity)
        w.cloud = mix(a.cloud, w.cloud)
        w.windFrom = Angle.wrap(a.windFrom + Angle.difference(a.windFrom, w.windFrom) * k)
        w.wind = mix(a.wind, w.wind)
        w.gust = mix(a.gust, w.gust)
        if let x = a.visibility, let y = w.visibility { w.visibility = mix(x, y) }
        w.time = t
        return w
    }

    /// Neighbouring points with the same trouble are one stretch, which reaches halfway to the next point without it.
    static func merge(_ s: [RouteSample], last: Double) -> [Threat] {
        var out: [Threat] = []
        for kind in ThreatKind.allCases {
            var open: Threat?
            for i in s.indices {
                guard let (_, level, value) = s[i].findings.first(where: { $0.0 == kind }) else {
                    if let t = open { out.append(t) }
                    open = nil
                    continue
                }
                func half(_ j: Int, _ f: (RouteSample) -> Double) -> Double { s.indices.contains(j) ? (f(s[i]) + f(s[j])) / 2 : f(s[i]) }
                let until = (half(i + 1, \.along), half(i + 1, \.eta))
                if var t = open {
                    t.to = until.0; t.end = until.1; t.level = max(t.level, level)
                    // For view and cold the worst is the lowest.
                    t.peak = kind == .fog || kind == .ice || kind == .glare ? min(t.peak, value) : max(t.peak, value)
                    open = t
                } else {
                    open = Threat(kind: kind, level: level, from: half(i - 1, \.along), to: until.0, start: half(i - 1, \.eta), end: until.1, peak: value)
                }
            }
            if let t = open { out.append(t) }
        }
        return out.sorted { $0.start != $1.start ? $0.start < $1.start : $0.level > $1.level }
    }

    /// The mean wind against the car on the rest of the route, for the fuel estimate.
    public var meanHeadwind: Double? {
        let h = samples.compactMap(\.headwind)
        return h.isEmpty ? nil : h.reduce(0, +) / Double(h.count)
    }
    public var meanTemperature: Double? { samples.isEmpty ? nil : samples.map(\.weather.temperature).reduce(0, +) / Double(samples.count) }
}
