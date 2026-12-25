import Foundation
import Geo
import Telemetry
import Testing
@testable import Trips

@Suite struct TripsTests {
    func store() throws -> TripStore { try TripStore(url: FileManager.default.temporaryDirectory.appendingPathComponent("canopy-test-\(UUID().uuidString).sqlite")) }

    /// 72 km/h towards the north, 7.2 L/h.
    func tick(_ s: Int, rpm: Double = 1800, speed: Double = 72) -> Tick {
        Tick(time: 1000 + Double(s), values: [.rpm: rpm, .speed: speed, .fuelRate: 7.2],
             position: TripPosition(time: 1000 + Double(s), place: Coordinate(10, 20).moved(Double(s) * 20, towards: 0), altitude: 100, speed: speed))
    }

    @Test func recordsDistanceAndFuel() async throws {
        let store = try store(), r = TripRecorder(store: store)
        await r.setVehicle("car")
        for s in 0...600 { _ = try await r.tick(tick(s)) }
        let t = try #require(await r.current)
        #expect(abs(t.distance - 12_000) < 1)
        #expect(abs(t.fuel - 1.2) < 0.001)
        #expect(abs(t.litresPer100! - 10) < 0.01)
        let samples = try await store.samples(trip: t.id)
        // Unchanged values are stored once.
        #expect(samples[.speed]?.count == 1)
        #expect(try await store.positions(trip: t.id).count == 601)
    }

    @Test func shortStopsBelongToTheTripAndLongOnesEndIt() async throws {
        let r = TripRecorder(store: try store())
        var events: [TripRecorder.Event] = []
        for s in 0..<1000 {
            let off = (100..<250).contains(s) || s >= 400
            if let e = try await r.tick(off ? Tick(time: 1000 + Double(s), values: [:]) : tick(s)) { events.append(e) }
        }
        #expect(events.count == 2)
        guard case .started = events[0], case .ended = events[1] else { Issue.record("wrong events \(events)"); return }
    }

    @Test func aStalledAdapterDoesNotEndTheTrip() async throws {
        let r = TripRecorder(store: try store())
        for s in 0..<800 {
            var t = tick(s)
            if s > 100 { t.values = [:] }
            let e = try await r.tick(t)
            if s > 0 { #expect(e == nil) }
        }
        // The position took over the distance.
        #expect(abs(await r.current!.distance - 799 * 20) < 60)
    }

    @Test func aKilledAppContinuesItsTrip() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("canopy-test-\(UUID().uuidString).sqlite")
        let first = TripRecorder(store: try TripStore(url: url))
        for s in 0..<100 { _ = try await first.tick(tick(s)) }
        let before = try #require(await first.current)
        // No goodbye: a second recorder opens the same file.
        let second = TripRecorder(store: try TripStore(url: url))
        guard case .resumed(let t) = try await second.resume(at: 1000 + 130) else { Issue.record("not resumed"); return }
        #expect(t.id == before.id && t.last == 1099 && abs(t.distance - before.distance) < 0.001)
        for s in 130..<140 { _ = try await second.tick(tick(s)) }
        // The gap is bridged from nothing, because positions of before the crash aren't in memory; what follows counts.
        #expect(await second.current!.distance > before.distance + 150)

        let third = TripRecorder(store: try TripStore(url: url))
        guard case .ended = try await third.resume(at: 9000) else { Issue.record("an old trip must end"); return }
    }

    @Test func anotherCarIsAnotherTrip() async throws {
        let r = TripRecorder(store: try store())
        await r.setVehicle("a")
        for s in 0..<20 { _ = try await r.tick(tick(s)) }
        await r.setVehicle("b")
        guard case .ended(let a) = try await r.tick(tick(20)), a.vehicle == "a" else { Issue.record("trip of car a goes on"); return }
        guard case .started(let b) = try await r.tick(tick(21)) else { Issue.record("no trip for car b"); return }
        #expect(b.vehicle == "b")
    }

    @Test func exportsHideTheEnds() async throws {
        let p = (0..<300).map { tick($0).position! }
        let cut = TripExport.withoutEnds(p)
        #expect(cut.allSatisfy { $0.place.distance(to: p[0].place) > 500 && $0.place.distance(to: p[299].place) > 500 })
        #expect(cut.count > 230 && cut.count < 255)
        let gpx = TripExport.gpx(p, name: "A & B")
        #expect(gpx.contains("A &amp; B") && gpx.components(separatedBy: "<trkpt").count - 1 == cut.count)
        let csv = TripExport.csv([.speed: [.init(time: 1000, value: 50), .init(time: 1002, value: 51.5)], .rpm: [.init(time: 1000, value: 900)]])
        #expect(!csv.contains("latitude"))
        let back = TripExport.ticks(csv: csv)
        #expect(back.count == 2 && back[1].values == [.speed: 51.5, .rpm: 900] && back[1].time == 1002)
    }

    @Test func vehicleNamesDoNotRevealTheVIN() async throws {
        let s = try store()
        let a = try await s.vehicleID(vin: "JMZND6TESTCAR0000", profile: "x")
        #expect(a == (try await s.vehicleID(vin: "JMZND6TESTCAR0000", profile: "x")))
        #expect(a != (try await store().vehicleID(vin: "JMZND6TESTCAR0000", profile: "x")))
        #expect(a.count == 16)
    }
}

@Suite struct GeoTests {
    @Test func distancesAndDirections() {
        let lisbon = Coordinate(38.72, -9.14), porto = Coordinate(41.15, -8.61)
        #expect(abs(lisbon.distance(to: porto) - 274_000) < 2_000)
        #expect(abs(lisbon.bearing(to: porto) - 9.3) < 1)
        let p = lisbon.moved(10_000, towards: 90)
        #expect(abs(p.distance(to: lisbon) - 10_000) < 1 && abs(lisbon.bearing(to: p) - 90) < 0.1)
        #expect(Angle.difference(350, 10) == 20 && Angle.difference(10, 350) == -20)
    }

    @Test func findsPlacesOnARoute() {
        let a = Coordinate(40, -8), b = a.moved(10_000, towards: 0), c = b.moved(10_000, towards: 90)
        let r = RoutePath([a, b, c])
        #expect(abs(r.length - 20_000) < 5)
        #expect(r.point(at: 5_000)!.distance(to: a.moved(5_000, towards: 0)) < 5)
        #expect(abs(r.bearing(at: 15_000)! - 90) < 1)
        let at = r.locate(b.moved(3_000, towards: 90).moved(40, towards: 0))!
        #expect(abs(at.along - 13_000) < 30 && abs(at.offset - 40) < 5)
    }

    /// Known answers: at noon on the longest day the sun stands 90 − latitude + 23.44 high, in the south.
    @Test func sunPosition() {
        let c = Coordinate(38.72, 0)
        let noon = Sun.position(at: c, Date(timeIntervalSince1970: 1_781_956_920))  // 20 June 2026, 12:02 UTC
        #expect(abs(noon.elevation - (90 - 38.72 + 23.44)) < 0.2 && abs(noon.azimuth - 180) < 2)
        // On the day of equal length it rises in the east at about 6.
        let rise = Sun.position(at: c, Date(timeIntervalSince1970: 1_774_000_800))  // 20 March 2026, 10:00 UTC
        #expect(rise.azimuth > 120 && rise.azimuth < 160 && rise.elevation > 35 && rise.elevation < 48)
    }
}
