import Foundation
import Geo

/// The weather at one place in one hour.
public struct HourForecast: Sendable, Equatable, Codable {
    /// End of the hour the rain figure covers, seconds since 1970. The other values hold at this moment.
    public var time: Double
    /// °C
    public var temperature: Double
    /// %
    public var humidity: Double
    /// mm fallen in the hour up to `time`, snow included as water.
    public var rain: Double
    /// %
    public var rainChance: Double?
    /// cm in the hour up to `time`
    public var snow: Double
    /// %
    public var cloud: Double
    /// metres
    public var visibility: Double?
    /// km/h, and degrees it blows *from*
    public var wind: Double
    public var gust: Double
    public var windFrom: Double

    public init(time: Double, temperature: Double, humidity: Double = 60, rain: Double = 0, rainChance: Double? = nil, snow: Double = 0, cloud: Double = 50,
                visibility: Double? = 20_000, wind: Double = 5, gust: Double = 10, windFrom: Double = 0) {
        self.time = time; self.temperature = temperature; self.humidity = humidity; self.rain = rain; self.rainChance = rainChance; self.snow = snow
        self.cloud = cloud; self.visibility = visibility; self.wind = wind; self.gust = gust; self.windFrom = windFrom
    }

    /// Splits wind into what pushes against the car and what pushes across it.
    /// - Returns: headwind (negative from behind) and crosswind, both km/h.
    public static func split(wind: Double, from: Double, heading: Double) -> (head: Double, cross: Double) {
        let a = Angle.difference(heading, from) * .pi / 180
        return (wind * cos(a), abs(wind * sin(a)))
    }
}

public protocol ForecastProvider: Sendable {
    /// Must be shown wherever the forecast is.
    var attribution: String { get }
    var attributionURL: URL { get }
    /// Hours from now on, for each place in the same order.
    func hourly(at places: [Coordinate], hours: Int) async throws -> [[HourForecast]]
}

extension Coordinate {
    /// To about a kilometre: enough for weather, and no more than that is told to the service.
    var rounded: Coordinate { Coordinate((latitude * 100).rounded() / 100, (longitude * 100).rounded() / 100) }
}

/// The free service of open-meteo.com, for non-commercial use. Needs no key or account.
public struct OpenMeteo: ForecastProvider {
    public let attribution = "Weather data by Open-Meteo.com"
    public let attributionURL = URL(string: "https://open-meteo.com/")!
    private let load: @Sendable (URL) async throws -> Data

    enum Failure: Error { case refused(Int), unreadable }

    public init(load: (@Sendable (URL) async throws -> Data)? = nil) {
        self.load = load ?? { url in
            var r = URLRequest(url: url)
            r.timeoutInterval = 15
            let (data, answer) = try await URLSession.shared.data(for: r)
            if let code = (answer as? HTTPURLResponse)?.statusCode, code != 200 { throw Failure.refused(code) }
            return data
        }
    }

    private struct Answer: Decodable {
        struct Hourly: Decodable {
            var time: [Double]
            var temperature_2m, relative_humidity_2m, precipitation, precipitation_probability, snowfall, cloud_cover, visibility: [Double?]
            var wind_speed_10m, wind_gusts_10m, wind_direction_10m: [Double?]
        }
        var hourly: Hourly
    }

    static func url(_ path: String, _ places: [Coordinate], _ more: [URLQueryItem] = []) -> URL {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/\(path)")!
        let p = places.map(\.rounded)
        func list(_ x: [Double]) -> String { x.map { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), $0) }.joined(separator: ",") }
        c.queryItems = [.init(name: "latitude", value: list(p.map(\.latitude))), .init(name: "longitude", value: list(p.map(\.longitude)))] + more
        return c.url!
    }

    public func hourly(at places: [Coordinate], hours: Int) async throws -> [[HourForecast]] {
        guard !places.isEmpty else { return [] }
        let names = "temperature_2m,relative_humidity_2m,precipitation,precipitation_probability,snowfall,cloud_cover,visibility,wind_speed_10m,wind_gusts_10m,wind_direction_10m"
        let data = try await load(Self.url("forecast", places, [
            .init(name: "hourly", value: names), .init(name: "forecast_hours", value: "\(hours)"), .init(name: "timeformat", value: "unixtime"), .init(name: "timezone", value: "UTC"),
        ]))
        // One place gives an object, several give a list.
        let answers = try (try? JSONDecoder().decode([Answer].self, from: data)) ?? [JSONDecoder().decode(Answer.self, from: data)]
        guard answers.count == places.count else { throw Failure.unreadable }
        return answers.map { a in
            let h = a.hourly
            return h.time.indices.compactMap { i in
                func at(_ x: [Double?]) -> Double? { i < x.count ? x[i] : nil }
                // An hour without temperature or wind is a hole in the model, not calm weather at 0 °C.
                guard let t = at(h.temperature_2m), let w = at(h.wind_speed_10m) else { return nil }
                return HourForecast(time: h.time[i], temperature: t, humidity: at(h.relative_humidity_2m) ?? 60, rain: at(h.precipitation) ?? 0,
                                    rainChance: at(h.precipitation_probability), snow: at(h.snowfall) ?? 0, cloud: at(h.cloud_cover) ?? 50,
                                    visibility: at(h.visibility), wind: w, gust: at(h.wind_gusts_10m) ?? w, windFrom: at(h.wind_direction_10m) ?? 0)
            }
        }
    }

    /// Height above sea level in metres. At most 100 places per request.
    public func elevations(_ places: [Coordinate]) async throws -> [Double] {
        struct Heights: Decodable { var elevation: [Double] }
        var out: [Double] = []
        for start in stride(from: 0, to: places.count, by: 100) {
            let part = Array(places[start..<min(start + 100, places.count)])
            let e = try JSONDecoder().decode(Heights.self, from: await load(Self.url("elevation", part))).elevation
            guard e.count == part.count else { throw Failure.unreadable }
            out += e
        }
        return out
    }
}
