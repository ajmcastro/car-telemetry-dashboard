import Foundation
import OBDKit

/// Everything the app can show or judge, whatever it comes from. Pages and alerts use only these names.
public enum Signal: String, CaseIterable, Codable, Sendable {
    // FLY
    case speed, rpm, gear, pedal
    // ENGINE
    case load, torquePercent, frictionPercent, referenceTorque, airFlow, intakePressure, turboVanes, throttle, ignitionAdvance
    case lambda, shortTrim, longTrim, railPressure
    // SYSTEMS
    case coolant, oil, intakeAir, chargeAir, catalyst, exhaust, voltage, filterPressure, regeneration, regenerationTrigger
    case adBlueLevel, adBlueQuality, adBlueTemperature, warningLamp
    // FUEL
    case tank, fuelRate, hybridCharge, hybridCurrent, hybridVoltage
    // LOG
    case odometer, outside, barometer, runTime
    // Computed
    case torque, power, boost, consumption
    // Not from the car: the iPad's motion sensors (g) and the position (%)
    case acceleration, cornering, gradient

    /// How often a value is wanted, unless a page asks for more.
    public enum Pace: Sendable { case fast, page, slow, once, computed }

    struct Info {
        var unit: String
        var pace: Pace
        /// Values outside this are measuring errors and are thrown away.
        var range: ClosedRange<Double>
        /// Where to get it, best first.
        var sources: [FieldID] = []
        /// Alerts depend on it.
        var essential = false
    }

    var info: Info {
        switch self {
        case .speed: Info(unit: "km/h", pace: .fast, range: 0...255, sources: [.init(0x0D)], essential: true)
        case .rpm: Info(unit: "rpm", pace: .fast, range: 0...10_000, sources: [.init(0x0C)], essential: true)
        case .gear: Info(unit: "", pace: .fast, range: 0...12, sources: [.init(0xA4, 1)])
        case .pedal: Info(unit: "%", pace: .fast, range: 0...100, sources: [.init(0x49)])
        case .load: Info(unit: "%", pace: .page, range: 0...100, sources: [.init(0x04)])
        case .torquePercent: Info(unit: "%", pace: .fast, range: -125...130, sources: [.init(0x62)])
        case .frictionPercent: Info(unit: "%", pace: .page, range: -125...130, sources: [.init(0x8E)])
        case .referenceTorque: Info(unit: "Nm", pace: .once, range: 1...3000, sources: [.init(0x63)])
        case .airFlow: Info(unit: "g/s", pace: .page, range: 0...650, sources: [.init(0x10), .init(0x66, 1)])
        case .intakePressure: Info(unit: "kPa", pace: .page, range: 0...500, sources: [.init(0x0B), .init(0x87, 1)])
        case .turboVanes: Info(unit: "%", pace: .slow, range: 0...100, sources: [.init(0x71, 2)])
        case .throttle: Info(unit: "%", pace: .page, range: 0...100, sources: [.init(0x11)])
        case .ignitionAdvance: Info(unit: "°", pace: .page, range: -64...64, sources: [.init(0x0E)])
        case .lambda: Info(unit: "", pace: .page, range: 0...8, sources: [.init(0x34), .init(0x8C, 5)])
        case .shortTrim: Info(unit: "%", pace: .slow, range: -100...100, sources: [.init(0x06)])
        case .longTrim: Info(unit: "%", pace: .slow, range: -100...100, sources: [.init(0x07)])
        case .railPressure: Info(unit: "kPa", pace: .slow, range: 0...350_000, sources: [.init(0x23), .init(0x59), .init(0x6D, 2)])
        case .coolant: Info(unit: "°C", pace: .slow, range: -39...180, sources: [.init(0x05), .init(0x67, 1)], essential: true)
        case .oil: Info(unit: "°C", pace: .slow, range: -39...200, sources: [.init(0x5C)], essential: true)
        case .intakeAir: Info(unit: "°C", pace: .slow, range: -39...150, sources: [.init(0x0F), .init(0x68, 1)])
        case .chargeAir: Info(unit: "°C", pace: .slow, range: -39...200, sources: [.init(0x77, 1)])
        case .catalyst: Info(unit: "°C", pace: .slow, range: -39...1500, sources: [.init(0x3C)])
        case .exhaust: Info(unit: "°C", pace: .slow, range: -39...1500, sources: [.init(0x78, 1)])
        case .voltage: Info(unit: "V", pace: .slow, range: 5...20, sources: [.init(0x42)], essential: true)
        case .filterPressure: Info(unit: "kPa", pace: .slow, range: -50...100, sources: [.init(0x7A, 1)])
        case .regeneration: Info(unit: "", pace: .slow, range: 0...1, sources: [.init(0x8B, 2)], essential: true)
        case .regenerationTrigger: Info(unit: "%", pace: .slow, range: 0...100, sources: [.init(0x8B, 6)])
        case .adBlueLevel: Info(unit: "%", pace: .slow, range: 0...100, sources: [.init(0x85, 3)], essential: true)
        case .adBlueQuality: Info(unit: "%", pace: .slow, range: 0...64, sources: [.init(0x9B, 1)])
        case .adBlueTemperature: Info(unit: "°C", pace: .slow, range: -39...100, sources: [.init(0x9B, 2)])
        case .warningLamp: Info(unit: "", pace: .slow, range: 0...1, sources: [.init(0x01)], essential: true)
        case .tank: Info(unit: "%", pace: .slow, range: 0...100, sources: [.init(0x2F)], essential: true)
        case .fuelRate: Info(unit: "L/h", pace: .page, range: 0...200, sources: [.init(0x5E), .init(0x9D)])
        case .hybridCharge: Info(unit: "%", pace: .slow, range: 0...100, sources: [.init(0x5B)])
        case .hybridCurrent: Info(unit: "A", pace: .page, range: -1000...1000, sources: [.init(0x9A, 4)])
        case .hybridVoltage: Info(unit: "V", pace: .page, range: 1...1000, sources: [.init(0x9A, 3)])
        case .odometer: Info(unit: "km", pace: .slow, range: 0...5_000_000, sources: [.init(0xA6)])
        case .outside: Info(unit: "°C", pace: .slow, range: -39...70, sources: [.init(0x46)])
        case .barometer: Info(unit: "kPa", pace: .slow, range: 40...120, sources: [.init(0x33)])
        case .runTime: Info(unit: "s", pace: .slow, range: 0...65_535, sources: [.init(0x1F)])
        case .torque: Info(unit: "Nm", pace: .computed, range: -1000...3000)
        case .power: Info(unit: "kW", pace: .computed, range: -500...1500)
        case .boost: Info(unit: "kPa", pace: .computed, range: -110...400)
        case .consumption: Info(unit: "L/100 km", pace: .computed, range: 0...200)
        case .acceleration, .cornering: Info(unit: "g", pace: .computed, range: -3...3)
        case .gradient: Info(unit: "%", pace: .computed, range: -40...40)
        }
    }

    public var unit: String { info.unit }
    public var pace: Pace { info.pace }
}

/// Which PID supplies each signal in one particular car, and how often to ask.
public struct SignalPlan: Sendable, Equatable {
    public let sources: [Signal: FieldID]

    public init(car: CarDescription, profile: CarProfile) {
        let supported = car.supported
        var found: [Signal: FieldID] = [:]
        for s in Signal.allCases {
            let usual = s.info.sources
            let preferred = profile.sources?[s.rawValue].flatMap { name in usual.first { $0.description == name } }
            found[s] = ([preferred].compactMap { $0 } + usual).first { supported.contains($0.pid) }
        }
        sources = found
    }

    /// Seconds between answers. The fast values are wanted more often than any car can manage, so they get
    /// whatever the others leave.
    static func interval(_ pace: Signal.Pace) -> Double? {
        switch pace { case .fast: 0.1; case .page: 1; case .slow: 5; case .once, .computed: nil }
    }

    /// - Parameter focus: signals of the page on screen; slow ones among them are asked for every second.
    public func items(focus: Set<Signal> = []) -> [PollItem] {
        var items: [PollItem] = []
        for s in Signal.allCases {
            guard let pid = sources[s]?.pid else { continue }
            var interval = Self.interval(s.pace)
            if focus.contains(s), let i = interval { interval = min(i, 1) }
            if let at = items.firstIndex(where: { $0.pid == pid }) {
                // Several signals in one PID: the most demanding decides.
                items[at].interval = [items[at].interval, interval].compactMap { $0 }.min()
                items[at].essential = items[at].essential || s.info.essential
            } else {
                items.append(PollItem(pid, every: interval, essential: s.info.essential))
            }
        }
        return items
    }
}
