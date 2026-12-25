import Foundation
import Intelligence
import Telemetry
import Trips

// Runs the alert rules over a drive exported as CSV, exactly as the app would.
//   swift run canopy-replay drive.csv [--profile mazda-cx5-2026] [--fault coolant:12:1800] [--learn a.csv b.csv …]
// --fault adds a slowly growing error (here 12 °C over 1800 s) to one signal, to see whether it is noticed.
// --learn takes earlier drives of the same car, which "not like your car" compares with. It must come last.

let args = CommandLine.arguments
guard args.count > 1, let text = try? String(contentsOfFile: args[1], encoding: .utf8) else {
    print("usage: canopy-replay drive.csv [--fault signal:amount:seconds] [--learn a.csv b.csv …] [--profile \(CarProfile.bundled.map(\.id).joined(separator: "|"))]")
    exit(2)
}
let wanted = args.firstIndex(of: "--profile").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
let profile = CarProfile.bundled.first { $0.id == wanted } ?? .unknown
var ticks = TripExport.ticks(csv: text)
if let i = args.firstIndex(of: "--fault"), args.indices.contains(i + 1) {
    let f = args[i + 1].split(separator: ":").map(String.init)
    guard f.count == 3, let signal = Signal(rawValue: f[0]), let amount = Double(f[1]), let over = Double(f[2]), over > 0 else { print("fault: signal:amount:seconds"); exit(2) }
    let start = ticks.first?.time ?? 0
    for k in ticks.indices { let share = min(1, (ticks[k].time - start) / over); ticks[k].values[signal]? += amount * share }
}
var earlier: [String: [String: [Double]]] = [:]
if let i = args.firstIndex(of: "--learn") {
    for path in args[(i + 1)...] {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { print("can't read \(path)"); exit(2) }
        var b = Baseline()
        for t in TripExport.ticks(csv: text) { _ = b.add(t.values) }
        for (s, by) in b.summary { for (c, v) in by { earlier[s, default: [:]][c, default: []].append(v) } }
    }
}
guard let first = ticks.first, let last = ticks.last else { print("no rows"); exit(1) }

var engine = AlertEngine(), rest = RestTimer(), baseline = Baseline(earlier: earlier)
var counts: [AlertLevel: Int] = [:]
for t in ticks {
    rest.update(moving: (t.values[.speed] ?? 0) > 1, at: t.time)
    var s = Situation(now: t.time, values: t.values, profile: profile)
    s.drivingFor = rest.driving
    s.anomalies = baseline.add(t.values)
    for case .raised(let a) in engine.update(s) {
        counts[a.level, default: 0] += 1
        print("\(Int(t.time - first.time)) s  \(a.level)  \(AlertText(a, .english, now: t.time).spoken)")
    }
}
print("\(Int(last.time - first.time)) s: \(counts[.warning] ?? 0) warnings, \(counts[.caution] ?? 0) cautions, \(counts[.advisory] ?? 0) advisories")

// The fuel model on the same drive, before it has learned anything.
var trip = (distance: 0.0, time: 0.0, fuel: 0.0, climb: 0.0, descent: 0.0, warm: 0.0)
var height: Double?
for (a, b) in zip(ticks, ticks.dropFirst()) where b.time - a.time < 5 {
    let dt = b.time - a.time
    guard let v = b.values[.speed], (b.values[.rpm] ?? 0) > 0 || v > 0 else { continue }
    trip.distance += v / 3.6 * dt
    trip.time += dt
    trip.fuel += (b.values[.fuelRate] ?? 0) / 3600 * dt
    // About 85 m per kPa, the finest step the car gives.
    if let p = b.values[.barometer] { let h = -p * 85; if let height { if h > height { trip.climb += h - height } else { trip.descent += height - h } }; height = h }
}
if trip.fuel > 0 {
    let p = FuelPredictor(profile)
    let s = FuelPredictor.Stretch(distance: trip.distance, time: trip.time, climb: trip.climb, descent: trip.descent, temperature: 12)
    print(String(format: "%.1f km at %.0f km/h, climb %.0f m: used %.2f L (%.1f L/100 km), model without learning %.2f L", trip.distance / 1000, trip.distance / max(1, trip.time) * 3.6,
                 trip.climb, trip.fuel, trip.fuel / trip.distance * 1e5, p.litres(s)))
}
