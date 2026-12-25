import Foundation
import Geo
import Testing
@testable import RouteWeather

@Suite struct RouteWeatherTests {
    /// 100 km straight north, driven at 25 m/s: 4000 s.
    let path = RoutePath((0...20).map { Coordinate(40, -8).moved(Double($0) * 5_000, towards: 0) })
    let now = 1_798_200_000.0

    func forecast(position: Double = 0, speed: Double = 25, _ make: (Double, Double) -> HourForecast) -> RouteForecast {
        let points = RouteForecast.places(on: path, from: 0)
        let hours = points.map { p in (0...8).map { h in let t = now + Double(h) * 3600; return make(p, t) } }
        return RouteForecast(path: path, points: points, hours: hours, position: position, speed: speed, now: now, made: now)
    }

    @Test func rainIsPlacedWhereItWillBeMet() throws {
        // Rain only between km 40 and 70, only in the first hour.
        let f = forecast { p, t in HourForecast(time: t, temperature: 12, rain: p > 38_000 && p < 72_000 && t <= now + 3600 ? 9 : 0) }
        let rain = try #require(f.threats.first)
        #expect(f.threats.count == 1 && rain.kind == .rain && rain.level == 2 && rain.peak == 9)
        #expect(abs(rain.from - 35_000) < 100 && abs(rain.to - 75_000) < 100)
        #expect(abs(rain.start - now - 1400) < 5)
    }

    @Test func rainThatEndsBeforeArrivalIsNoThreat() {
        // At half the speed the car reaches km 40 to 70 after the rain has gone, except for its beginning.
        let f = forecast(speed: 10) { p, t in HourForecast(time: t, temperature: 12, rain: p > 38_000 && p < 72_000 && t <= now + 3600 ? 9 : 0) }
        #expect(f.threats.isEmpty)
    }

    @Test func progressMovesTheThreat() throws {
        let f = forecast(position: 30_000) { p, t in HourForecast(time: t, temperature: 12, rain: p > 38_000 && p < 72_000 ? 3 : 0) }
        let rain = try #require(f.threats.first)
        #expect(rain.level == 1 && abs(rain.start - now - 200) < 5)
    }

    @Test func windAcrossTheRoadCountsAndWindAlongItDoesNot() {
        #expect(forecast { _, t in HourForecast(time: t, temperature: 12, wind: 40, gust: 75, windFrom: 270) }.threats.map(\.kind) == [.crosswind])
        #expect(forecast { _, t in HourForecast(time: t, temperature: 12, wind: 40, gust: 75, windFrom: 0) }.threats.isEmpty)
        let (head, cross) = HourForecast.split(wind: 50, from: 0, heading: 0)
        #expect(abs(head - 50) < 0.01 && cross < 0.01)
        #expect(HourForecast.split(wind: 50, from: 180, heading: 0).head < -49)
        let mean = forecast { _, t in HourForecast(time: t, temperature: 12, wind: 40, gust: 45, windFrom: 0) }.meanHeadwind!
        #expect(abs(mean - 40) < 0.1)
    }

    @Test func coldNeedsWaterToBeIce() {
        #expect(forecast { _, t in HourForecast(time: t, temperature: 0, humidity: 50) }.threats.isEmpty)
        #expect(forecast { _, t in HourForecast(time: t, temperature: 0, humidity: 95) }.threats.map(\.kind) == [.ice])
        #expect(forecast { _, t in HourForecast(time: t, temperature: 5, humidity: 95) }.threats.isEmpty)
    }

    @Test func fogAndSnow() {
        #expect(forecast { _, t in HourForecast(time: t, temperature: 8, visibility: 150) }.threats.map(\.level) == [2])
        #expect(forecast { _, t in HourForecast(time: t, temperature: 8, visibility: 9000) }.threats.isEmpty)
        #expect(forecast { _, t in HourForecast(time: t, temperature: 5, rain: 1, snow: 1) }.threats.map(\.kind) == [.snow])
    }

    /// In late December the sun rises in the south-east. Driving that way in the morning is blinding, driving away isn't.
    @Test func lowSunOnlyAhead() {
        let place = Coordinate(38.72, -9.14), morning = Date(timeIntervalSince1970: 1_798_188_300)  // 25 December 2026, 08:45 UTC
        let sun = Sun.position(at: place, morning)
        #expect(sun.elevation > 3 && sun.elevation < 12 && sun.azimuth > 115 && sun.azimuth < 140)
        func threats(_ heading: Double, cloud: Double = 10) -> [ThreatKind] {
            let r = RoutePath([place, place.moved(10_000, towards: heading)]), t = morning.timeIntervalSince1970
            let h = (0...3).map { HourForecast(time: t + Double($0) * 3600, temperature: 12, cloud: cloud) }
            return RouteForecast(path: r, points: [0, 10_000], hours: [h, h], position: 0, speed: 25, now: t, made: t).threats.map(\.kind)
        }
        #expect(threats(127) == [.glare])
        #expect(threats(307).isEmpty)
        #expect(threats(127, cloud: 90).isEmpty)
    }

    @Test func withoutARouteTheHoursHereCount() {
        let h = (0...8).map { HourForecast(time: now + Double($0) * 3600, temperature: 12, rain: $0 == 3 ? 8 : 0) }
        let f = RouteForecast(here: Coordinate(40, -8), hours: h, now: now, made: now)
        #expect(!f.hasRoute && f.samples.count == 7 && f.threats.count == 1)
        #expect(f.threats[0].kind == .rain && f.threats[0].start > now + 2 * 3600 - 1 && f.threats[0].end < now + 4 * 3600)
    }

    @Test func readsOpenMeteoAndTellsItOnlyTheKilometre() async throws {
        let one = #"{"latitude":1,"longitude":2,"hourly":{"time":[100,3700],"temperature_2m":[12.4,null],"relative_humidity_2m":[65,61],"precipitation_probability":[0,null],"precipitation":[0.5,0],"snowfall":[0,0],"cloud_cover":[0,0],"visibility":[38320,41840],"wind_speed_10m":[10.5,10.8],"wind_direction_10m":[59,64],"wind_gusts_10m":[27.7,27.7]}}"#
        let single = OpenMeteo { url in
            #expect(url.absoluteString.contains("latitude=38.12&") && !url.absoluteString.contains("38.123"))
            return Data(one.utf8)
        }
        let h = try await single.hourly(at: [Coordinate(38.12345, -9.98765)], hours: 2)
        #expect(h.count == 1 && h[0].count == 1 && h[0][0].rain == 0.5 && h[0][0].gust == 27.7 && h[0][0].rainChance == 0)
        let two = OpenMeteo { _ in Data("[\(one),\(one)]".utf8) }
        #expect(try await two.hourly(at: [Coordinate(1, 2), Coordinate(3, 4)], hours: 2).count == 2)
        await #expect(throws: (any Error).self) { try await two.hourly(at: [Coordinate(1, 2)], hours: 2) }
    }

    @Test func readsOfficialWarnings() async throws {
        let ipma = IPMA { url in
            Data((url.absoluteString.contains("distrits")
                ? #"{"data":[{"idAreaAviso":"AVR","local":"Aveiro","latitude":"40.6413","longitude":"-8.6535"},{"idAreaAviso":"FAR","local":"Faro","latitude":"37.0146","longitude":"-7.9331"}]}"#
                : """
                  [{"text":"Chuva forte","awarenessTypeName":"Precipitação","idAreaAviso":"AVR","startTime":"2026-12-25T06:00:00","awarenessLevelID":"orange","endTime":"2026-12-25T18:00:00"},
                   {"text":"","awarenessTypeName":"Nevoeiro","idAreaAviso":"AVR","startTime":"2026-12-25T06:00:00","awarenessLevelID":"green","endTime":"2026-12-25T18:00:00"},
                   {"text":"","awarenessTypeName":"Vento","idAreaAviso":"FAR","startTime":"2026-12-25T06:00:00","awarenessLevelID":"yellow","endTime":"2026-12-25T18:00:00"}]
                  """).utf8)
        }
        let w = try await ipma.warnings(near: [Coordinate(40.7, -8.6)], now: 1_798_190_000)
        #expect(w.map(\.kind) == ["Precipitação"] && w[0].colour == .orange && w[0].area == "Aveiro")
        #expect(try await ipma.warnings(near: [Coordinate(48.85, 2.35)], now: 1_798_190_000).isEmpty)
    }
}
