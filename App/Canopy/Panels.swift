import Intelligence
import RouteWeather
import SwiftUI
import Telemetry

/// The groups that can stand in a portal. Small ones summarise, a tap swaps them into the large place.
enum Panel: String, CaseIterable, Identifiable {
    case map, heat, electric, treatment, engine, forces, trip, fuel, weather
    var id: String { rawValue }

    var signals: [Signal] {
        switch self {
        case .heat: [.coolant, .oil, .intakeAir, .chargeAir, .catalyst, .exhaust, .outside]
        case .electric: [.voltage, .hybridCharge, .hybridCurrent, .hybridVoltage]
        case .treatment: [.filterPressure, .regenerationTrigger, .regeneration, .adBlueLevel, .adBlueQuality, .adBlueTemperature]
        case .engine: [.load, .torque, .boost, .airFlow]
        case .fuel: [.consumption, .fuelRate, .tank]
        case .trip, .map, .weather, .forces: []
        }
    }

    static func signals(on p: Page) -> [Signal] {
        switch p {
        case .fly: [.coolant, .oil, .voltage]
        case .eng: [.pedal, .throttle, .airFlow, .boost, .intakePressure, .railPressure, .fuelRate, .lambda, .ignitionAdvance, .turboVanes, .torque, .load, .shortTrim, .longTrim]
        case .sys: Panel.heat.signals + Panel.electric.signals + Panel.treatment.signals
        case .fuel: Panel.fuel.signals
        case .nav, .log: []
        }
    }

    @MainActor func title(_ c: Cockpit) -> String {
        switch self {
        case .map: c.t("Map", "Mapa")
        case .heat: c.t("Heat", "Temperaturas")
        case .electric: c.t("Electrics", "Eletricidade")
        case .treatment: c.t("Exhaust treatment", "Tratamento de gases")
        case .engine: c.t("Engine", "Motor")
        case .forces: c.t("Forces", "Forças")
        case .trip: c.t("Trip", "Viagem")
        case .fuel: c.t("Fuel", "Combustível")
        case .weather: c.t("Weather", "Meteorologia")
        }
    }

    /// Only what this car can fill.
    @MainActor static func offered(_ c: Cockpit) -> [Panel] {
        allCases.filter { p in
            switch p {
            case .treatment: !c.available.isDisjoint(with: [.adBlueLevel, .filterPressure, .regenerationTrigger])
            case .forces: c.available.contains(.cornering)
            case .heat, .electric, .engine, .fuel: !c.available.isDisjoint(with: p.signals)
            default: true
            }
        }
    }
}

struct PanelView: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    let panel: Panel
    var large = false

    var body: some View {
        if panel == .map, large { MapPortal().clipShape(.rect(cornerRadius: 14)) } else {
            // Twice a second is enough for values that change slowly, and saves heat.
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                VStack(alignment: .leading, spacing: large ? 14 : 7) {
                    Text(panel.title(cockpit)).font(.system(size: large ? 20 : 16, weight: .semibold)).foregroundStyle(theme.quiet)
                    content
                    Spacer(minLength: 0)
                }
                .padding(large ? 22 : 11)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    @ViewBuilder private var content: some View {
        let shown = panel.signals.filter { cockpit.available.contains($0) && $0 != .regeneration }
        switch panel {
        case .map: PlaceSummary()
        case .forces:
            ForceMeter().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .trip: TripSummary(large: large)
        case .weather: WeatherSummary(large: large)
        case .fuel where !large:
            RangeBar(signal: cockpit.available.contains(.tank) ? .tank : .fuelRate)
            Figure(cockpit.range.map { cockpit.settings.distance($0 * 1000) } ?? "–", cockpit.t("range", "autonomia"))
        default:
            if panel == .treatment, cockpit.available.contains(.regeneration) { RegenerationLine() }
            ForEach(large ? shown : Array(shown.prefix(panel == .treatment ? 1 : 2)), id: \.self) { RangeBar(signal: $0, large: large) }
        }
    }
}

struct Figure: View {
    @Environment(\.theme) private var theme
    let value: String, label: String
    var size: CGFloat = 26
    init(_ value: String, _ label: String, size: CGFloat = 26) { self.value = value; self.label = label; self.size = size }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value).font(.figure(size)).foregroundStyle(theme.text).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.label).foregroundStyle(theme.quiet).lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }
}

struct RegenerationLine: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    var body: some View {
        let on = cockpit.hub.current(.regeneration, at: cockpit.hubNow) == 1
        Label(on ? cockpit.t("Regeneration running", "Regeneração em curso") : cockpit.t("No regeneration", "Sem regeneração"), systemImage: on ? "flame.fill" : "flame")
            .font(.system(size: 17, weight: .medium)).foregroundStyle(on ? theme.accent : theme.quiet)
    }
}

struct PlaceSummary: View {
    @Environment(Cockpit.self) private var cockpit
    var body: some View {
        let c = cockpit
        if let left = c.route.toGo, let time = c.route.timeToGo {
            Figure(c.settings.distance(left), c.route.destination?.name ?? "")
            Figure(c.language.time(time), c.t("to go", "em falta"))
        } else {
            Figure(c.hub.current(.gradient, at: c.hubNow).map { "\(c.language.number($0, 0)) %" } ?? "–", c.t("gradient", "inclinação"))
            Figure(c.position?.altitude.map { "\(Int($0)) m" } ?? "–", c.t("altitude", "altitude"))
        }
    }
}

struct TripSummary: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    let large: Bool
    var body: some View {
        let c = cockpit, t = c.replay?.trip ?? c.trip, size: CGFloat = large ? 40 : 26
        if let t {
            Figure(c.settings.distance(t.distance), c.language.time(t.duration), size: size)
            Figure(t.litresPer100.map { c.settings.show(.consumption, $0).number } ?? "–", c.settings.miles ? "mpg" : "L/100 km", size: size)
            if large {
                if t.fuelKnown { Figure(c.language.number(t.fuel, 2) + " L", c.t("used", "gastos"), size: size) }
                if let v = t.averageSpeed { Figure("\(c.language.number(c.settings.speed(v))) \(c.settings.speedUnit)", c.t("average while moving", "média em andamento"), size: size) }
                Figure("\(c.language.number(c.settings.speed(t.maxSpeed))) \(c.settings.speedUnit)", c.t("highest", "máxima"), size: size)
                Figure(c.language.time(c.drivingFor), c.t("without a break", "sem pausa"), size: size)
            }
        } else { Text(c.t("Starts with the engine", "Começa com o motor")).font(.system(size: 17)).foregroundStyle(theme.quiet) }
    }
}

struct WeatherSummary: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    let large: Bool
    var body: some View {
        let c = cockpit
        if let f = c.forecast, let first = f.samples.first {
            Figure(c.settings.show(.outside, first.weather.temperature).number + " " + c.settings.show(.outside, 0).unit, c.t("forecast here", "previsão aqui"), size: large ? 40 : 26)
            Figure("\(c.language.number(c.settings.speed(first.weather.wind))) \(c.settings.speedUnit)", c.t("wind, gusts \(Int(c.settings.speed(first.weather.gust)))", "vento, rajadas \(Int(c.settings.speed(first.weather.gust)))"), size: large ? 32 : 22)
            if large {
                ForEach(f.threats.prefix(4)) { t in
                    Label(threatText(t), systemImage: t.kind.symbol).font(.system(size: 20, weight: .medium)).foregroundStyle(t.level > 1 ? theme.caution : theme.text)
                }
                ForEach(c.warnings.prefix(3)) { w in
                    Label("\(w.kind), \(w.area)", systemImage: "exclamationmark.shield").font(.system(size: 18)).foregroundStyle(w.colour == .yellow ? theme.text : theme.caution)
                }
                // The licences of the data ask for this line.
                VStack(alignment: .leading) {
                    Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
                    if !c.warnings.isEmpty { Text(IPMA.attribution) }
                }
                .font(.label).foregroundStyle(theme.quiet)
            }
        } else {
            Text(c.weatherFailed ? c.t("No connection", "Sem ligação") : c.position == nil ? c.t("Waiting for the position", "À espera da posição") : c.t("Loading", "A carregar"))
                .font(.system(size: 17)).foregroundStyle(theme.quiet)
        }
    }

    private func threatText(_ t: Threat) -> String {
        let wait = t.start - Date().timeIntervalSince1970
        return t.kind.name(cockpit.language, level: t.level) + (wait > 60 ? cockpit.t(" in \(cockpit.language.time(wait))", " daqui a \(cockpit.language.time(wait))") : cockpit.t(" now", " agora"))
    }
}

extension ThreatKind {
    var symbol: String {
        switch self {
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .fog: "cloud.fog.fill"
        case .crosswind: "wind"
        case .ice: "snowflake"
        case .heat: "thermometer.sun.fill"
        case .glare: "sun.horizon.fill"
        }
    }
}
