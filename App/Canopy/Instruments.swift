import Intelligence
import SwiftUI
import Telemetry

/// How often instruments are drawn. A hot iPad gets slower needles before it gets a dark screen.
enum Frames {
    static var interval: Double {
        switch ProcessInfo.processInfo.thermalState { case .nominal: 1 / 120; case .fair: 1 / 60; default: 1 / 30 }
    }
}

/// Needles need a memory from one frame to the next, which a view that is rebuilt each time doesn't have.
@MainActor final class NeedleBox {
    private var needles: [Signal: Needle] = [:]
    func move(_ s: Signal, to v: Double?, at t: Double) -> Double? { needles[s, default: Needle()].move(to: v, at: t) }
}

/// The main instrument: engine speed around the outside, road speed in the middle, power along the bottom.
struct FlightDial: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    @State private var box = NeedleBox()

    private static let from = 140.0, sweep = 260.0

    var body: some View {
        // A page behind settings needs no needles.
        TimelineView(.animation(minimumInterval: Frames.interval, paused: cockpit.showsSettings)) { _ in
            let hub = cockpit.hub, now = cockpit.hubNow, clock = CanopyModel.now
            let rpm = box.move(.rpm, to: hub.current(.rpm, at: now), at: clock)
            let power = box.move(.power, to: hub.current(.power, at: now), at: clock)
            let speed = hub.reading(.speed, at: now)
            GeometryReader { g in
                let side = min(g.size.width, g.size.height * 1.12)
                ZStack {
                    Canvas { c, size in dial(&c, size, side, rpm: rpm, power: power) }
                    centre(side, speed: speed, gear: hub.current(.gear, at: now), rpm: hub.current(.rpm, at: now), power: hub.current(.power, at: now), now: now)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cockpit.t("Speed and engine", "Velocidade e motor"))
        .accessibilityValue(spoken)
    }

    private var spoken: String {
        let h = cockpit.hub, n = cockpit.hubNow
        guard let v = h.current(.speed, at: n) else { return cockpit.t("No data", "Sem dados") }
        return "\(cockpit.language.number(cockpit.settings.speed(v))) \(cockpit.settings.speedUnit), \(Int(h.current(.rpm, at: n) ?? 0)) rpm"
    }

    @ViewBuilder private func centre(_ side: CGFloat, speed: TelemetryHub.Reading?, gear: Double?, rpm: Double?, power: Double?, now: Double) -> some View {
        let live = speed.map { $0.quality != .stale } ?? false
        VStack(spacing: 0) {
            Text(speed.map { cockpit.language.number(cockpit.settings.speed($0.value)) } ?? "–")
                .font(.figure(side * 0.29, .bold)).foregroundStyle(live ? theme.text : theme.quiet.opacity(0.6)).lineLimit(1).minimumScaleFactor(0.5)
            // The age of an old value stands where the unit was, so that it can't be overlooked.
            if let speed, !live { Text(cockpit.t("\(Int(speed.age)) s old", "há \(Int(speed.age)) s")).font(.figure(side * 0.05)).foregroundStyle(theme.caution) }
            else { Text(cockpit.settings.speedUnit).font(.figure(side * 0.05, .medium)).foregroundStyle(theme.quiet) }
            HStack(alignment: .bottom, spacing: side * 0.02) {
                small(rpm.map { "\(Int(($0 / 10).rounded() * 10))" } ?? "–", "rpm", side)
                if cockpit.available.contains(.gear) {
                    Text(gear.map { $0 < 1 ? "N" : "\(Int($0))" } ?? "·").font(.figure(side * 0.13, .bold)).foregroundStyle(theme.accent)
                        .frame(width: side * 0.15).padding(.bottom, -side * 0.01)
                }
                if cockpit.available.contains(.power) { small(power.map { "\(Int($0.rounded()))" } ?? "–", "kW", side) }
            }
            .padding(.top, side * 0.03)
        }
        .frame(width: side * 0.66)
        .offset(y: side * 0.035)
    }

    private func small(_ n: String, _ unit: String, _ side: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(n).font(.figure(side * 0.062)).foregroundStyle(theme.text)
            Text(unit).font(.system(size: max(14, side * 0.032), weight: .medium)).foregroundStyle(theme.quiet)
        }
        .frame(width: side * 0.17)
    }

    private func dial(_ c: inout GraphicsContext, _ size: CGSize, _ side: CGFloat, rpm: Double?, power: Double?) {
        let p = cockpit.profile, top = p.maxRpm ?? 7000
        let mid = CGPoint(x: size.width / 2, y: size.height / 2 + side * 0.035), r = side * 0.44, w = side * 0.036 * theme.stroke
        func angle(_ v: Double) -> Angle { .degrees(Self.from + Self.sweep * min(1, max(0, v / top))) }
        func arc(_ a: Double, _ b: Double, _ radius: CGFloat) -> Path { Path { $0.addArc(center: mid, radius: radius, startAngle: angle(a), endAngle: angle(b), clockwise: false) } }

        c.stroke(arc(0, top, r), with: .color(theme.line), style: .init(lineWidth: w))
        if let red = p.redline {
            if let caution = p.cautionRpm, caution < red { c.stroke(arc(caution, red, r), with: .color(theme.warning.opacity(0.45)), style: .init(lineWidth: w, dash: [4, 4])) }
            c.stroke(arc(red, top, r), with: .color(theme.warning.opacity(0.8)), style: .init(lineWidth: w))
        }
        if let rpm, rpm > 0 {
            let hot = p.redline.map { rpm >= $0 } ?? false
            c.stroke(arc(0, rpm, r), with: .color(hot ? theme.warning : theme.accent), style: .init(lineWidth: w))
            // The tip, where the eye looks.
            let a = angle(rpm).radians
            c.stroke(Path { $0.move(to: CGPoint(x: mid.x + cos(a) * (r - w * 1.5), y: mid.y + sin(a) * (r - w * 1.5))); $0.addLine(to: CGPoint(x: mid.x + cos(a) * (r + w * 0.9), y: mid.y + sin(a) * (r + w * 0.9))) },
                     with: .color(theme.text), style: .init(lineWidth: 5 * theme.stroke, lineCap: .round))
        }
        for k in 0...Int(top / 1000) {
            let a = angle(Double(k) * 1000).radians, red = p.redline.map { Double(k) * 1000 >= $0 } ?? false
            c.stroke(Path { $0.move(to: CGPoint(x: mid.x + cos(a) * (r + w * 0.75), y: mid.y + sin(a) * (r + w * 0.75))); $0.addLine(to: CGPoint(x: mid.x + cos(a) * (r + w * 1.2), y: mid.y + sin(a) * (r + w * 1.2))) },
                     with: .color(theme.quiet), lineWidth: 2 * theme.stroke)
            // The zero would touch the number beside it, and says nothing.
            if k > 0 { c.draw(Text("\(k)").font(.figure(side * 0.042)).foregroundStyle(red ? theme.warning : theme.quiet), at: CGPoint(x: mid.x + cos(a) * (r - w * 1.75), y: mid.y + sin(a) * (r - w * 1.75))) }
        }
        // Power: from the middle to the right it drives, to the left the engine brakes.
        guard cockpit.available.contains(.power) else { return }
        let y = mid.y + r * 0.86, half = side * 0.2, full = 150.0
        let track = CGRect(x: mid.x - half, y: y, width: half * 2, height: 7 * theme.stroke)
        c.fill(Path(roundedRect: track, cornerRadius: 3), with: .color(theme.line))
        if let power { c.fill(Path(roundedRect: CGRect(x: track.minX, y: y, width: half * 2 * min(1, max(0, power / full)), height: track.height), cornerRadius: 3), with: .color(theme.accent)) }
    }
}

/// Where a value should be. Outside `normal` it turns amber, beyond `limit` red.
struct Scale {
    var range: ClosedRange<Double>
    var normal: ClosedRange<Double>?
    var limit: Double?

    @MainActor static func of(_ s: Signal, _ p: CarProfile) -> Scale {
        let diesel = p.fuel == .diesel
        switch s {
        case .coolant: return .init(range: 0...130, normal: 70...(p.coolantLimit ?? 110), limit: (p.coolantLimit ?? 110) + 8)
        case .oil: return .init(range: 0...150, normal: 70...(p.oilLimit ?? 130), limit: (p.oilLimit ?? 130) + 12)
        case .intakeAir: return .init(range: -20...80, normal: -20...65)
        case .chargeAir: return .init(range: -20...160, normal: -20...130)
        case .catalyst, .exhaust: return .init(range: 0...1000, normal: 0...900)
        case .voltage: return .init(range: 10...16, normal: 12...15.5)
        case .hybridCharge, .load, .pedal, .throttle, .turboVanes, .regenerationTrigger: return .init(range: 0...100)
        case .tank: return .init(range: 0...100, normal: 11...100)
        case .adBlueLevel: return .init(range: 0...100, normal: 18...100)
        case .adBlueQuality: return .init(range: 0...64)
        case .adBlueTemperature: return .init(range: -20...80)
        case .hybridCurrent: return .init(range: -150...150)
        case .hybridVoltage: return .init(range: 0...60)
        case .filterPressure: return .init(range: 0...30)
        case .airFlow: return .init(range: 0...(diesel ? 250 : 150))
        case .intakePressure: return .init(range: 0...300)
        case .boost: return .init(range: -100...(diesel ? 200 : 100))
        case .railPressure: return .init(range: 0...(diesel ? 250_000 : 30_000))
        case .torque: return .init(range: 0...(diesel ? 550 : 300))
        case .power: return .init(range: 0...150)
        case .fuelRate: return .init(range: 0...30)
        case .consumption: return .init(range: 0...20)
        case .lambda: return .init(range: 0...2)
        case .shortTrim, .longTrim: return .init(range: -25...25, normal: -12...12)
        case .ignitionAdvance: return .init(range: -20...50)
        case .outside: return .init(range: -20...50)
        case .gradient: return .init(range: -15...15)
        default: return .init(range: 0...100)
        }
    }
}

/// Name, bar with the normal range marked, number.
struct RangeBar: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    let signal: Signal
    var large = false

    var body: some View {
        let reading = cockpit.hub.reading(signal, at: cockpit.hubNow), scale = Scale.of(signal, cockpit.profile)
        let v = reading?.value, stale = reading.map { $0.quality == .stale } ?? true
        // Cold is normal after the start, so only the upper end counts for temperatures.
        let low = [.coolant, .oil].contains(signal) ? false : scale.normal.map { (v ?? $0.lowerBound) < $0.lowerBound } ?? false
        let off = v != nil && (low || (scale.normal.map { v! > $0.upperBound } ?? false)), bad = v.flatMap { x in scale.limit.map { x >= $0 } } ?? false
        let colour = stale ? theme.quiet.opacity(0.5) : bad ? theme.warning : off ? theme.caution : theme.accent
        let shown = v.map { cockpit.settings.show(signal, $0) }
        VStack(alignment: .leading, spacing: large ? 6 : 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(signal.name(cockpit.language)).font(large ? .system(size: 18, weight: .medium) : .label).foregroundStyle(theme.quiet).lineLimit(1).minimumScaleFactor(0.75)
                if off || bad { Image(systemName: bad ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill").font(.label).foregroundStyle(colour) }
                Spacer(minLength: 6)
                Text(shown?.number ?? "–").font(.figure(large ? 32 : 24)).foregroundStyle(stale ? theme.quiet : bad ? theme.warning : off ? theme.caution : theme.text)
                Text(shown?.unit ?? "").font(.label).foregroundStyle(theme.quiet)
            }
            Canvas { c, size in
                func x(_ q: Double) -> CGFloat { size.width * min(1, max(0, (q - scale.range.lowerBound) / (scale.range.upperBound - scale.range.lowerBound))) }
                c.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2), with: .color(theme.line))
                // The normal range, so that "in the middle" is seen without reading.
                if let n = scale.normal {
                    c.fill(Path(CGRect(x: x(n.lowerBound), y: 0, width: x(n.upperBound) - x(n.lowerBound), height: size.height)), with: .color(theme.quiet.opacity(theme.isDark ? 0.28 : 0.35)))
                }
                guard let v else { return }
                let zero = scale.range.lowerBound < 0 && ![.intakeAir, .chargeAir, .outside, .adBlueTemperature].contains(signal) ? x(0) : 0, at = x(v)
                c.fill(Path(CGRect(x: min(zero, at), y: size.height * 0.28, width: abs(at - zero), height: size.height * 0.44)), with: .color(colour))
                c.fill(Path(roundedRect: CGRect(x: min(size.width - 5, max(0, at - 2.5)), y: -2, width: 5, height: size.height + 4), cornerRadius: 2.5), with: .color(stale ? theme.quiet : theme.text))
            }
            .frame(height: (large ? 14 : 10) * theme.stroke)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(signal.name(cockpit.language))
        .accessibilityValue("\(shown?.number ?? "–") \(shown?.unit ?? "")")
    }
}

/// The last two minutes of a value.
struct TrendLine: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    let signal: Signal

    var body: some View {
        let now = cockpit.hubNow, points = cockpit.hub.history(signal, at: now), scale = Scale.of(signal, cockpit.profile)
        Canvas { c, size in
            guard points.count > 1 else { return }
            let values = points.map(\.value)
            // Zooms in, but never so far that noise looks like news.
            let span = (scale.range.upperBound - scale.range.lowerBound) * 0.15
            var (low, high) = (values.min()!, values.max()!)
            if high - low < span { let m = (low + high) / 2; low = m - span / 2; high = m + span / 2 }
            var line = Path()
            for (i, p) in points.enumerated() {
                let q = CGPoint(x: size.width * (1 - (now - p.time) / 120), y: size.height * (1 - (p.value - low) / (high - low)))
                if i == 0 { line.move(to: q) } else { line.addLine(to: q) }
            }
            c.stroke(line, with: .color(theme.accent), style: .init(lineWidth: 2.5 * theme.stroke, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// Acceleration as a dot: up is faster, down is braking, and it goes to the side the car turns to.
struct ForceMeter: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme

    var body: some View {
        let now = cockpit.hubNow, f = cockpit.hub.history(.acceleration, at: now).suffix(60), r = cockpit.hub.history(.cornering, at: now).suffix(60)
        Canvas { c, size in
            let mid = CGPoint(x: size.width / 2, y: size.height / 2), radius = min(size.width, size.height) / 2 - 4
            for g in [0.2, 0.4, 0.6] {
                let q = radius * g / 0.6
                c.stroke(Path(ellipseIn: CGRect(x: mid.x - q, y: mid.y - q, width: 2 * q, height: 2 * q)), with: .color(theme.line), lineWidth: 1.5 * theme.stroke)
            }
            c.stroke(Path { $0.move(to: CGPoint(x: mid.x - radius, y: mid.y)); $0.addLine(to: CGPoint(x: mid.x + radius, y: mid.y)); $0.move(to: CGPoint(x: mid.x, y: mid.y - radius)); $0.addLine(to: CGPoint(x: mid.x, y: mid.y + radius)) }, with: .color(theme.line), lineWidth: 1)
            for (i, (a, b)) in zip(f, r).enumerated() {
                let q = CGPoint(x: mid.x + radius * max(-1, min(1, b.value / 0.6)), y: mid.y - radius * max(-1, min(1, a.value / 0.6)))
                let last = i == f.count - 1, s: CGFloat = last ? 16 : 4
                c.fill(Path(ellipseIn: CGRect(x: q.x - s / 2, y: q.y - s / 2, width: s, height: s)), with: .color(last ? theme.accent : theme.quiet.opacity(0.35)))
            }
        }
        .accessibilityHidden(true)
    }
}
