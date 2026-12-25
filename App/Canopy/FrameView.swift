import Intelligence
import RouteWeather
import SwiftUI
import Telemetry

/// Everything that stays in place on every page: status strip on top, rail at the side, weather below.
struct FrameView: View {
    @Environment(Cockpit.self) private var cockpit
    let model: CanopyModel

    var body: some View {
        @Bindable var cockpit = cockpit
        // Checked once a minute: the sun is slow.
        TimelineView(.everyMinute) { _ in
            let theme = Theme.now(cockpit.settings.theme, at: cockpit.position?.place)
            GeometryReader { g in
                let narrow = g.size.width < 900
                VStack(spacing: 8) {
                    StatusStrip(narrow: narrow)
                    HStack(spacing: 8) {
                        if !cockpit.settings.railOnRight { Rail(narrow: narrow) }
                        VStack(spacing: 8) {
                            page(narrow || g.size.height > g.size.width).frame(maxWidth: .infinity, maxHeight: .infinity)
                            if cockpit.replay != nil { ReplayBar() } else { WeatherTimeline() }
                        }
                        if cockpit.settings.railOnRight { Rail(narrow: narrow) }
                    }
                }
                .padding(8)
                // A warning is seen from the corner of the eye, whatever page is open.
                .overlay { if cockpit.topAlert?.level == .warning { Rectangle().strokeBorder(theme.warning, lineWidth: 6).ignoresSafeArea().allowsHitTesting(false) } }
            }
            .background(theme.ground.ignoresSafeArea())
            .foregroundStyle(theme.text)
            .environment(\.theme, theme)
            .preferredColorScheme(theme.isDark ? .dark : .light)
        }
        .dynamicTypeSize(.large)
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
        .sheet(isPresented: $cockpit.showsSettings) { SettingsView(model: model).environment(cockpit).environment(\.locale, Locale(identifier: cockpit.language.rawValue)) }
        .fullScreenCover(isPresented: Binding { !cockpit.settings.noticeSeen } set: { _ in }) { NoticeView().environment(cockpit).environment(\.colorScheme, .dark) }
        .onChange(of: cockpit.isLocked) { _, locked in if locked { cockpit.showsSettings = false } }
    }

    @ViewBuilder private func page(_ tall: Bool) -> some View {
        switch cockpit.page {
        case .fly: FlyPage(tall: tall)
        case .eng: EnginePage()
        case .sys: SystemsPage()
        case .fuel: FuelPage(tall: tall)
        case .nav: NavPage()
        case .log: LogPage()
        }
    }
}

struct Rail: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    let narrow: Bool

    static func symbol(_ p: Page) -> String {
        switch p { case .fly: "gauge.with.needle"; case .eng: "engine.combustion"; case .sys: "thermometer.medium"; case .fuel: "fuelpump"; case .nav: "map"; case .log: "list.bullet.rectangle" }
    }
    private func name(_ p: Page) -> String {
        switch p {
        case .fly: cockpit.t("DRIVE", "CONDUZIR")
        case .eng: cockpit.t("ENGINE", "MOTOR")
        case .sys: cockpit.t("SYSTEMS", "SISTEMAS")
        case .fuel: cockpit.t("FUEL", "COMBUST.")
        case .nav: cockpit.t("MAP", "MAPA")
        case .log: cockpit.t("LOG", "REGISTO")
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Page.allCases, id: \.self) { p in
                let on = cockpit.page == p, alert = cockpit.alerts.first { Cockpit.page(for: $0.page) == p && $0.level >= .caution }
                Button { cockpit.pick(p) } label: {
                    VStack(spacing: 6) {
                        Image(systemName: Self.symbol(p)).font(.system(size: 27, weight: .medium))
                        Text(name(p)).font(.system(size: 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .foregroundStyle(on ? theme.panel : theme.text)
                    .background(on ? theme.accent : theme.panel, in: .rect(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(on ? .clear : theme.line) }
                    .overlay(alignment: .topTrailing) {
                        if let alert { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 16)).foregroundStyle(alert.level == .warning ? theme.warning : theme.caution).padding(7) }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(width: narrow ? 78 : 88)
    }
}

struct StatusStrip: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    let narrow: Bool
    @State private var holding = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            HStack(spacing: 14) {
                links
                if let a = cockpit.topAlert { AlertStrip(alert: a, more: cockpit.alerts.filter { !$0.acknowledged }.count - 1) } else { calm }
                figures
                gear
            }
            .frame(height: 56)
            .padding(.horizontal, 12)
            .portal(theme)
        }
    }

    private var links: some View {
        HStack(spacing: 12) {
            let m = cockpit.links
            if m.isSimulated { Text("DEMO").font(.system(size: 15, weight: .heavy)).foregroundStyle(theme.ground).padding(.horizontal, 7).padding(.vertical, 3).background(theme.caution, in: .rect(cornerRadius: 5)) }
            // State by symbol, not only by colour.
            state("car.fill", m.isLive, m.isLive ? "\(Int(m.rpmMeter.rate(at: cockpit.now).rounded())) Hz" : cockpit.t("no car", "sem carro"))
            state("location.fill", cockpit.position != nil && cockpit.position?.estimated == false, cockpit.position.map { "\(Int($0.accuracy)) m" } ?? cockpit.t("no GPS", "sem GPS"))
            if !narrow { state("wifi", m.internet == true, "") }
            if cockpit.recordingFailed { state("record.circle", false, cockpit.t("not recording", "sem gravação")) }
        }
    }

    private func state(_ symbol: String, _ ok: Bool, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).symbolVariant(ok ? .none : .slash).foregroundStyle(ok ? theme.quiet : theme.caution)
            Text(text).font(.figure(15, .medium)).foregroundStyle(ok ? theme.quiet : theme.caution)
        }
        .font(.system(size: 17))
        .accessibilityElement(children: .combine)
    }

    private var calm: some View {
        Text(phase).font(.system(size: 18, weight: .medium)).foregroundStyle(theme.quiet).frame(maxWidth: .infinity)
    }

    private var phase: String {
        if cockpit.replay != nil { return cockpit.t("REPLAY", "REPETIÇÃO") }
        if !cockpit.links.isLive { return cockpit.links.isSimulated ? cockpit.t("Starting the demo", "A iniciar a demonstração") : connection }
        return switch cockpit.phase {
        case .parked: cockpit.t("Parked", "Parado")
        case .start: cockpit.t("Ready", "Pronto")
        case .warmUp: cockpit.t("Warming up", "A aquecer")
        case .town: cockpit.t("On the road", "Em viagem")
        case .cruise: cockpit.t("Cruising", "Em cruzeiro")
        case .arrival: cockpit.t("Arriving", "A chegar")
        }
    }

    private var connection: String {
        let s = cockpit.links.adapterState
        return s.hasPrefix("Adapter OK") ? cockpit.t("Adapter connected. Switch the ignition on", "Adaptador ligado. Ligue a ignição")
            : s.hasPrefix("No adapter") ? cockpit.t("No adapter. Plug in the MX+", "Sem adaptador. Ligue o MX+") : cockpit.t("Connecting to the car", "A ligar ao carro")
    }

    private var figures: some View {
        HStack(spacing: 16) {
            // The forecast says how warm it is outside; the car's sensor reads high near the engine.
            if let t = cockpit.forecast?.samples.first?.weather.temperature {
                let s = cockpit.settings.show(.outside, t)
                Text("\(s.number) \(s.unit)").foregroundStyle(theme.text)
            }
            if let time = cockpit.route.timeToGo { Label(cockpit.settings.clock(Date(timeIntervalSinceNow: time)), systemImage: "flag.checkered").foregroundStyle(theme.accent) }
            Text(cockpit.settings.clock(Date())).foregroundStyle(theme.text)
        }
        .font(.figure(19))
    }

    private var gear: some View {
        Image(systemName: cockpit.isLocked ? "lock.fill" : "gearshape.fill")
            .font(.system(size: 22)).foregroundStyle(holding ? theme.accent : theme.quiet)
            .frame(width: 52, height: 52).contentShape(.rect)
            .scaleEffect(holding ? 1.25 : 1).animation(.easeOut(duration: 0.3), value: holding)
            .onTapGesture { if !cockpit.isLocked { cockpit.showsSettings = true } }
            // On purpose slow: a passenger can, a driver shouldn't.
            .onLongPressGesture(minimumDuration: 2) { if cockpit.isLocked { cockpit.unlocked = true } } onPressingChanged: { holding = $0 && cockpit.isLocked }
            .accessibilityLabel(cockpit.isLocked ? cockpit.t("Locked while driving. A passenger can hold for two seconds", "Bloqueado em andamento. Um passageiro pode premir dois segundos") : cockpit.t("Settings", "Definições"))
            .accessibilityAddTraits(.isButton)
    }
}

/// One alert at a time. Tapping it opens the page that explains it; the button at its end acknowledges it.
struct AlertStrip: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    let alert: Intelligence.Alert
    let more: Int

    var body: some View {
        let text = cockpit.text(alert)
        let colour = switch alert.level { case .warning: theme.warning; case .caution: theme.caution; case .advisory: theme.accent }
        // Level by word and shape as well as by colour.
        let (word, symbol) = switch alert.level {
        case .warning: (cockpit.t("WARNING", "PERIGO"), "exclamationmark.octagon.fill")
        case .caution: (cockpit.t("CAUTION", "ATENÇÃO"), "exclamationmark.triangle.fill")
        case .advisory: (cockpit.t("NOTE", "NOTA"), "info.circle.fill")
        }
        HStack(spacing: 10) {
            Button { cockpit.pick(Cockpit.page(for: alert.page)) } label: {
                HStack(spacing: 10) {
                    Image(systemName: symbol).font(.system(size: 22))
                    Text(word).font(.system(size: 15, weight: .heavy))
                    Text(text.title + (text.action.isEmpty ? "" : ". " + text.action)).font(.system(size: 19, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.65)
                    Spacer(minLength: 0)
                    if more > 0 { Text("+\(more)").font(.figure(17)) }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button { cockpit.acknowledge(alert) } label: { Image(systemName: "checkmark").font(.system(size: 20, weight: .bold)).frame(width: 60, height: 48).contentShape(.rect) }
                .buttonStyle(.plain).accessibilityLabel(cockpit.t("Acknowledge", "Confirmar"))
        }
        .padding(.leading, 12)
        .frame(maxWidth: .infinity, minHeight: 48)
        .foregroundStyle(theme.isDark ? .black : .white)
        .background(colour, in: .rect(cornerRadius: 9))
    }
}

/// The coming hours or kilometres as a strip: what is met, where and when.
struct WeatherTimeline: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            let now = context.date.timeIntervalSince1970
            HStack(spacing: 12) {
                if let f = cockpit.forecast, let first = f.samples.first, let last = f.samples.last, last.eta > now {
                    let from = min(first.eta, now), span = max(600, last.eta - from)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.hasRoute ? cockpit.t("AHEAD", "PERCURSO") : cockpit.t("NEXT 6 H", "PRÓX. 6 H")).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.quiet)
                        let age = now - f.made
                        Text(age > 3600 ? cockpit.t("\(cockpit.language.time(age)) old", "há \(cockpit.language.time(age))") : cockpit.links.isSimulated && cockpit.links.hasStorm ? "Demo" : "Open-Meteo").font(.system(size: 14)).foregroundStyle(age > 3600 ? theme.caution : theme.quiet)
                    }
                    .frame(width: 92, alignment: .leading)
                    GeometryReader { g in
                        ZStack(alignment: .topLeading) {
                            strip(f, from, span, g.size)
                            ForEach(f.threats) { t in block(t, from, span, g.size) }
                        }
                    }
                } else {
                    Text(cockpit.weatherFailed ? cockpit.t("No weather: no connection", "Sem meteorologia: sem ligação") : cockpit.position == nil ? cockpit.t("Weather appears with the position", "A meteorologia aparece com a posição") : cockpit.t("Loading the weather", "A carregar a meteorologia"))
                        .font(.system(size: 17)).foregroundStyle(theme.quiet).frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(height: 88)
            .portal(theme)
        }
    }

    private func strip(_ f: RouteForecast, _ from: Double, _ span: Double, _ size: CGSize) -> some View {
        Canvas { c, size in
            c.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: size.width, height: size.height - 24), cornerRadius: 6), with: .color(theme.line.opacity(0.6)))
            // Temperature under the strip, at even distances.
            let step = max(1, Int((Double(f.samples.count) / Double(max(2, size.width / 150))).rounded(.up)))
            for i in stride(from: 0, to: f.samples.count, by: step) {
                let s = f.samples[i], x = size.width * (s.eta - from) / span
                let v = cockpit.settings.show(.outside, s.weather.temperature)
                let time = cockpit.settings.clock(Date(timeIntervalSince1970: s.eta))
                let at = min(size.width - 50, max(50, x))
                c.draw(Text("\(time)  \(v.number)°").font(.figure(15, .medium)).foregroundStyle(theme.quiet), at: CGPoint(x: at, y: size.height - 9))
                c.draw(Text(Image(systemName: Self.sky(s))).font(.system(size: 20)).foregroundStyle(theme.quiet), at: CGPoint(x: at, y: (size.height - 24) / 2))
            }
        }
    }

    /// Fair weather in quiet symbols; anything to act on lies over them as a block.
    private static func sky(_ s: RouteSample) -> String {
        let up = s.sun.elevation > 0
        if s.weather.rain >= 0.1 { return "cloud.rain" }
        return s.weather.cloud > 75 ? "cloud" : s.weather.cloud > 30 ? (up ? "cloud.sun" : "cloud.moon") : up ? "sun.max" : "moon.stars"
    }

    private func block(_ t: Threat, _ from: Double, _ span: Double, _ size: CGSize) -> some View {
        let a = max(0, (t.start - from) / span), b = min(1, (t.end - from) / span)
        // Several at once share the height.
        let all = cockpit.forecast?.threats ?? [], same = all.filter { $0.start < t.end && $0.end > t.start }, row = same.firstIndex(of: t) ?? 0
        let h = (size.height - 24) / CGFloat(max(1, same.count)), w = max(36, size.width * (b - a))
        return HStack(spacing: 6) {
            Image(systemName: t.kind.symbol)
            if w > 130 { Text(t.kind.name(cockpit.language, level: t.level)).lineLimit(1) }
        }
        .font(.system(size: h > 30 ? 17 : 13, weight: .semibold))
        .foregroundStyle(theme.isDark ? .black : .white)
        .frame(width: w, height: h - 2)
        .background(t.level > 1 ? theme.caution : theme.accent, in: .rect(cornerRadius: 5))
        .offset(x: min(size.width - w, size.width * a), y: CGFloat(row) * h)
        .accessibilityLabel(t.kind.name(cockpit.language, level: t.level))
    }
}
