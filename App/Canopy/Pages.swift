import Intelligence
import RouteWeather
import SwiftUI
import Telemetry

struct FlyPage: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    let tall: Bool

    var body: some View {
        // The one in the large place isn't repeated below.
        let small = [Panel.map, .heat, .fuel, .treatment, .electric, .trip, .weather, .forces, .engine].filter { $0 != cockpit.companion && Panel.offered(cockpit).contains($0) }.prefix(4)
        VStack(spacing: 8) {
            let main = tall ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            main {
                FlightDial().padding(10).frame(maxWidth: .infinity, maxHeight: .infinity).portal(theme)
                PanelView(panel: cockpit.companion, large: true).frame(maxWidth: .infinity, maxHeight: .infinity).portal(theme)
            }
            HStack(spacing: 8) {
                ForEach(Array(small)) { p in
                    Button { cockpit.companion = p } label: { PanelView(panel: p).frame(height: 158).portal(theme) }.buttonStyle(.plain)
                }
            }
            .frame(height: 158)
        }
    }
}

/// The chain of causes from the foot to the road. A weak link shows: pedal down, but air flat and boost low.
struct EnginePage: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme

    private var chain: [(String, [Signal])] {
        [(cockpit.t("Driver", "Condutor"), [.pedal, .throttle, .load]),
         (cockpit.t("Air", "Ar"), [.airFlow, .boost, .intakePressure, .turboVanes]),
         (cockpit.t("Fuel", "Combustível"), [.railPressure, .fuelRate, .lambda]),
         (cockpit.t("Burn", "Combustão"), [.ignitionAdvance, .shortTrim, .longTrim]),
         (cockpit.t("Result", "Resultado"), [.torque, .power])]
            .map { ($0.0, $0.1.filter(cockpit.available.contains)) }.filter { !$0.1.isEmpty }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            VStack(spacing: 8) {
                HStack(spacing: 0) {
                    ForEach(Array(chain.enumerated()), id: \.offset) { i, step in
                        if i > 0 { Image(systemName: "chevron.right").font(.system(size: 20, weight: .bold)).foregroundStyle(theme.quiet).frame(width: 26) }
                        VStack(alignment: .leading, spacing: 18) {
                            Text(step.0).font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.quiet)
                            ForEach(step.1.prefix(3), id: \.self) { RangeBar(signal: $0) }
                            Spacer(minLength: 0)
                        }
                        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).portal(theme)
                    }
                }
                .frame(height: 262)
                HStack(spacing: 8) {
                    ForEach([Signal.rpm, .boost, .torque, .airFlow].filter(cockpit.available.contains).prefix(3), id: \.self) { s in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack { Text(s.name(cockpit.language)).foregroundStyle(theme.quiet); Spacer(); Text(cockpit.t("2 min", "2 min")).foregroundStyle(theme.quiet) }.font(.label)
                            TrendLine(signal: s)
                        }
                        .padding(12).portal(theme)
                    }
                }
            }
        }
        .overlay { if chain.isEmpty { NoData() } }
    }
}

struct SystemsPage: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme

    var body: some View {
        let groups = [Panel.heat, .electric, .treatment].map { p in (p, p.signals.filter { cockpit.available.contains($0) && $0 != .regeneration }) }.filter { !$0.1.isEmpty }
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            HStack(spacing: 8) {
                ForEach(groups, id: \.0) { p, signals in
                    VStack(alignment: .leading, spacing: 18) {
                        Text(p.title(cockpit)).font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.quiet)
                        if p == .treatment, cockpit.available.contains(.regeneration) { RegenerationLine() }
                        ForEach(signals, id: \.self) { RangeBar(signal: $0, large: signals.count < 7) }
                        Spacer(minLength: 0)
                        // The two minutes behind the number: rising is another story than high.
                        if signals.count < 6, let s = trend(p) {
                            Text(cockpit.t("\(s.name(cockpit.language)), 2 min", "\(s.name(cockpit.language)), 2 min")).font(.label).foregroundStyle(theme.quiet)
                            TrendLine(signal: s).frame(maxHeight: 130)
                        }
                        if p == .heat, cockpit.learning { Text(cockpit.t("Still learning what is normal for this car", "Ainda a aprender o que é normal neste carro")).font(.label).foregroundStyle(theme.quiet) }
                    }
                    .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).portal(theme)
                }
            }
        }
        .overlay { if groups.isEmpty { NoData() } }
    }
}

extension SystemsPage {
    fileprivate func trend(_ p: Panel) -> Signal? {
        let wanted: Signal = switch p { case .heat: cockpit.available.contains(.oil) ? .oil : .coolant; case .electric: .voltage; default: .filterPressure }
        return cockpit.available.contains(wanted) ? wanted : nil
    }
}

struct NoData: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "car.side").font(.system(size: 44))
            Text(cockpit.t("Values appear when the car answers", "Os valores aparecem quando o carro responder")).font(.system(size: 20))
        }
        .foregroundStyle(theme.quiet)
    }
}

struct FuelPage: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    let tall: Bool

    var body: some View {
        let layout = tall ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let c = cockpit, e = c.settings
            layout {
                box(c.t("Now", "Agora")) {
                    // Per distance means nothing while standing, so the unit changes.
                    let per = c.hub.current(.consumption, at: c.hubNow)
                    if let per { let s = e.show(.consumption, per); Figure(s.number, e.miles ? "mpg" : "L/100 km", size: 76) }
                    else { Figure(c.hub.current(.fuelRate, at: c.hubNow).map { c.language.number($0, 1) } ?? "–", "L/h", size: 76) }
                    TrendLine(signal: .fuelRate).frame(maxHeight: 200)
                    if let t = c.trip, let x = t.litresPer100 { Figure(e.show(.consumption, x).number, c.t("this trip", "nesta viagem"), size: 34) }
                    if let u = c.usualConsumption { Figure(e.show(.consumption, u).number, c.t("usual in this car", "habitual neste carro"), size: 34) }
                }
                box(c.t("Tank", "Depósito")) {
                    Figure(c.tankLitres.map { "\(c.language.number($0)) L" } ?? "–", c.profile.tankLitres.map { c.t("of \(Int($0)) L", "de \(Int($0)) L") } ?? "", size: 60)
                    if c.available.contains(.tank) { RangeBar(signal: .tank, large: true) }
                    Figure(c.range.map { e.distance($0 * 1000) } ?? "–", c.t("range", "autonomia"), size: 44)
                    if let t = c.trip, t.fuelKnown {
                        Figure("\(c.language.number(t.fuel, 2)) L", c.t("used on this trip", "gastos nesta viagem"), size: 30)
                        if e.price > 0 { Figure("\(c.language.number(t.fuel * e.price, 2)) €", c.t("cost so far", "custo até agora"), size: 30) }
                    }
                }
                box(c.t("On arrival", "À chegada")) {
                    if let x = c.fuelOnArrival, let name = c.route.destination?.name {
                        let short = x < e.reserve
                        Label(short ? c.t("Below your reserve", "Abaixo da reserva") : c.t("Enough", "Chega"), systemImage: short ? "exclamationmark.triangle.fill" : "checkmark.circle")
                            .font(.system(size: 20, weight: .semibold)).foregroundStyle(short ? theme.caution : theme.accent)
                        Figure("\(c.language.number(max(0, x))) L", name, size: 60)
                        Text(c.t("Reserve \(Int(e.reserve)) L", "Reserva \(Int(e.reserve)) L")).font(.system(size: 18)).foregroundStyle(theme.quiet)
                        if let w = c.forecast?.meanHeadwind, abs(w) > 5 {
                            Label(w > 0 ? c.t("Headwind \(Int(e.speed(w))) \(e.speedUnit)", "Vento contra \(Int(e.speed(w))) \(e.speedUnit)") : c.t("Tailwind \(Int(e.speed(-w))) \(e.speedUnit)", "Vento a favor \(Int(e.speed(-w))) \(e.speedUnit)"), systemImage: "wind").font(.system(size: 18))
                        }
                        let h = c.route.climb(from: c.route.along, to: c.route.path?.length ?? 0)
                        if h.up > 50 { Label(c.t("Climb \(Int(h.up)) m", "Subida \(Int(h.up)) m"), systemImage: "mountain.2").font(.system(size: 18)) }
                        ForEach(c.route.stops) { s in
                            Label("\(s.name), \(e.distance(s.along - c.route.along))", systemImage: "fuelpump.fill").font(.system(size: 18)).lineLimit(1)
                        }
                    } else {
                        Text(c.t("Choose a destination on the map before leaving.", "Escolha um destino no mapa antes de partir.")).font(.system(size: 20)).foregroundStyle(theme.quiet)
                    }
                    if (c.predictor?.trips ?? 0) < 3 { Text(c.t("Rough estimate: still learning this car", "Estimativa: ainda a conhecer este carro")).font(.label).foregroundStyle(theme.quiet) }
                }
            }
        }
    }

    private func box(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.quiet)
            content()
            Spacer(minLength: 0)
        }
        .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).portal(theme)
    }
}

struct NavPage: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    @State private var searching = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            MapPortal(controls: true).clipShape(.rect(cornerRadius: 14))
            HStack(alignment: .bottom, spacing: 10) {
                if let d = cockpit.route.destination { trip(d) }
                else if !cockpit.isLocked {
                    Button { searching = true } label: { Label(cockpit.t("Destination", "Destino"), systemImage: "magnifyingglass").font(.system(size: 20, weight: .semibold)).padding(.horizontal, 20).frame(height: 60) }
                        .buttonStyle(.plain).background(theme.panel, in: .rect(cornerRadius: 12))
                }
                Spacer()
                TrackColourPicker()
            }
            .padding(12)
        }
        .sheet(isPresented: $searching) { DestinationView().environment(cockpit).environment(\.theme, theme) }
        .onChange(of: cockpit.isLocked) { _, locked in if locked { searching = false } }
    }

    private func trip(_ d: Place) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(d.name).font(.system(size: 19, weight: .semibold)).lineLimit(1)
                if let left = cockpit.route.toGo, let time = cockpit.route.timeToGo { Text("\(cockpit.settings.distance(left)) · \(cockpit.language.time(time))").font(.figure(19)).foregroundStyle(theme.quiet) }
                else { Text(cockpit.route.failed ? cockpit.t("No route found", "Sem percurso") : cockpit.t("Finding the way", "A procurar percurso")).font(.system(size: 17)).foregroundStyle(theme.quiet) }
            }
            Button { Task { await cockpit.brief() } } label: { Image(systemName: "speaker.wave.2.fill").font(.system(size: 22)).frame(width: 56, height: 52).contentShape(.rect) }.accessibilityLabel(cockpit.t("Briefing", "Resumo"))
            Button { cockpit.route.clear() } label: { Image(systemName: "xmark").font(.system(size: 20, weight: .bold)).frame(width: 56, height: 52).contentShape(.rect) }.accessibilityLabel(cockpit.t("End route", "Terminar percurso"))
        }
        .buttonStyle(.plain).padding(.leading, 16).padding(.vertical, 6).background(theme.panel, in: .rect(cornerRadius: 12)).frame(maxWidth: 480, alignment: .leading)
    }
}

/// What the colours of the track mean, and a tap to change it.
struct TrackColourPicker: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    var body: some View {
        let e = cockpit.settings
        Button {
            let all = TrackColour.allCases
            e.trackColour = all[(all.firstIndex(of: e.trackColour)! + 1) % all.count]
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack { Text(name).fontWeight(.semibold); Spacer(); Text(top).foregroundStyle(theme.quiet) }.font(.label)
                LinearGradient(colors: [Color(red: 0.25, green: 0.45, blue: 0.95), Color(red: 0.35, green: 0.8, blue: 0.9), Color(red: 0.98, green: 0.85, blue: 0.35), Color(red: 0.9, green: 0.25, blue: 0.2)], startPoint: .leading, endPoint: .trailing)
                    .frame(height: 8).clipShape(.capsule)
            }
            .padding(12).frame(width: 210, height: 60).background(theme.panel, in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
    private var name: String {
        switch cockpit.settings.trackColour { case .speed: cockpit.t("Speed", "Velocidade"); case .consumption: cockpit.t("Consumption", "Consumo"); case .altitude: "Altitude" }
    }
    private var top: String {
        switch cockpit.settings.trackColour { case .speed: "130 km/h"; case .consumption: "14 L/100"; case .altitude: "800 m" }
    }
}

struct DestinationView: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.dismiss) private var dismiss
    @State private var search = PlaceSearch()

    var body: some View {
        NavigationStack {
            List {
                if search.text.isEmpty {
                    section(cockpit.t("Favourites", "Favoritos"), cockpit.settings.favourites)
                    section(cockpit.t("Recent", "Recentes"), cockpit.settings.recents)
                } else {
                    ForEach(search.results, id: \.self) { r in
                        Button { Task { if let p = await search.place(r) { go(p) } } } label: { VStack(alignment: .leading) { Text(r.title).font(.title3); Text(r.subtitle).foregroundStyle(.secondary) } }
                    }
                }
            }
            .searchable(text: $search.text, placement: .navigationBarDrawer(displayMode: .always), prompt: cockpit.t("Place or address", "Local ou morada"))
            .navigationTitle(cockpit.t("Destination", "Destino")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(cockpit.t("Close", "Fechar")) { dismiss() } }
        }
        .onAppear { search.near(cockpit.position?.place) }
    }

    @ViewBuilder private func section(_ title: String, _ places: [Place]) -> some View {
        if !places.isEmpty {
            Section(title) {
                ForEach(places) { p in
                    HStack {
                        Button { go(p) } label: { Text(p.name).font(.title3).frame(maxWidth: .infinity, alignment: .leading) }
                        let on = cockpit.settings.favourites.contains(p)
                        Button { if on { cockpit.settings.favourites.removeAll { $0 == p } } else { cockpit.settings.favourites.append(p) } } label: { Image(systemName: on ? "star.fill" : "star") }
                            .buttonStyle(.borderless).accessibilityLabel(cockpit.t("Favourite", "Favorito"))
                    }
                }
            }
        }
    }

    private func go(_ p: Place) {
        cockpit.settings.remember(p)
        dismiss()
        if let here = cockpit.position?.place { Task { await cockpit.route.go(to: p, from: here) } }
        else { Task { await cockpit.route.go(to: p, from: p.coordinate) } }
    }
}
