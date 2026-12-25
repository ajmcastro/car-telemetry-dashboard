import Foundation
import Geo

/// An official warning of the Portuguese weather service, IPMA. Portugal only; elsewhere the list stays empty.
public struct OfficialWarning: Sendable, Equatable, Identifiable {
    public enum Colour: String, Sendable { case yellow, orange, red }
    public var colour: Colour
    /// As IPMA names it, in Portuguese.
    public var kind: String
    public var area: String
    public var text: String
    public var start: Double
    public var end: Double
    public var id: String { "\(area)-\(kind)-\(Int(start))" }
}

public struct IPMA: Sendable {
    public static let attribution = "Avisos: IPMA"
    private let load: @Sendable (URL) async throws -> Data

    public init(load: @escaping @Sendable (URL) async throws -> Data = { try await URLSession.shared.data(from: $0).0 }) { self.load = load }

    struct Area { var code: String; var name: String; var place: Coordinate }

    /// The files are for the whole country, so asking doesn't tell where the car is.
    public func warnings(near places: [Coordinate], now: Double) async throws -> [OfficialWarning] {
        let areas = try Self.areas(await load(URL(string: "https://api.ipma.pt/open-data/distrits-islands.json")!))
        let codes = Set(places.compactMap { p in
            // Outside Portugal the nearest district is far away and says nothing.
            areas.min { $0.place.distance(to: p) < $1.place.distance(to: p) }.flatMap { $0.place.distance(to: p) < 90_000 ? $0.code : nil }
        })
        guard !codes.isEmpty else { return [] }
        let names = Dictionary(areas.map { ($0.code, $0.name) }, uniquingKeysWith: { a, _ in a })
        return try Self.warnings(await load(URL(string: "https://api.ipma.pt/open-data/forecast/warnings/warnings_www.json")!), names: names)
            // A warning for the sea means nothing on a road.
            .filter { codes.contains($0.0) && $0.1.end > now && $0.1.kind != "Agitação Marítima" }.map(\.1)
    }

    static func areas(_ data: Data) throws -> [Area] {
        struct File: Decodable { struct Item: Decodable { var idAreaAviso, local, latitude, longitude: String }; var data: [Item] }
        return try JSONDecoder().decode(File.self, from: data).data.compactMap { i in
            guard let a = Double(i.latitude), let b = Double(i.longitude) else { return nil }
            return Area(code: i.idAreaAviso, name: i.local, place: Coordinate(a, b))
        }
    }

    static func warnings(_ data: Data, names: [String: String]) throws -> [(String, OfficialWarning)] {
        struct Item: Decodable { var text, awarenessTypeName, idAreaAviso, startTime, awarenessLevelID, endTime: String }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Lisbon")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return try JSONDecoder().decode([Item].self, from: data).compactMap { i in
            guard let c = OfficialWarning.Colour(rawValue: i.awarenessLevelID), let a = f.date(from: i.startTime), let b = f.date(from: i.endTime) else { return nil }
            return (i.idAreaAviso, OfficialWarning(colour: c, kind: i.awarenessTypeName, area: names[i.idAreaAviso] ?? i.idAreaAviso, text: i.text,
                                                   start: a.timeIntervalSince1970, end: b.timeIntervalSince1970))
        }
    }
}
