import Intelligence
import OBDKit
import SwiftUI
import Telemetry
import Trips

struct LogPage: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    @State private var selected: Int64?

    var body: some View {
        if cockpit.isLocked { locked } else {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(cockpit.t("Trips", "Viagens")).font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.quiet).padding(16)
                    if cockpit.trips.isEmpty { Text(cockpit.t("Your trips appear here by themselves.", "As suas viagens aparecem aqui automaticamente.")).font(.system(size: 18)).foregroundStyle(theme.quiet).padding(16) }
                    ScrollView { LazyVStack(spacing: 0) { ForEach(cockpit.trips) { row($0) } } }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).portal(theme)
                Group {
                    if let t = cockpit.trips.first(where: { $0.id == selected }) { TripView(trip: t).id(t.id) } else { CodesView() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).portal(theme)
            }
        }
    }

    private var locked: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.fill").font(.system(size: 44))
            Text(cockpit.t("Trips and codes open when you stop.", "Viagens e códigos abrem quando parar.")).font(.system(size: 22, weight: .medium))
            Text(cockpit.t("A passenger can hold the lock at the top for two seconds.", "Um passageiro pode premir o cadeado em cima durante dois segundos.")).font(.system(size: 17))
        }
        .foregroundStyle(theme.quiet).frame(maxWidth: .infinity, maxHeight: .infinity).portal(theme)
    }

    private func row(_ t: Trip) -> some View {
        Button { selected = selected == t.id ? nil : t.id } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Date(timeIntervalSince1970: t.start).formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(cockpit.settings.locale))).font(.figure(19))
                    Text(t.ended ? t.carName : cockpit.t("Now: \(t.carName)", "Agora: \(t.carName)")).font(.label).foregroundStyle(theme.quiet).lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(cockpit.settings.distance(t.distance)).font(.figure(19))
                    Text(t.litresPer100.map { let s = cockpit.settings.show(.consumption, $0); return "\(s.number) \(s.unit)" } ?? cockpit.language.time(t.duration)).font(.figure(15, .medium)).foregroundStyle(theme.quiet)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(selected == t.id ? theme.accent.opacity(0.18) : .clear).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct TripView: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    let trip: Trip
    @State private var lines: [String] = []
    @State private var alerts: [TripStore.StoredAlert] = []
    @State private var file: Exported?
    @State private var asksDelete = false

    struct Exported: Identifiable { let url: URL; var id: URL { url } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(lines, id: \.self) { Text($0).font(.system(size: 21)) }
                Button { Task { await cockpit.startReplay(trip) } } label: { action(cockpit.t("Replay", "Repetir"), "play.fill") }
                HStack {
                    Button { export(gpx: false) } label: { action("CSV", "tablecells") }
                    Button { export(gpx: true) } label: { action("GPX", "map") }
                }
                Text(cockpit.t("GPX leaves out the first and last 500 m. CSV holds no positions.", "O GPX omite os primeiros e últimos 500 m. O CSV não tem posições.")).font(.label).foregroundStyle(theme.quiet)
                if !alerts.isEmpty {
                    Text(cockpit.t("Alerts", "Alertas")).font(.system(size: 18, weight: .semibold)).foregroundStyle(theme.quiet)
                    ForEach(Array(alerts.enumerated()), id: \.offset) { _, a in
                        HStack(alignment: .firstTextBaseline) {
                            Text(cockpit.settings.clock(Date(timeIntervalSince1970: a.time))).font(.figure(17)).foregroundStyle(theme.quiet)
                            Text(a.facts).font(.system(size: 17)).foregroundStyle(a.level > 1 ? theme.caution : theme.text)
                        }
                    }
                }
                if trip.ended { Button(role: .destructive) { asksDelete = true } label: { action(cockpit.t("Delete trip", "Apagar viagem"), "trash") } }
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .task {
            lines = await cockpit.debriefLines(trip)
            alerts = (try? await cockpit.store?.alerts(trip: trip.id)) ?? []
        }
        .sheet(item: $file) { ShareSheet(url: $0.url) }
        .confirmationDialog(cockpit.t("Delete this trip for good?", "Apagar esta viagem definitivamente?"), isPresented: $asksDelete, titleVisibility: .visible) {
            Button(cockpit.t("Delete", "Apagar"), role: .destructive) { cockpit.delete(trip) }
        }
    }

    private func action(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.system(size: 19, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 52).background(theme.line, in: .rect(cornerRadius: 10)).contentShape(.rect)
    }

    private func export(gpx: Bool) {
        Task {
            guard let store = cockpit.store else { return }
            let day = Date(timeIntervalSince1970: trip.start).formatted(.iso8601.year().month().day())
            let text = gpx ? TripExport.gpx((try? await store.positions(trip: trip.id)) ?? [], name: "Canopy \(day)") : TripExport.csv((try? await store.samples(trip: trip.id)) ?? [:])
            let url = URL.temporaryDirectory.appending(path: "canopy-\(day)-\(trip.id).\(gpx ? "gpx" : "csv")")
            if (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil { file = Exported(url: url) }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

/// Trouble codes, and what the last trip was like.
struct CodesView: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme

    /// A confirmed fault is often reported as stored and as permanent. That is one fault.
    private func merged(_ all: [TroubleCode]) -> [(code: String, kinds: [TroubleCode.Kind])] {
        var out: [(code: String, kinds: [TroubleCode.Kind])] = []
        for c in all { if let i = out.firstIndex(where: { $0.code == c.code }) { out[i].kinds.append(c.kind) } else { out.append((c.code, [c.kind])) } }
        return out
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !cockpit.debrief.isEmpty {
                    Text(cockpit.t("Last trip", "Última viagem")).font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.quiet)
                    ForEach(cockpit.debrief, id: \.self) { Text($0).font(.system(size: 21)) }
                }
                HStack {
                    Text(cockpit.t("Trouble codes", "Códigos de avaria")).font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.quiet)
                    Spacer()
                    if cockpit.links.isLive {
                        Button { cockpit.links.requestCodes() } label: { Label(cockpit.t("Read again", "Ler de novo"), systemImage: "arrow.clockwise").font(.system(size: 17, weight: .medium)).padding(.vertical, 10) }.buttonStyle(.plain).foregroundStyle(theme.accent)
                    }
                }
                if let codes = cockpit.codes {
                    if codes.isEmpty { Label(cockpit.t("None. The car reports no faults.", "Nenhum. O carro não indica avarias."), systemImage: "checkmark.circle").font(.system(size: 20)) }
                    ForEach(merged(codes), id: \.code) { c in
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text(c.code).font(.system(size: 24, weight: .bold).monospaced()).foregroundStyle(c.kinds == [.pending] ? theme.text : theme.caution)
                            VStack(alignment: .leading) {
                                Text(CodeText.meaning(c.code, cockpit.language)).font(.system(size: 19))
                                Text(c.kinds.map { CodeText.kind($0, cockpit.language) }.joined(separator: ", ")).font(.label).foregroundStyle(theme.quiet)
                            }
                        }
                    }
                    Text(cockpit.t("Canopy only reads. It can't clear codes. A code says where to look, not what is broken.", "O Canopy só lê, não apaga códigos. Um código diz onde procurar, não o que está avariado.")).font(.label).foregroundStyle(theme.quiet)
                } else { Text(cockpit.t("Read when the car is connected.", "Lidos quando o carro estiver ligado.")).font(.system(size: 18)).foregroundStyle(theme.quiet) }
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct ReplayBar: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    var body: some View {
        if let r = cockpit.replay {
            HStack(spacing: 14) {
                Button { if r.time >= r.trip.last { r.seek(r.trip.start) }; r.isPlaying.toggle() } label: { Image(systemName: r.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 26)).frame(width: 60, height: 60).contentShape(.rect) }
                    .accessibilityLabel(r.isPlaying ? cockpit.t("Pause", "Pausa") : cockpit.t("Play", "Reproduzir"))
                VStack(spacing: 2) {
                    Text(cockpit.t("REPLAY", "REPETIÇÃO")).font(.system(size: 14, weight: .heavy)).foregroundStyle(theme.accent)
                    Text(Duration.seconds(r.time - r.trip.start).formatted(.time(pattern: r.trip.duration >= 3600 ? .hourMinuteSecond : .minuteSecond))).font(.figure(19))
                }
                .frame(width: 100)
                Slider(value: Binding { r.time } set: { r.seek($0) }, in: r.trip.start...max(r.trip.start + 1, r.trip.last)).tint(theme.accent)
                Button("\(Int(r.speed))×") { r.speed = r.speed >= 60 ? 1 : r.speed >= 10 ? 60 : r.speed >= 4 ? 10 : 4 }.font(.figure(21)).frame(width: 64, height: 60).contentShape(.rect)
                Button { cockpit.stopReplay() } label: { Image(systemName: "xmark").font(.system(size: 22, weight: .bold)).frame(width: 60, height: 60).contentShape(.rect) }.accessibilityLabel(cockpit.t("End replay", "Terminar repetição"))
            }
            .buttonStyle(.plain).padding(.horizontal, 12).frame(height: 88).portal(theme)
        }
    }
}
