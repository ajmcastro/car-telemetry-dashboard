import Foundation
import RouteWeather
import Telemetry

public enum AlertLevel: Int, Sendable, Comparable, Codable {
    case advisory = 1, caution, warning
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// The page that explains an alert.
public enum AlertPage: String, Sendable { case engine, systems, fuel, map, log }

public enum AlertKind: String, Sendable, CaseIterable, Codable {
    case coolantCritical, coolantHigh, oilCritical, oilHigh, voltageCritical, voltageLow, voltageHigh, warningLamp
    case adapterStuck, carSilent, belowReserve, fuelLow, weather, officialWarning, rest, iPadHot, adBlueLow
    case regeneration, adBlueSoon, iceRisk, coldEngine, notLikeYourCar, positionLost
}

/// What a rule found: how serious, and the values that prove it.
public struct Finding: Sendable, Equatable {
    public var level: AlertLevel
    public var value: Double?
    public var limit: Double?
    public var threat: Threat?
    public var warning: OfficialWarning?
    public var anomaly: Anomaly?
    init(_ level: AlertLevel, _ value: Double? = nil, limit: Double? = nil, threat: Threat? = nil, warning: OfficialWarning? = nil, anomaly: Anomaly? = nil) {
        self.level = level; self.value = value; self.limit = limit; self.threat = threat; self.warning = warning; self.anomaly = anomaly
    }
}

public struct Alert: Sendable, Identifiable, Equatable {
    public let kind: AlertKind
    /// Tells two alerts of one kind apart, such as rain and fog.
    public let detail: String
    public var finding: Finding
    public let page: AlertPage
    public let raised: Double
    public var acknowledged = false
    public var id: String { kind.rawValue + detail }
    public var level: AlertLevel { finding.level }
}

/// One rule. `check` gets whether it is already active, so that a value trembling around its limit doesn't switch the
/// alert on and off.
struct Rule: Sendable {
    let kind: AlertKind
    let page: AlertPage
    /// Must be true this long before anyone is disturbed.
    let hold: Double
    /// Silence after it has cleared.
    let cooldown: Double
    let check: @Sendable (Situation, _ active: Bool) -> [String: Finding]

    init(_ kind: AlertKind, _ page: AlertPage, hold: Double, cooldown: Double = 600, _ check: @escaping @Sendable (Situation, Bool) -> Finding?) {
        self.init(kind, page, hold: hold, cooldown: cooldown, many: { s, a in check(s, a).map { ["": $0] } ?? [:] })
    }

    init(_ kind: AlertKind, _ page: AlertPage, hold: Double, cooldown: Double, many: @escaping @Sendable (Situation, Bool) -> [String: Finding]) {
        self.kind = kind; self.page = page; self.hold = hold; self.cooldown = cooldown; check = many
    }

    /// True above `limit`, and until the value has fallen `back` below it.
    static func above(_ v: Double?, _ limit: Double, back: Double, _ active: Bool) -> Double? { v.flatMap { $0 >= (active ? limit - back : limit) ? $0 : nil } }
    static func below(_ v: Double?, _ limit: Double, back: Double, _ active: Bool) -> Double? { v.flatMap { $0 <= (active ? limit + back : limit) ? $0 : nil } }

    static let coolantLimit = 110.0, oilLimit = 130.0

    static let all: [Rule] = [
        Rule(.coolantCritical, .systems, hold: 5) { s, on in
            let limit = (s.profile.coolantLimit ?? coolantLimit) + 8
            return above(s.values[.coolant], limit, back: 3, on).map { Finding(.warning, $0, limit: limit) }
        },
        Rule(.coolantHigh, .systems, hold: 15) { s, on in
            let limit = s.profile.coolantLimit ?? coolantLimit
            return above(s.values[.coolant], limit, back: 4, on).map { Finding(.caution, $0, limit: limit) }
        },
        Rule(.oilCritical, .systems, hold: 5) { s, on in
            let limit = (s.profile.oilLimit ?? oilLimit) + 12
            return above(s.values[.oil], limit, back: 4, on).map { Finding(.warning, $0, limit: limit) }
        },
        Rule(.oilHigh, .systems, hold: 15) { s, on in
            let limit = s.profile.oilLimit ?? oilLimit
            return above(s.values[.oil], limit, back: 5, on).map { Finding(.caution, $0, limit: limit) }
        },
        Rule(.voltageCritical, .systems, hold: 30) { s, on in
            s.running ? below(s.values[.voltage], 11.4, back: 0.4, on).map { Finding(.warning, $0, limit: 11.4) } : nil
        },
        // Modern cars let the voltage fall on purpose while accelerating, so a low value must last.
        Rule(.voltageLow, .systems, hold: 90) { s, on in
            s.running ? below(s.values[.voltage], 12.0, back: 0.4, on).map { Finding(.caution, $0, limit: 12) } : nil
        },
        Rule(.voltageHigh, .systems, hold: 20) { s, on in above(s.values[.voltage], 15.5, back: 0.4, on).map { Finding(.caution, $0, limit: 15.5) } },
        // Every car lights the lamp before the engine starts. That is a check of the lamp, not a fault.
        Rule(.warningLamp, .log, hold: 15, cooldown: 86_400) { s, _ in s.running && s.values[.warningLamp] == 1 ? Finding(.caution) : nil },
        Rule(.adapterStuck, .log, hold: 0, cooldown: 300) { s, _ in s.adapterStuck ? Finding(.caution, s.carSilent) : nil },
        Rule(.carSilent, .log, hold: 8, cooldown: 120) { s, _ in !s.adapterStuck && s.carSilent != nil ? Finding(.advisory, s.carSilent) : nil },
        Rule(.belowReserve, .fuel, hold: 120, cooldown: 1800) { s, on in
            // An empty tank ahead is worth more than a caution about the reserve, but the words are the same.
            below(s.fuelOnArrival, s.reserve, back: 2, on).map { Finding(.caution, max(0, $0), limit: s.reserve) }
        },
        // Fuel moves in the tank, on hills above all.
        Rule(.fuelLow, .fuel, hold: 90, cooldown: 3600) { s, on in s.running ? below(s.values[.tank], 11, back: 4, on).map { Finding(.caution, $0, limit: 11) } : nil },
        Rule(.adBlueLow, .systems, hold: 60, cooldown: 14_400) { s, on in below(s.values[.adBlueLevel], 8, back: 3, on).map { Finding(.caution, $0, limit: 8) } },
        Rule(.adBlueSoon, .systems, hold: 60, cooldown: 14_400) { s, on in
            below(s.values[.adBlueLevel], 18, back: 3, on).flatMap { $0 > 8 ? Finding(.advisory, $0, limit: 18) : nil }
        },
        Rule(.weather, .map, hold: 20, cooldown: 2400, many: { s, _ in
            var out: [String: Finding] = [:]
            // The nearest of each kind, announced when there is still time to choose, but not hours before.
            for t in s.threats where t.end > s.now && t.start - s.now < (t.level > 1 ? 3600 : 1800) && out[t.kind.rawValue] == nil {
                out[t.kind.rawValue] = Finding(t.level > 1 ? .caution : .advisory, t.peak, threat: t)
            }
            return out
        }),
        Rule(.officialWarning, .map, hold: 5, cooldown: 21_600, many: { s, _ in
            var out: [String: Finding] = [:]
            for w in s.warnings where w.start - s.now < 7200 && w.end > s.now { out["\(w.kind)\(w.area)"] = Finding(w.colour == .yellow ? .advisory : .caution, warning: w) }
            return out
        }),
        // 5 °C, not 3: the sensor the car reports sits near the engine and read higher than the dashboard in the car test.
        Rule(.iceRisk, .map, hold: 60, cooldown: 3600) { s, on in s.running ? below(s.values[.outside], 5, back: 1.5, on).map { Finding(.advisory, $0, limit: 5) } : nil },
        Rule(.rest, .map, hold: 0, cooldown: 1800) { s, _ in s.drivingFor >= 7200 ? Finding(.caution, s.drivingFor) : nil },
        Rule(.iPadHot, .log, hold: 10, cooldown: 900) { s, _ in s.iPadHot ? Finding(.caution) : nil },
        Rule(.regeneration, .systems, hold: 10, cooldown: 300) { s, _ in s.running && s.values[.regeneration] == 1 ? Finding(.advisory) : nil },
        Rule(.coldEngine, .engine, hold: 3, cooldown: 600) { s, _ in
            guard let c = s.values[.coolant], c < 50, let rpm = s.values[.rpm], rpm > (s.profile.redline ?? 6000) * 0.62 else { return nil }
            return Finding(.advisory, c)
        },
        Rule(.notLikeYourCar, .systems, hold: 30, cooldown: 7200, many: { s, _ in
            Dictionary(s.anomalies.map { ($0.signal.rawValue, Finding(.advisory, $0.value, limit: $0.usual, anomaly: $0)) }, uniquingKeysWith: { a, _ in a })
        }),
        Rule(.positionLost, .map, hold: 0, cooldown: 600) { s, _ in s.positionSilent.flatMap { $0 > 60 ? Finding(.advisory, $0) : nil } },
    ]
}

/// Runs the rules. The same code runs in the car and over recorded drives on the Mac.
public struct AlertEngine: Sendable {
    public enum Event: Sendable, Equatable {
        case raised(Alert)
        /// A warning nobody has acknowledged is said again.
        case again(Alert)
        case cleared(Alert)
    }

    private struct Watch { var since: Double; var goneSince: Double? }
    private var watches: [String: Watch] = [:]
    private var quietUntil: [String: Double] = [:]
    private var quietLevel: [String: AlertLevel] = [:]
    private var spoken: [String: Double] = [:]
    private var live: [String: Alert] = [:]
    static let repeatEvery = 20.0
    /// A condition must be gone this long, so that one missing value doesn't clear an alert.
    static let clearAfter = 10.0

    public init() {}

    /// Everything active, most urgent first, then newest.
    public var active: [Alert] { live.values.sorted { $0.level != $1.level ? $0.level > $1.level : $0.raised > $1.raised } }
    /// The one alert that deserves the strip.
    public var top: Alert? { active.first { !$0.acknowledged } }

    public mutating func acknowledge(_ id: String) { live[id]?.acknowledged = true }

    public mutating func update(_ s: Situation) -> [Event] {
        var events: [Event] = []
        for rule in Rule.all {
            let prefix = rule.kind.rawValue
            let on = live.values.contains { $0.kind == rule.kind }
            let found = rule.check(s, on)
            for (detail, finding) in found.sorted(by: { $0.key < $1.key }) {
                let id = prefix + detail
                watches[id, default: Watch(since: s.now)].goneSince = nil
                if var alert = live[id] {
                    let worse = finding.level > alert.level
                    alert.finding = finding
                    if worse { alert.acknowledged = false }
                    live[id] = alert
                    if worse { spoken[id] = s.now; events.append(.raised(alert)) }
                    else if alert.level == .warning, !alert.acknowledged, s.now - (spoken[id] ?? 0) >= Self.repeatEvery {
                        spoken[id] = s.now
                        events.append(.again(alert))
                    }
                } else if s.now - watches[id]!.since >= rule.hold, s.now >= quietUntil[id] ?? 0 || finding.level > quietLevel[id] ?? .warning {
                    let alert = Alert(kind: rule.kind, detail: detail, finding: finding, page: rule.page, raised: s.now)
                    live[id] = alert
                    spoken[id] = s.now
                    events.append(.raised(alert))
                }
            }
            for id in watches.keys where id.hasPrefix(prefix) && found[String(id.dropFirst(prefix.count))] == nil {
                guard let alert = live[id] else { watches[id] = nil; continue }
                guard alert.kind == rule.kind else { continue }
                let gone = watches[id]?.goneSince ?? s.now
                watches[id]?.goneSince = gone
                if s.now - gone >= Self.clearAfter {
                    live[id] = nil
                    watches[id] = nil
                    quietUntil[id] = s.now + rule.cooldown
                    quietLevel[id] = alert.level
                    events.append(.cleared(alert))
                }
            }
        }
        // The stronger alert says it all.
        for (strong, weak) in [(AlertKind.coolantCritical, AlertKind.coolantHigh), (.oilCritical, .oilHigh), (.voltageCritical, .voltageLow)] where live[strong.rawValue] != nil {
            live[weak.rawValue]?.acknowledged = true
        }
        return events
    }
}
