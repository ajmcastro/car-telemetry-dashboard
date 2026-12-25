import MapKit
import OBDSimulator
import SwiftUI
import Telemetry

/// A plain screen with everything the car says, for finding out why something is wrong.
struct DiagnosticView: View {
    let model: CanopyModel

    var body: some View {
        VStack(spacing: 12) {
            header
            HStack(spacing: 12) {
                adapterCard
                positionCard
            }
            .frame(height: 300)
            signals
            log.frame(height: 150)
        }
        .padding(16)
        .background(Color(red: 0.016, green: 0.027, blue: 0.035))
    }

    private var header: some View {
        HStack {
            Text("Canopy").font(.title2.bold())
            Text("Diagnostics").foregroundStyle(.secondary)
            if model.isSimulated { simulation }
            Spacer()
            tag(model.internet == true ? "INTERNET" : "NO INTERNET", model.internet == true ? .green : .orange)
            Menu("Mark") {
                ForEach(["CX-5", "CX-60", "MX-5", "Engine on", "Engine off", "Adapter unplugged", "Adapter plugged in", "Other app opened",
                         "Hotspot off", "Hotspot on", "Drive starts", "Drive ends"], id: \.self) { m in
                    Button(m) { model.mark(m) }
                }
            }
            if let url = model.logURL { ShareLink("Log", item: url) }
        }
        .buttonStyle(.bordered)
        .menuStyle(.button)
    }

    private var simulation: some View {
        Menu("Simulated car") {
            Picker("Car", selection: Bindable(model).simulatedKind) {
                ForEach(SimulatedCar.Kind.allCases, id: \.self) { Text(SimulatedCar($0).name).tag($0) }
            }
            Divider()
            Button(model.ignition ? "Ignition off" : "Ignition on") { model.setIgnition(!model.ignition) }
            Button("Adapter stops answering") { model.freezeAdapter() }
            Button("Unplug adapter for a moment") { model.unplugAdapter() }
        }
        .tint(.orange)
    }

    private var adapterCard: some View {
        // Redrawn on a timer: often enough for the eye, and ages keep growing when data stops.
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            let now = CanopyModel.now
            let fresh = model.isLive && model.hub.current(.rpm, at: now) != nil
            card(model.carName, model.adapterState, good: fresh) {
                // ViewThatFits shows the first version that has room: large in landscape, smaller in portrait.
                ViewThatFits(in: .horizontal) {
                    ForEach([64.0, 40, 28], id: \.self) { size in
                        HStack(alignment: .firstTextBaseline, spacing: size * 0.375) {
                            big(model.hub.reading(.speed, at: now)?.value, "km/h", size, fresh)
                            big(model.hub.reading(.rpm, at: now)?.value, "rpm", size, fresh)
                            big(model.hub.current(.gear, at: now), "gear", size, fresh)
                        }
                    }
                }
                Spacer()
                row("RPM and speed", "\(CanopyModel.f(model.rpmMeter.rate(at: now))) per second, longest gap \(CanopyModel.f(model.rpmMeter.longestGap(at: now))) s")
                row("All values", "\(CanopyModel.f(model.valueMeter.rate(at: now))) per second in \(CanopyModel.f(model.requestMeter.rate(at: now))) requests")
                HStack {
                    Button("Pair adapter") { model.pair() }
                    Button("List accessories") { model.listAccessories() }
                }
                .buttonStyle(.bordered).disabled(model.isSimulated)
            }
        }
    }

    private var signals: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let now = CanopyModel.now
            let hub = model.hub
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 8)], spacing: 8) {
                    ForEach(hub.known, id: \.self) { s in
                        if let r = hub.reading(s, at: now) { cell(s, r) }
                    }
                }
            }
        }
    }

    private func cell(_ s: Telemetry.Signal, _ r: TelemetryHub.Reading) -> some View {
        let color: Color = switch r.quality { case .live: .green; case .estimated: .yellow; case .stale: .gray }
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(s.rawValue).lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
                Text(s.pace == .once ? "once" : "\(CanopyModel.f(r.age)) s").monospacedDigit()
            }
            .font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(r.value.formatted(.number.precision(.significantDigits(1...4)).grouping(.never))).font(.title3.weight(.semibold)).monospacedDigit()
                Text(s.unit).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Circle().fill(color).frame(width: 8, height: 8)
            }
        }
        .padding(8)
        .background(.white.opacity(0.05), in: .rect(cornerRadius: 8))
        .opacity(r.quality == .stale ? 0.4 : 1)
    }

    private var positionCard: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let now = CanopyModel.now
            let age = model.fixMeter.age(at: now)
            let fresh = model.phoneConnected && (age ?? 99) < 3
            card("POSITION, from the iPhone", model.phoneState, good: fresh) {
                map
                row("Last position", age.map { "\(CanopyModel.f($0)) s ago" })
                row("Updates, longest gap", "\(CanopyModel.f(model.fixMeter.rate(at: now))) per second, \(CanopyModel.f(model.fixMeter.longestGap(at: now))) s")
                row("Accuracy, GPS speed", model.fix.map { "\(Int($0.accuracy)) m, \($0.speed.map { "\(Int(($0 * 3.6).rounded())) km/h" } ?? "no speed")" })
                row("This iPad", model.address)
            }
        }
    }

    @ViewBuilder private var map: some View {
        if let fix = model.fix {
            let here = CLLocationCoordinate2D(latitude: fix.latitude, longitude: fix.longitude)
            Map(position: .constant(.region(MKCoordinateRegion(center: here, latitudinalMeters: 1500, longitudinalMeters: 1500)))) {
                Marker("", systemImage: "car.fill", coordinate: here)
            }
            .clipShape(.rect(cornerRadius: 8))
        } else {
            Text("Open Canopy Link on the iPhone.\nIf it doesn't connect, type this iPad's address there.")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var log: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(model.lines.reversed()) { Text($0.text).font(.system(size: 13, design: .monospaced)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
        .background(.white.opacity(0.05), in: .rect(cornerRadius: 12))
    }

    private func card(_ title: String, _ state: String, good: Bool, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.caption.bold()).foregroundStyle(.secondary)
                Spacer()
                Circle().fill(good ? .green : .orange).frame(width: 10, height: 10)
                Text(state).font(.subheadline).lineLimit(1)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.white.opacity(0.05), in: .rect(cornerRadius: 12))
    }

    private func big(_ value: Double?, _ unit: String, _ size: Double, _ fresh: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value.map { "\(Int($0))" } ?? "–").font(.system(size: size, weight: .semibold)).monospacedDigit()
            Text(unit).foregroundStyle(.secondary)
        }
        .opacity(fresh ? 1 : 0.35)
        .lineLimit(1)
    }

    private func row(_ name: String, _ value: String?) -> some View {
        HStack { Text(name).foregroundStyle(.secondary); Spacer(); Text(value ?? "–").monospacedDigit() }.font(.subheadline)
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text).font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 4)
            .background(color.opacity(0.25), in: .capsule).foregroundStyle(color)
    }
}
