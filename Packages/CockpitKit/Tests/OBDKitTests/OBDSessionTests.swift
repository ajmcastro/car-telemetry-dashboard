import Foundation
import OBDSimulator
import Testing
@testable import OBDKit

@Suite(.timeLimit(.minutes(1))) struct OBDSessionTests {
    static var quick: OBDSession.Timing {
        var t = OBDSession.Timing()
        t.answer = .milliseconds(150); t.search = .milliseconds(300)
        t.carRetry = .milliseconds(20); t.settle = .milliseconds(20)
        return t
    }

    static func adapter(_ car: SimulatedCar.Kind = .petrol, _ edit: (inout SimulatedAdapter.Conditions) -> Void = { _ in }) -> SimulatedAdapter {
        var c = SimulatedAdapter.Conditions(); c.latency = .milliseconds(2); edit(&c)
        return SimulatedAdapter(car, c, elapsed: 30)
    }

    /// RPM and speed all the time, the rest of what the car offers now and then.
    static let plan: @Sendable (CarDescription) -> [PollItem] = { car in
        [PollItem(0x0C, every: 0.01, essential: true), PollItem(0x0D, every: 0.01, essential: true)]
            + car.supported.subtracting([0x0C, 0x0D]).sorted().map { PollItem($0, every: 0.1) }
    }

    /// Runs a session, handing each event to `step` until it returns true.
    static func run(_ a: SimulatedAdapter, until step: (OBDSession.Event) -> Bool) async -> Bool {
        let s = OBDSession(link: a, timing: quick, plan: plan)
        let task = Task { await s.run() }
        defer { task.cancel() }
        for await e in s.events where step(e) { return true }
        return false
    }

    @Test func reachesLiveValues() async {
        let a = Self.adapter()
        var seen: Set<FieldID> = []
        var car = CarDescription()
        #expect(await Self.run(a) { e in
            if case .readings(let r) = e { seen.formUnion(r.keys) }
            if case .car(let c) = e { car = c }
            return seen.isSuperset(of: [FieldID(0x0C), FieldID(0x0D), FieldID(0x05), FieldID(0xA4, 1), FieldID(0x9A, 4), FieldID(0x6D, 2)])
        })
        #expect(car.vin == "YCMKM0TESTCAR0000" && car.fuelType == 1 && car.protocolNumber == "7")
        #expect(car.owner(of: 0x0C) == 0x10 && car.owner(of: 0xA4) == 0x18)
        #expect(!car.supported.contains(0x20) && !"\(car)".contains("TESTCAR"))
    }

    @Test func ignitionOffThenOnRecoversByItself() async {
        let a = Self.adapter()
        var waited = false
        #expect(await Self.run(a) { e in
            switch e {
            case .readings where !waited: a.change { $0.ignition = false }
            case .state(.waitingForCar): waited = true; a.change { $0.ignition = true }
            case .readings: return true
            default: break
            }
            return false
        })
        #expect(waited)
    }

    /// After a stop, everything must be asked for again at once, not only what was never asked before.
    @Test func allValuesReturnAfterTheIgnitionWasOff() async {
        let a = Self.adapter()
        var answers = 0, waits = 0
        var back: Set<FieldID> = []
        #expect(await Self.run(a) { e in
            if case .readings(let r) = e {
                answers += 1
                if answers == 150 { a.change { $0.ignition = false } }
                if waits > 0 { back.formUnion(r.keys); return back.isSuperset(of: [FieldID(0x0C), FieldID(0x0D), FieldID(0x05), FieldID(0xA4, 1)]) }
            }
            if e == .state(.waitingForCar) { waits += 1; if waits == 3 { a.change { $0.ignition = true } } }
            return false
        })
        // Off long enough for three tries, and then back at the first one.
        #expect(waits == 3)
    }

    @Test func startsWithIgnitionOff() async {
        let a = Self.adapter { $0.ignition = false }
        #expect(await Self.run(a) { $0 == .state(.waitingForCar) })
    }

    /// An answer that arrives after its question timed out must not be read as the next answer.
    @Test func lateAnswerIsDropped() async {
        let a = Self.adapter()
        var answers = 0, timeouts = 0, wrong = 0
        #expect(await Self.run(a) { e in
            if case .readings(let r) = e {
                answers += 1
                if answers == 5 { a.change { $0.delayNext = .milliseconds(160) } }
                if let v = r[FieldID(0x0D)], v > 130 { wrong += 1 }
                if let v = r[FieldID(0x0C)], v > 6300 { wrong += 1 }
            }
            if case .exchange(_, let r, _, _) = e, r.contains("timeout") { timeouts += 1 }
            return answers == 60
        })
        #expect(timeouts >= 1)
        #expect(wrong == 0)
    }

    @Test func survivesSilenceGarbageAndLostFrames() async {
        let a = Self.adapter()
        var answers = 0
        #expect(await Self.run(a) { e in
            if case .readings = e {
                answers += 1
                if answers == 3 { a.change { $0.garbageNext = true } }
                if answers == 6 { a.change { $0.ignoreNext = 2 } }
                if answers == 60 { a.change { $0.loseFrameNext = true } }
            }
            return answers == 120
        })
    }

    @Test(arguments: SimulatedCar.Kind.allCases) func everySupportedValueArrives(_ kind: SimulatedCar.Kind) async {
        let a = Self.adapter(kind)
        var car = CarDescription()
        var seen: Set<UInt8> = []
        #expect(await Self.run(a) { e in
            if case .car(let c) = e { car = c }
            if case .readings(let r) = e { seen.formUnion(r.keys.map(\.pid)) }
            return !car.supported.isEmpty && seen == car.supported
        })
    }

    /// A car that takes only two values per request is found out, and everything still arrives.
    @Test func learnsHowManyValuesFitInARequest() async {
        let a = Self.adapter(.roadster) { $0.maxPerRequest = 2 }
        let s = OBDSession(link: a, timing: Self.quick, plan: Self.plan)
        let task = Task { await s.run() }
        defer { task.cancel() }
        var answers = 0
        for await e in s.events { if case .readings = e { answers += 1 }; if answers == 150 { break } }
        // 6 halved is 3, still too many; 3 halved is 1.
        #expect(await s.pollingState.packing == 1)
        #expect(await s.pollingState.slowed.isEmpty)
    }

    @Test func aHintedProtocolIsTriedFirst() async {
        let a = Self.adapter()
        let s = OBDSession(link: a, protocolHint: "7", timing: Self.quick, plan: Self.plan)
        let task = Task { await s.run() }
        defer { task.cancel() }
        for await e in s.events where e == .state(.live) { break }
        #expect(a.received.contains("ATSPA7") && !a.received.contains("ATSP0"))
    }

    @Test func theVINIsNeverReported() async {
        let a = Self.adapter()
        var leaked = false, answers = 0
        _ = await Self.run(a) { e in
            // "TESTCAR" as text and as the hexadecimal the adapter prints.
            if "\(e)".contains("TESTCAR") || "\(e)".contains("54455354") { leaked = true }
            if case .car = e { return false }
            if case .readings = e { answers += 1 }
            return answers == 5
        }
        #expect(a.received.contains("0902") && !leaked)
    }

    @Test func adapterThatMissesTheFirstCommand() async {
        let a = Self.adapter { $0.ignoreNext = 1 }
        #expect(await Self.run(a) { $0 == .state(.live) })
    }

    @Test func unpluggingEndsTheSession() async {
        let a = Self.adapter()
        #expect(await Self.run(a) { e in
            if case .readings = e { a.unplug() }
            return e == .state(.ended("link lost"))
        })
    }

    /// Seen in the first car test: connected, but no answer at all. It must not be reported as "ignition off".
    @Test func frozenAdapterEndsTheSessionInsteadOfBlamingTheCar() async {
        let a = Self.adapter()
        var blamedCar = false
        #expect(await Self.run(a) { e in
            if case .readings = e { a.change { $0.frozen = true } }
            if e == .state(.waitingForCar) { blamedCar = true }
            return e == .state(.ended(OBDSession.adapterSilent))
        })
        #expect(!blamedCar)
    }

    @Test func adapterFrozenFromTheStartEndsTheSession() async {
        let a = Self.adapter { $0.frozen = true }
        #expect(await Self.run(a) { $0 == .state(.ended(OBDSession.adapterSilent)) })
    }

    @Test func onlyAllowedCommandsAreEverSent() async throws {
        let a = Self.adapter()
        var n = 0
        _ = await Self.run(a) { if case .readings = $0 { n += 1 }; return n == 200 }
        for c in a.received { #expect(throws: Never.self) { try AdapterCommand(c) } }
        #expect(!a.received.isEmpty)
    }

    @Test func readsTroubleCodesBetweenLiveValues() async {
        let a = Self.adapter(.petrol) { $0.storedCodes = [0x0133, 0x0420, 0xC100]; $0.pendingCodes = [0x0171] }
        let s = OBDSession(link: a, timing: Self.quick, plan: Self.plan)
        let task = Task { await s.run() }
        defer { task.cancel() }
        var codes: [TroubleCode]?, after = false
        for await e in s.events {
            if case .state(.live) = e { await s.requestCodes() }
            if case .codes(let c) = e { codes = c }
            if codes != nil, case .readings = e { after = true; break }
        }
        #expect(codes?.filter { $0.kind == .stored }.map(\.code) == ["P0133", "P0420", "U0100"])
        #expect(codes?.filter { $0.kind == .pending }.map(\.code) == ["P0171"])
        #expect(after)
    }
}
