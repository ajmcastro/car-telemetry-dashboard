import Foundation
import RouteWeather
import Telemetry
import Trips

/// Facts for the briefing before leaving. Everything is computed; the text only puts it into words.
public struct Briefing: Sendable {
    public var destination: String?
    /// Metres and seconds.
    public var distance: Double?
    public var time: Double?
    public var threats: [Threat] = []
    public var temperature: Double?
    public var tankLitres: Double?
    public var fuelOnArrival: Double?
    public var reserve = 8.0
    public var codes = 0
    public var alerts: [String] = []
    public init() {}

    public func text(_ l: Language, now: Double) -> [String] {
        var s: [String] = []
        if let destination, let distance, let time {
            s.append(l.pick("\(l.number(distance / 1000)) km to \(destination), about \(l.time(time)).", "\(l.number(distance / 1000)) km até \(destination), cerca de \(l.time(time))."))
        }
        if threats.isEmpty {
            if let temperature { s.append(l.pick("No bad weather expected, around \(l.number(temperature)) °C.", "Sem mau tempo previsto, cerca de \(l.number(temperature)) °C.")) }
        } else {
            for t in threats.sorted(by: { $0.level > $1.level }).prefix(2) {
                let name = t.kind.name(l, level: t.level)
                s.append(t.start <= now ? l.pick("\(name) right from the start.", "\(name) logo à partida.") : l.pick("\(name) after \(l.time(t.start - now)).", "\(name) daqui a \(l.time(t.start - now))."))
            }
        }
        if let fuelOnArrival {
            s.append(fuelOnArrival < reserve
                ? l.pick("Fuel is short: \(l.number(max(0, fuelOnArrival))) L on arrival, your reserve is \(l.number(reserve)) L.", "Combustível à justa: \(l.number(max(0, fuelOnArrival))) L à chegada, a sua reserva é \(l.number(reserve)) L.")
                : l.pick("Fuel is enough, \(l.number(fuelOnArrival)) L on arrival.", "O combustível chega, \(l.number(fuelOnArrival)) L à chegada."))
        } else if let tankLitres { s.append(l.pick("\(l.number(tankLitres)) L in the tank.", "\(l.number(tankLitres)) L no depósito.")) }
        if codes > 0 { s.append(codes == 1 ? l.pick("The car has stored 1 trouble code.", "O carro guardou 1 código de avaria.") : l.pick("The car has stored \(codes) trouble codes.", "O carro guardou \(codes) códigos de avaria.")) }
        s += alerts
        if codes == 0, alerts.isEmpty { s.append(l.pick("The car reports nothing unusual.", "O carro não indica nada de anormal.")) }
        return s
    }
}

/// Facts about a finished trip, compared with earlier ones on the same way.
public struct Debrief: Sendable {
    public var trip: Trip
    public var earlier: [Trip]
    public var alerts: Int
    /// Price of a litre.
    public var price: Double?

    /// - Parameter all: other trips of the same car. Those with nearly the same distance count as the same way.
    public init(_ trip: Trip, among all: [Trip], sameWay: Set<Int64>? = nil, alerts: Int = 0, price: Double? = nil) {
        self.trip = trip
        earlier = all.filter { $0.id != trip.id && $0.vehicle == trip.vehicle && $0.ended && (sameWay?.contains($0.id) ?? false) }
        self.alerts = alerts
        self.price = price
    }

    public func text(_ l: Language) -> [String] {
        var s = [l.pick("\(l.number(trip.kilometres, 1)) km in \(l.time(trip.duration)).", "\(l.number(trip.kilometres, 1)) km em \(l.time(trip.duration)).")]
        if let c = trip.litresPer100 {
            var x = l.pick("\(l.number(trip.fuel, 1)) L, \(l.number(c, 1)) L/100 km", "\(l.number(trip.fuel, 1)) L, \(l.number(c, 1)) L/100 km")
            if let price, price > 0 { x += l.pick(", about \(l.number(trip.fuel * price, 2)) €", ", cerca de \(l.number(trip.fuel * price, 2)) €") }
            s.append(x + ".")
            let others = earlier.compactMap(\.litresPer100)
            if others.count >= 2 {
                let usual = Baseline.median(others), gap = (c - usual) / usual * 100
                s.append(abs(gap) < 4 ? l.pick("About as usual on this way.", "Como é habitual neste percurso.")
                    : gap > 0 ? l.pick("\(l.number(gap)) % more than usual on this way.", "Mais \(l.number(gap)) % do que o habitual neste percurso.")
                              : l.pick("\(l.number(-gap)) % less than usual on this way.", "Menos \(l.number(-gap)) % do que o habitual neste percurso."))
            }
        }
        let standing = trip.duration - trip.moving
        if standing > 300, standing > 0.15 * trip.duration { s.append(l.pick("\(l.time(standing)) of it standing still.", "\(l.time(standing)) parado.")) }
        if alerts > 0 { s.append(alerts == 1 ? l.pick("1 alert on the way.", "1 alerta pelo caminho.") : l.pick("\(alerts) alerts on the way.", "\(alerts) alertas pelo caminho.")) }
        return s
    }
}

/// Guards what a language model wrote. It may choose words, never numbers.
public enum NumberGuard {
    static func numbers(_ s: String) -> [String] {
        s.matches(of: /\d+(?:[.,]\d+)?/).map { String($0.output).replacing(",", with: ".") }
    }

    /// True if every number in `text` stands in `facts`, and none of the facts' numbers was lost.
    public static func allows(_ text: String, facts: String) -> Bool {
        let known = Set(numbers(facts)), used = Set(numbers(text))
        guard used == known, !text.isEmpty, text.count < facts.count * 2 + 80 else { return false }
        // Numbers written as words would slip through, so any that the facts don't contain is refused too.
        let words = ["two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "twenty", "thirty", "forty", "fifty", "hundred", "double", "half",
                     "dois", "duas", "três", "quatro", "cinco", "seis", "sete", "oito", "nove", "dez", "vinte", "trinta", "quarenta", "cinquenta", "cem", "dobro", "metade"]
        func set(_ s: String) -> Set<String> { Set(s.lowercased().split { !$0.isLetter }.map(String.init)) }
        return set(text).intersection(words).isSubset(of: set(facts))
    }
}
