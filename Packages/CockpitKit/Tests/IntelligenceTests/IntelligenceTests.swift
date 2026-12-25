import Foundation
import OBDKit
@testable import RouteWeather
import Telemetry
import Testing
@testable import Trips
@testable import Intelligence

@Suite struct AlertTests {
    /// Runs one situation per second and returns what happened, with the second it happened.
    func run(_ engine: inout AlertEngine, _ seconds: Range<Int>, _ make: (Int) -> Situation) -> [(Int, AlertEngine.Event)] {
        seconds.flatMap { s in engine.update(make(s)).map { (s, $0) } }
    }

    func situation(_ s: Int, _ v: [Signal: Double]) -> Situation {
        Situation(now: Double(s), values: [.rpm: 2000, .speed: 80, .voltage: 14, .coolant: 90].merging(v) { $1 })
    }

    @Test func aNormalDriveIsSilent() {
        var e = AlertEngine()
        #expect(run(&e, 0..<3600) { situation($0, [:]) }.isEmpty)
    }

    @Test func heatMustLastAndThenClears() {
        var e = AlertEngine()
        let events = run(&e, 0..<200) { s in situation(s, [.coolant: (20..<25).contains(s) || (50..<100).contains(s) ? 112 : 90]) }
        // Five seconds are no alert. Fifty are, once.
        #expect(events.count == 2)
        guard case (65, .raised(let a)) = events[0], a.kind == .coolantHigh, a.level == .caution else { Issue.record("\(events)"); return }
        guard case (_, .cleared) = events[1] else { Issue.record("\(events)"); return }
    }

    @Test func aValueTremblingAtTheLimitIsOneAlert() {
        var e = AlertEngine()
        let events = run(&e, 0..<600) { s in situation(s, [.coolant: s < 60 ? 111 : (s % 2 == 0 ? 109 : 111)]) }
        #expect(events.count == 1)
    }

    @Test func warningsRepeatUntilAcknowledged() {
        var e = AlertEngine()
        var again = 0
        for s in 0..<120 {
            for case .again(let a) in e.update(situation(s, [.coolant: 121])) {
                #expect(a.kind == .coolantCritical)
                again += 1
                if again == 2 { e.acknowledge(a.id) }
            }
        }
        #expect(again == 2)
        #expect(e.top == nil && !e.active.isEmpty)
    }

    @Test func lowVoltageNeedsARunningEngine() {
        var e = AlertEngine()
        #expect(run(&e, 0..<600) { situation($0, [.rpm: 0, .speed: 0, .voltage: 11.2]) }.isEmpty)
        #expect(!run(&e, 600..<800) { situation($0, [.voltage: 11.2]) }.isEmpty)
    }

    @Test func lampCheckBeforeTheStartIsNoFault() {
        var e = AlertEngine()
        #expect(run(&e, 0..<60) { situation($0, [.rpm: $0 < 50 ? 0 : 800, .speed: 0, .warningLamp: $0 < 54 ? 1 : 0]) }.isEmpty)
    }

    @Test func weatherIsAnnouncedInTimeAndOnce() {
        var e = AlertEngine()
        let rain = Threat(kind: .rain, level: 2, from: 50_000, to: 70_000, start: 5000, end: 6000, peak: 9)
        let events = run(&e, 0..<7000) { s in var x = situation(s, [:]); x.threats = [rain]; return x }
        #expect(events.count == 2)
        guard case (let at, .raised(let a)) = events[0] else { Issue.record("\(events)"); return }
        #expect(abs(at - 1421) <= 2)
        #expect(AlertText(a, .english, now: 5000 - 720, along: 26_000).spoken == "Heavy rain in 24 km. Slow down, keep more distance.")
        #expect(AlertText(a, .portuguese, now: 5000 - 720).title == "Chuva forte daqui a 12 min")
    }

    /// For every rule: a situation where it must speak, and one just short of it where it must not.
    /// A new rule without an entry fails here.
    @Test(arguments: AlertKind.allCases) func everyRuleFiresAndKeepsQuiet(_ kind: AlertKind) {
        typealias Edit = (inout Situation) -> Void
        func set(_ s: Signal, _ v: Double) -> Edit { { $0.values[s] = v } }
        func rain(_ start: Double) -> Edit { { $0.threats = [Threat(kind: .rain, level: 2, from: 0, to: 9, start: $0.now + start, end: $0.now + start + 600, peak: 9)] } }
        func official(_ start: Double) -> Edit { { $0.warnings = [OfficialWarning(colour: .orange, kind: "Vento", area: "Faro", text: "", start: start, end: 1e9)] } }
        let (fires, quiet): (Edit, Edit) = switch kind {
        case .coolantCritical: (set(.coolant, 119), set(.coolant, 116))
        case .coolantHigh: (set(.coolant, 111), set(.coolant, 108))
        case .oilCritical: (set(.oil, 143), set(.oil, 140))
        case .oilHigh: (set(.oil, 131), set(.oil, 128))
        case .voltageCritical: (set(.voltage, 11.3), set(.voltage, 11.6))
        case .voltageLow: (set(.voltage, 11.9), set(.voltage, 12.2))
        case .voltageHigh: (set(.voltage, 15.7), set(.voltage, 15.2))
        case .warningLamp: (set(.warningLamp, 1), set(.warningLamp, 0))
        case .adapterStuck: ({ $0.adapterStuck = true; $0.carSilent = 40 }, { $0.carSilent = 40 })
        // A stuck adapter has its own words; saying both would be noise.
        case .carSilent: ({ $0.carSilent = 20 }, { $0.carSilent = 20; $0.adapterStuck = true })
        case .belowReserve: ({ $0.fuelOnArrival = 6 }, { $0.fuelOnArrival = 9 })
        case .fuelLow: (set(.tank, 10), set(.tank, 13))
        case .weather: (rain(1800), rain(5400))
        case .officialWarning: (official(6000), official(12_000))
        case .rest: ({ $0.drivingFor = 7300 }, { $0.drivingFor = 6900 })
        case .iPadHot: ({ $0.iPadHot = true }, { $0.iPadHot = false })
        case .adBlueLow: (set(.adBlueLevel, 7), set(.adBlueLevel, 10))
        case .adBlueSoon: (set(.adBlueLevel, 17), set(.adBlueLevel, 20))
        case .regeneration: (set(.regeneration, 1), set(.regeneration, 0))
        case .iceRisk: (set(.outside, 4), set(.outside, 6))
        case .coldEngine: ({ $0.values[.coolant] = 40; $0.values[.rpm] = 4500 }, { $0.values[.coolant] = 40; $0.values[.rpm] = 3000 })
        case .notLikeYourCar: ({ $0.anomalies = [Anomaly(signal: .coolant, value: 101, usual: 89, trips: 8)] }, { $0.anomalies = [] })
        case .positionLost: ({ $0.positionSilent = 70 }, { $0.positionSilent = 50 })
        }
        func kinds(_ edit: Edit) -> Set<AlertKind> {
            var e = AlertEngine()
            return Set(run(&e, 0..<200) { s in var x = situation(s, [:]); edit(&x); return x }.compactMap { if case .raised(let a) = $0.1 { a.kind } else { nil } })
        }
        #expect(kinds(fires).contains(kind))
        #expect(!kinds(quiet).contains(kind))
    }

    @Test func everyAlertHasWordsInBothLanguages() {
        for kind in AlertKind.allCases {
            let f = Finding(.caution, 42, limit: 40, threat: Threat(kind: .fog, level: 1, from: 0, to: 1, start: 0, end: 1, peak: 1),
                            warning: OfficialWarning(colour: .yellow, kind: "Vento", area: "Faro", text: "", start: 0, end: 1),
                            anomaly: Anomaly(signal: .coolant, value: 99, usual: 90, trips: 6))
            let a = Alert(kind: kind, detail: "", finding: f, page: .engine, raised: 0)
            let en = AlertText(a, .english, now: 0), pt = AlertText(a, .portuguese, now: 0)
            #expect(!en.title.isEmpty && !pt.title.isEmpty)
            #expect(kind == .iPadHot || en.title != pt.title || kind == .adBlueSoon, "\(kind)")
        }
        for s in Signal.allCases { #expect(!s.name(.portuguese).isEmpty) }
    }
}

@Suite struct PhaseTests {
    @Test func followsADrive() {
        var d = PhaseDetector(), seen: [DrivingPhase] = [.parked]
        for s in 0..<3000 {
            let speed = Double(s < 30 ? 0 : s < 600 ? 40 : s < 2400 ? 120 : s < 2700 ? 40 : 0)
            let p = d.update([.rpm: s < 10 || s > 2800 ? 0 : 1500, .speed: speed, .coolant: min(90, 15 + Double(s) / 5)], toGo: s < 2400 ? 60_000 : Double(max(0, 2700 - s)) * 11, at: Double(s))
            if seen.last != p { seen.append(p) }
        }
        #expect(seen == [.parked, .start, .warmUp, .town, .cruise, .town, .arrival, .parked], "\(seen)")
    }

    @Test func aTrafficLightIsNotParking() {
        var d = PhaseDetector()
        for s in 0..<400 { _ = d.update([.rpm: 1500, .speed: 45, .coolant: 90], toGo: nil, at: Double(s)) }
        // The engine of a hybrid stops at the light.
        for s in 400..<440 { #expect(d.update([.rpm: 0, .speed: 0, .coolant: 90], toGo: nil, at: Double(s)) == .town) }
    }

    @Test func aMovingCarIsNeverParked() {
        var d = PhaseDetector()
        for s in 0..<20 { _ = d.update([.rpm: 0, .speed: 0, .coolant: 85], toGo: nil, at: Double(s)) }
        #expect(d.update([.rpm: 1500, .speed: 20, .coolant: 85], toGo: nil, at: 20) == .town)
    }

    @Test func onlyARealPauseCounts() {
        var r = RestTimer()
        for s in 0..<7200 { r.update(moving: s % 600 > 60, at: Double(s)) }
        #expect(r.driving > 7000)
        for s in 7200..<7900 { r.update(moving: false, at: Double(s)) }
        #expect(r.driving == 0)
    }
}

@Suite struct FuelTests {
    let car = CarProfile.bundled.first { $0.id == "mazda-cx5-2026" }!

    @Test func physicsIsInTheRightRange() {
        let p = FuelPredictor(car)
        func per100(_ kmh: Double, climb: Double = 0, wind: Double = 0) -> Double { p.litres(.init(distance: 100_000, time: 360_000 / kmh, climb: climb, headwind: wind)) }
        #expect(per100(90) > 4.5 && per100(90) < 7.5, "\(per100(90))")
        #expect(per100(120) > per100(90) + 1 && per100(120) < 10.5, "\(per100(120))")
        #expect(per100(25) > per100(60), "town costs more: \(per100(25))")
        #expect(per100(90, climb: 1000) > per100(90) + 0.8 && per100(90, climb: 1000) < per100(90) + 3)
        #expect(per100(120, wind: 40) > per100(120) + 1.5 && per100(120, wind: -40) < per100(120) - 1)
    }

    @Test func learnsFromTrips() {
        var p = FuelPredictor(car)
        let s = FuelPredictor.Stretch(distance: 50_000, time: 2_400)
        let plain = p.litres(s)
        p.learn((0..<10).map { _ in (s, litres: plain * 1.2) })
        #expect(abs(p.litres(s) / plain - 1.18) < 0.02)
        p.learn([(FuelPredictor.Stretch(distance: 900, time: 200), litres: 3)])
        #expect(p.factor == 1)
    }

    @Test func gaugeIsSteadyButSeesRefuelling() {
        var g = TankGauge(), out: [Double] = []
        for s in 0..<600 { out.append(g.update(percent: 50 + (s % 20 < 10 ? 2 : -2), capacity: 50, used: 0.001, at: Double(s))) }
        #expect(out.dropFirst(300).allSatisfy { abs($0 - 25) < 1 })
        for s in 600..<640 { _ = g.update(percent: 95, capacity: 50, used: 0, at: Double(s)) }
        #expect(abs(g.litres! - 47.5) < 0.5)
    }
}

@Suite struct BaselineTests {
    /// Twenty minutes at one speed.
    func trip(_ b: inout Baseline, coolant: Double) -> [Anomaly] {
        var last: [Anomaly] = []
        for s in 0..<1200 { last = b.add([.rpm: 2000, .speed: 80, .coolant: coolant + Double(s % 3) - 1, .voltage: 14]) }
        return last
    }

    func learned(_ n: Int) -> Baseline {
        var all: [String: [String: [Double]]] = [:]
        for i in 0..<n {
            var b = Baseline()
            _ = trip(&b, coolant: 88 + Double(i % 3))
            for (s, by) in b.summary { for (c, v) in by { all[s, default: [:]][c, default: []].append(v) } }
        }
        return Baseline(earlier: all)
    }

    @Test func staysSilentWhileLearning() {
        var b = learned(4)
        #expect(b.isLearning && trip(&b, coolant: 104).isEmpty)
    }

    @Test func coldTripsTeachNothing() {
        var b = Baseline()
        _ = trip(&b, coolant: 62)
        #expect(b.summary.isEmpty)
    }

    @Test func noticesARealChangeOnly() {
        var same = learned(8), hot = learned(8)
        #expect(trip(&same, coolant: 91).isEmpty)
        let a = trip(&hot, coolant: 101)
        #expect(a.map(\.signal) == [.coolant] && a[0].usual == 89 && a[0].value == 101)
    }
}

@Suite struct WordTests {
    @Test func briefingSaysWhatIsKnown() {
        var b = Briefing()
        b.destination = "Porto"; b.distance = 313_000; b.time = 11_100; b.fuelOnArrival = 5.2; b.reserve = 8
        b.threats = [Threat(kind: .rain, level: 2, from: 1, to: 2, start: 3_600, end: 5_000, peak: 9)]
        let en = b.text(.english, now: 0), pt = b.text(.portuguese, now: 0)
        #expect(en == ["313 km to Porto, about 3 h 05.", "Heavy rain after 1 h 00.", "Fuel is short: 5 L on arrival, your reserve is 8 L.", "The car reports nothing unusual."])
        #expect(pt.count == 4 && pt[1] == "Chuva forte daqui a 1 h 00.")
    }

    @Test func debriefComparesTheSameWay() {
        func trip(_ id: Int64, _ fuel: Double) -> Trip {
            var t = Trip(id: id, vehicle: "a", start: 0, last: 3600)
            t.ended = true; t.distance = 60_000; t.fuel = fuel; t.fuelKnown = true; t.moving = 3500
            return t
        }
        let d = Debrief(trip(4, 4.6), among: [trip(1, 4), trip(2, 4), trip(3, 4), trip(4, 4.6)], sameWay: [1, 2, 3], price: 1.8)
        #expect(d.text(.english) == ["60.0 km in 1 h 00.", "4.6 L, 7.7 L/100 km, about 8.28 €.", "15 % more than usual on this way."])
        #expect(d.text(.portuguese)[1].contains("4,6 L, 7,7 L/100 km"))
    }

    @Test func modelMayNotTouchNumbers() {
        let facts = "Heavy rain after 25 min. 5.2 L on arrival."
        #expect(NumberGuard.allows("Expect heavy rain in 25 min, and you arrive with 5,2 L.", facts: facts))
        #expect(!NumberGuard.allows("Expect heavy rain in 30 min, and you arrive with 5.2 L.", facts: facts))
        #expect(!NumberGuard.allows("Expect heavy rain soon.", facts: facts))
        #expect(!NumberGuard.allows("Rain in 25 min, 5.2 L left, about twenty more minutes.", facts: facts))
    }

    @Test func codesHaveMeanings() {
        #expect(CodeText.meaning("P0420", .portuguese).contains("catalisador"))
        #expect(CodeText.meaning("P1456", .english).contains("maker's own"))
        #expect(CodeText.meaning("U0999", .english) == "Network between control units")
    }
}
