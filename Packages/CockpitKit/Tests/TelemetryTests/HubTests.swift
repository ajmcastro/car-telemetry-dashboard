import Foundation
import OBDKit
import OBDSimulator
import Testing
@testable import Telemetry

@Suite struct CarProfileTests {
    static func car(_ vin: String?, fuel: Int?, pids: Set<UInt8> = []) -> CarDescription {
        var c = CarDescription(); c.vin = vin; c.fuelType = fuel; c.units = [0x10: pids]; return c
    }

    @Test func bundledProfilesAreSound() {
        #expect(CarProfile.bundled.map(\.id) == ["mazda-cx5-2026", "mazda-cx60-diesel", "mazda-mx5-nd-15"])
        for p in CarProfile.bundled {
            #expect(!p.vinPrefixes.isEmpty && p.vinPrefixes.allSatisfy { (3...8).contains($0.count) }, "\(p.id)")
            for (signal, source) in p.sources ?? [:] {
                #expect(Signal(rawValue: signal)?.info.sources.contains { $0.description == source } == true, "\(p.id): \(signal)")
            }
        }
    }

    @Test func picksByVINAndFuel() {
        #expect(CarProfile.matching(Self.car("JMZKH0TESTCAR0000", fuel: 4)).id == "mazda-cx60-diesel")
        // Same model, another engine: the diesel's profile would be wrong.
        let other = CarProfile.matching(Self.car("JMZKH0TESTCAR0000", fuel: 1))
        #expect(other.id == "unknown" && other.fuel == .petrol)
        #expect(CarProfile.matching(Self.car(nil, fuel: 4)).fuel == .diesel)
        #expect(CarProfile.matching(Self.car("WVWZZZTESTCAR0000", fuel: nil)) == .unknown)
    }
}

@Suite struct SignalPlanTests {
    @Test func everySourceCanBeDecoded() {
        for s in Signal.allCases {
            #expect(s.pace == .computed ? s.info.sources.isEmpty : !s.info.sources.isEmpty, "\(s)")
            for f in s.info.sources { #expect(PIDTable.knows(f), "\(s) \(f)") }
        }
    }

    @Test func takesTheBestSourceTheCarHas() {
        let new = SignalPlan(car: CarProfileTests.car(nil, fuel: 4, pids: [0x66, 0x87, 0x8C]), profile: .unknown)
        #expect(new.sources[.airFlow] == FieldID(0x66, 1) && new.sources[.lambda] == FieldID(0x8C, 5) && new.sources[.speed] == nil)
        var p = CarProfile.unknown; p.sources = ["airFlow": "66.1"]
        let both = CarProfileTests.car(nil, fuel: 1, pids: [0x10, 0x66])
        #expect(SignalPlan(car: both, profile: .unknown).sources[.airFlow] == FieldID(0x10))
        #expect(SignalPlan(car: both, profile: p).sources[.airFlow] == FieldID(0x66, 1))
    }

    @Test func onePIDIsAskedOnceAtTheHighestPace() {
        let plan = SignalPlan(car: CarProfileTests.car(nil, fuel: 4, pids: [0x0D, 0x05, 0x8B, 0x9A, 0x63]), profile: .unknown)
        let items = Dictionary(uniqueKeysWithValues: plan.items(focus: [.coolant]).map { ($0.pid, $0) })
        #expect(items.count == 5)
        #expect(items[0x0D]?.interval == 0.1 && items[0x05]?.interval == 1 && items[0x8B]?.interval == 5 && items[0x9A]?.interval == 1)
        #expect(items[0x63] == PollItem(0x63, every: nil))
        #expect(items[0x8B]?.essential == true)
    }
}

@Suite struct TelemetryHubTests {
    static func hub(_ pids: Set<UInt8>, _ profile: CarProfile = .unknown) -> TelemetryHub {
        var h = TelemetryHub()
        h.start(plan: SignalPlan(car: CarProfileTests.car(nil, fuel: 1, pids: pids), profile: profile), profile: profile)
        return h
    }
    static func profile(_ id: String) -> CarProfile { CarProfile.bundled.first { $0.id == id }! }

    @Test func ageTurnsValuesStale() {
        var h = Self.hub([0x0D, 0x05])
        h.add([FieldID(0x0D): 80, FieldID(0x05): 90], at: 100)
        #expect(h.reading(.speed, at: 101) == .init(value: 80, age: 1, quality: .live))
        #expect(h.reading(.speed, at: 102)?.quality == .stale && h.current(.speed, at: 102) == nil)
        #expect(h.reading(.coolant, at: 110)?.quality == .live && h.reading(.coolant, at: 130)?.quality == .stale)
        #expect(h.reading(.oil, at: 100) == nil)
    }

    @Test func throwsImpossibleValuesAway() {
        var h = Self.hub([0x0C, 0x42])
        h.add([FieldID(0x0C): 800, FieldID(0x42): 13.9], at: 1)
        h.add([FieldID(0x0C): 16_383, FieldID(0x42): 0], at: 2)
        #expect(h.current(.rpm, at: 2) == 800 && h.current(.voltage, at: 2) == 13.9 && h.rejected == 2)
    }

    @Test func keepsTwoMinutes() {
        var h = Self.hub([0x0D])
        for t in 0..<400 { h.add([FieldID(0x0D): Double(t % 100)], at: Double(t)) }
        let points = h.history(.speed, at: 399)
        #expect(points.first?.time == 279 && points.last?.time == 399 && points.count == 121)
    }

    @Test func anotherCarStartsEmpty() {
        var h = Self.hub([0x0D])
        h.add([FieldID(0x0D): 50], at: 1)
        let same = SignalPlan(car: CarProfileTests.car(nil, fuel: 1, pids: [0x0D]), profile: .unknown)
        h.start(plan: same, profile: .unknown)
        #expect(h.current(.speed, at: 1) == 50)
        h.start(plan: same, profile: Self.profile("mazda-mx5-nd-15"))
        #expect(h.known.isEmpty)
    }

    @Test func torqueAndPowerLeaveFrictionOut() {
        var h = Self.hub([0x0C, 0x62, 0x63, 0x8E])
        h.add([FieldID(0x63): 300], at: 0)
        h.add([FieldID(0x0C): 3000, FieldID(0x62): 60, FieldID(0x8E): 10], at: 100)
        #expect(h.current(.torque, at: 100) == 150)
        #expect(abs(h.current(.power, at: 100)! - 47.13) < 0.01)
        #expect(h.reading(.power, at: 100)?.quality == .live)
        // Friction unknown: still useful, but said to be an estimate.
        var g = Self.hub([0x0C, 0x62, 0x63])
        g.add([FieldID(0x63): 300, FieldID(0x0C): 3000, FieldID(0x62): 60], at: 1)
        #expect(g.reading(.power, at: 1)?.quality == .estimated)
        // Rolling with the injection off brakes: negative torque, no power.
        h.add([FieldID(0x0C): 2000, FieldID(0x62): 0], at: 101)
        #expect(h.current(.torque, at: 101) == -30 && h.current(.power, at: 101) == 0)
    }

    @Test func boostIsAgainstTheAirOutside() {
        var h = Self.hub([0x0B, 0x33])
        h.add([FieldID(0x0B): 180, FieldID(0x33): 101], at: 1)
        #expect(h.current(.boost, at: 1) == 79)
    }

    @Test func consumptionNeedsMovement() {
        var h = Self.hub([0x0D, 0x5E])
        h.add([FieldID(0x0D): 100, FieldID(0x5E): 6.5], at: 1)
        #expect(h.current(.consumption, at: 1) == 6.5)
        h.add([FieldID(0x0D): 3], at: 1.2)
        #expect(h.current(.consumption, at: 1.2) == nil)
    }

    @Test func fuelRateInGramsUsesTheFuelsDensity() {
        var h = Self.hub([0x9D], Self.profile("mazda-cx60-diesel"))
        h.add([FieldID(0x9D): 1], at: 1)
        #expect(abs(h.current(.fuelRate, at: 1)! - 4.327) < 0.001)
    }

    @Test func fuelRateIsEstimatedWithoutASensor() {
        var h = Self.hub([0x0C, 0x10, 0x34], Self.profile("mazda-mx5-nd-15"))
        h.add([FieldID(0x0C): 2000, FieldID(0x10): 14.1, FieldID(0x34): 1], at: 1)
        #expect(abs(h.current(.fuelRate, at: 1)! - 4.832) < 0.001)
        #expect(h.reading(.fuelRate, at: 1)?.quality == .estimated)
        h.add([FieldID(0x34): 1.999], at: 1.1)
        #expect(h.current(.fuelRate, at: 1.1) == 0)
    }

    @Test func hybridCurrentMeansTheSameInEveryCar() {
        for (id, raw) in [("mazda-cx5-2026", -30.0), ("mazda-cx60-diesel", 30.0)] {
            var h = Self.hub([0x9A], Self.profile(id))
            h.add([FieldID(0x9A, 4): raw], at: 1)
            #expect(h.current(.hybridCurrent, at: 1) == 30, "\(id)")
        }
        var unknown = Self.hub([0x9A])
        unknown.add([FieldID(0x9A, 4): 30], at: 1)
        #expect(unknown.reading(.hybridCurrent, at: 1) == nil)
    }

    @Test func gearFromEngineAndRoadSpeed() {
        let r = Self.profile("mazda-mx5-nd-15").rpmPerKmhByGear!
        for (rpm, speed, gear) in [(2700.0, 20.0, 1), (2430, 30, 2), (2700, 50, 3), (2520, 60, 4), (3350, 100, 5), (3120, 120, 6)] {
            #expect(TelemetryHub.gear(rpm: rpm, speed: speed, ratios: r) == gear)
        }
        #expect(TelemetryHub.gear(rpm: 3700, speed: 100, ratios: r) == nil)  // between two gears
        #expect(TelemetryHub.gear(rpm: 800, speed: 30, ratios: r) == nil)    // clutch down
        #expect(TelemetryHub.gear(rpm: 1500, speed: 4, ratios: r) == nil)
    }
}

/// The whole chain: simulated car, session, plan, hub.
@Suite(.timeLimit(.minutes(1))) struct WholeCarTests {
    @Test(arguments: SimulatedCar.Kind.allCases) func allSignalsArrive(_ kind: SimulatedCar.Kind) async {
        var c = SimulatedAdapter.Conditions(); c.latency = .milliseconds(2)
        let session = OBDSession(link: SimulatedAdapter(kind, c, elapsed: 130)) { SignalPlan(car: $0, profile: .matching($0)).items() }
        let task = Task { await session.run() }
        defer { task.cancel() }
        var hub = TelemetryHub()
        var expected: Set<Telemetry.Signal> = []
        let zero = ContinuousClock.now
        for await e in session.events {
            let now = (ContinuousClock.now - zero) / .seconds(1)
            if case .car(let car) = e {
                let profile = CarProfile.matching(car)
                #expect(profile.id != "unknown")
                let plan = SignalPlan(car: car, profile: profile)
                hub.start(plan: plan, profile: profile)
                expected = Set(plan.sources.keys).union([.boost, .consumption, .fuelRate, .gear])
                if kind != .roadster { expected.formUnion([.torque, .power]) }
            }
            if case .readings(let r) = e { hub.add(r, at: now) }
            if !expected.isEmpty, expected.isSubset(of: hub.known) || now > 20 { break }
        }
        #expect(expected.subtracting(hub.known).isEmpty)
        #expect(hub.rejected == 0)
    }
}
