import Foundation
import Geo
import PositionLink
import RouteWeather

/// A made-up drive for the simulated car: along the public road from Lisbon to Cascais, or along the chosen route.
struct DemoDrive {
    private static let coast = RoutePath([
        Coordinate(38.7139, -9.1334), Coordinate(38.7070, -9.1450), Coordinate(38.7036, -9.1650), Coordinate(38.6990, -9.1850), Coordinate(38.6960, -9.2060),
        Coordinate(38.6985, -9.2300), Coordinate(38.6960, -9.2550), Coordinate(38.6890, -9.2900), Coordinate(38.6840, -9.3170), Coordinate(38.6880, -9.3400),
        Coordinate(38.6960, -9.3650), Coordinate(38.7010, -9.3900), Coordinate(38.6990, -9.4180),
    ])
    private var metres = 0.0
    private var path = DemoDrive.coast

    /// One second further.
    mutating func next(speed: Double, route: RoutePath?, time: Double) -> PositionFix {
        if let route, route != path { path = route; metres = 0 }
        metres += speed / 3.6
        // There and back again, unless a real destination is reached.
        let l = path.length, turn = path == Self.coast ? metres.truncatingRemainder(dividingBy: 2 * l) : min(metres, l)
        let back = turn > l, at = back ? 2 * l - turn : turn
        let p = path.point(at: at) ?? Coordinate(38.7139, -9.1334)
        let near = path.point(at: min(l, at + 30)) ?? p, before = path.point(at: max(0, at - 30)) ?? p
        let course = Angle.wrap(before.bearing(to: near) + (back ? 180 : 0))
        return PositionFix(time: time, latitude: p.latitude, longitude: p.longitude, accuracy: 5, altitude: 40 + 30 * sin(at / 2500), speed: speed / 3.6, course: course)
    }
}

/// Made-up bad weather for the demo: heavy rain at first, then a storm from the west, fog and frost further on.
struct DemoStorm: ForecastProvider {
    let attribution = "Demo"
    let attributionURL = URL(string: "https://open-meteo.com/")!

    func hourly(at places: [Coordinate], hours: Int) async throws -> [[HourForecast]] {
        let first = (Date().timeIntervalSince1970 / 3600).rounded(.down) * 3600
        return places.indices.map { i in
            (0..<max(9, hours)).map { h in
                // Along a route the place decides, without one the hour.
                let k = places.count > 1 ? Double(i) / Double(places.count - 1) * 6 : Double(h)
                let t = first + Double(h) * 3600
                switch k {
                case 1..<2.6: return HourForecast(time: t, temperature: 11, humidity: 95, rain: 8.5, cloud: 100, wind: 20, gust: 35, windFrom: 270)
                case 2.6..<4: return HourForecast(time: t, temperature: 9, humidity: 80, cloud: 90, wind: 45, gust: 78, windFrom: 270)
                case 4..<5.2: return HourForecast(time: t, temperature: 5, humidity: 99, cloud: 100, visibility: 150, wind: 4, gust: 8)
                case 5.2...: return HourForecast(time: t, temperature: 0, humidity: 95, cloud: 40, wind: 4, gust: 8)
                default: return HourForecast(time: t, temperature: 13, humidity: 60, cloud: 40, wind: 10, gust: 20, windFrom: 270)
                }
            }
        }
    }
}
