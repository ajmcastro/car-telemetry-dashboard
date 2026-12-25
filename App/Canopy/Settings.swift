import Foundation
import Geo
import Intelligence
import Observation
import Telemetry

enum ThemeChoice: String, CaseIterable { case automatic, night, dimmed, day }
enum TrackColour: String, CaseIterable { case speed, consumption, altitude }

struct Place: Codable, Hashable, Identifiable {
    var name: String
    var latitude: Double
    var longitude: Double
    var id: String { "\(name)\(latitude)\(longitude)" }
    var coordinate: Coordinate { Coordinate(latitude, longitude) }
}

/// What the driver has chosen. Saved at once.
@MainActor @Observable
final class Settings {
    @ObservationIgnored private let store = UserDefaults.standard

    var language: Language { didSet { store.set(language.rawValue, forKey: "language") } }
    var theme: ThemeChoice { didSet { store.set(theme.rawValue, forKey: "theme") } }
    var railOnRight: Bool { didSet { store.set(railOnRight, forKey: "railOnRight") } }
    var miles: Bool { didSet { store.set(miles, forKey: "miles") } }
    var fahrenheit: Bool { didSet { store.set(fahrenheit, forKey: "fahrenheit") } }
    var voice: Bool { didSet { store.set(voice, forKey: "voice") } }
    /// Off at first: a page that changes by itself while driving should be a choice.
    var automaticPages: Bool { didSet { store.set(automaticPages, forKey: "automaticPages") } }
    var radar: Bool { didSet { store.set(radar, forKey: "radar") } }
    var ownGPS: Bool { didSet { store.set(ownGPS, forKey: "ownGPS") } }
    var reserve: Double { didSet { store.set(reserve, forKey: "reserve") } }
    var price: Double { didSet { store.set(price, forKey: "price") } }
    var trackColour: TrackColour { didSet { store.set(trackColour.rawValue, forKey: "trackColour") } }
    var noticeSeen: Bool { didSet { store.set(noticeSeen, forKey: "noticeSeen") } }
    var favourites: [Place] { didSet { save(favourites, "favourites") } }
    var recents: [Place] { didSet { save(recents, "recents") } }

    init() {
        let d = UserDefaults.standard
        func flag(_ key: String, _ usual: Bool) -> Bool { d.object(forKey: key) == nil ? usual : d.bool(forKey: key) }
        let system: Language = Locale.preferredLanguages.first?.hasPrefix("pt") == true ? .portuguese : .english
        language = d.string(forKey: "language").flatMap(Language.init) ?? system
        theme = d.string(forKey: "theme").flatMap(ThemeChoice.init) ?? .automatic
        railOnRight = flag("railOnRight", false)
        miles = flag("miles", false)
        fahrenheit = flag("fahrenheit", false)
        voice = flag("voice", true)
        automaticPages = flag("automaticPages", false)
        radar = flag("radar", false)
        ownGPS = flag("ownGPS", false)
        reserve = d.object(forKey: "reserve") == nil ? 8 : d.double(forKey: "reserve")
        price = d.double(forKey: "price")
        trackColour = d.string(forKey: "trackColour").flatMap(TrackColour.init) ?? .speed
        noticeSeen = flag("noticeSeen", false)
        func places(_ key: String) -> [Place] { d.data(forKey: key).flatMap { try? JSONDecoder().decode([Place].self, from: $0) } ?? [] }
        favourites = places("favourites")
        recents = places("recents")
    }

    private func save(_ p: [Place], _ key: String) { store.set(try? JSONEncoder().encode(p), forKey: key) }

    func remember(_ p: Place) { recents = Array(([p] + recents.filter { $0.id != p.id }).prefix(8)) }

    /// For dates and times. British for English, because Canopy's own words are.
    var locale: Locale { Locale(identifier: language == .portuguese ? "pt_PT" : "en_GB") }
    func clock(_ d: Date) -> String { d.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale)) }

    // MARK: Units

    func speed(_ kmh: Double) -> Double { miles ? kmh * 0.621371 : kmh }
    var speedUnit: String { miles ? "mph" : "km/h" }
    func distance(_ metres: Double) -> String {
        let x = metres / (miles ? 1609.344 : 1000)
        return language.number(x, x < 10 ? 1 : 0) + (miles ? " mi" : " km")
    }

    /// A value as shown: number and unit, in the driver's units.
    func show(_ s: Signal, _ v: Double) -> (number: String, unit: String) {
        switch s.unit {
        case "km/h": return (language.number(speed(v)), speedUnit)
        case "km": return (language.number(miles ? v * 0.621371 : v), miles ? "mi" : "km")
        case "°C": return (language.number(fahrenheit ? v * 1.8 + 32 : v), fahrenheit ? "°F" : "°C")
        case "L/100 km" where miles: return (v > 0.5 ? language.number(min(999, 282.481 / v)) : "–", "mpg")
        case "L/100 km": return (language.number(min(v, 99.9), 1), "L/100")
        case "kPa" where s == .railPressure: return (language.number(v / 100), "bar")
        case "kPa" where s == .filterPressure: return (language.number(v, 1), "kPa")
        case "kPa": return (language.number(v / 100, 2), "bar")
        case "V" where s == .voltage: return (language.number(v, 1), "V")
        case "g/s", "L/h", "A", "V": return (language.number(v, 1), s.unit)
        case "g": return (language.number(v, 2), "g")
        case "" where s == .lambda: return (language.number(v, 2), "λ")
        default: return (language.number(v), s.unit)
        }
    }
}
