import Foundation
import Geo
import Telemetry

/// Trips as files for other programs.
public enum TripExport {
    /// Metres hidden at both ends, so that a shared file doesn't show where someone lives or works.
    public static let hidden = 500.0

    /// Leaves out everything within `metres` of the first and the last position, at any time of the trip.
    public static func withoutEnds(_ p: [TripPosition], metres: Double = hidden) -> [TripPosition] {
        guard let a = p.first?.place, let b = p.last?.place, metres > 0 else { return p }
        return p.filter { $0.place.distance(to: a) > metres && $0.place.distance(to: b) > metres }
    }

    private static func number(_ x: Double, _ digits: Int) -> String { x.formatted(.number.precision(.fractionLength(0...digits)).grouping(.never).locale(Locale(identifier: "en_US_POSIX"))) }
    private static func iso(_ t: Double) -> String { Date(timeIntervalSince1970: t).formatted(.iso8601) }

    public static func gpx(_ positions: [TripPosition], name: String, hideEnds: Bool = true) -> String {
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"Canopy\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n<trk><name>"
        s += name.replacing("&", with: "&amp;").replacing("<", with: "&lt;") + "</name><trkseg>\n"
        for p in hideEnds ? withoutEnds(positions) : positions {
            s += "<trkpt lat=\"\(number(p.place.latitude, 6))\" lon=\"\(number(p.place.longitude, 6))\">"
            if let a = p.altitude { s += "<ele>\(number(a, 1))</ele>" }
            s += "<time>\(iso(p.time))</time></trkpt>\n"
        }
        return s + "</trkseg></trk></gpx>\n"
    }

    /// One row per second, one column per signal. Holds no position; `includePositions` adds them, ends hidden.
    public static func csv(_ samples: [Signal: [TelemetryHub.Point]], positions: [TripPosition] = [], includePositions: Bool = false, hideEnds: Bool = true) -> String {
        let signals = Signal.allCases.filter { samples[$0] != nil }
        var rows: [Int: [Signal: Double]] = [:]
        for s in signals { for p in samples[s]! { rows[Int(p.time), default: [:]][s] = p.value } }
        var places: [Int: TripPosition] = [:]
        if includePositions { for p in hideEnds ? withoutEnds(positions) : positions { places[Int(p.time)] = p } }
        var out = "time" + (includePositions ? ",latitude,longitude" : "") + signals.map { ",\($0.rawValue)" }.joined() + "\n"
        var latest: [Signal: Double] = [:]
        for t in Set(rows.keys).union(places.keys).sorted() {
            latest.merge(rows[t] ?? [:]) { $1 }
            out += iso(Double(t))
            if includePositions { out += places[t].map { ",\(number($0.place.latitude, 6)),\(number($0.place.longitude, 6))" } ?? ",," }
            for s in signals { out += "," + (latest[s].map { number($0, 3) } ?? "") }
            out += "\n"
        }
        return out
    }

    /// Reads `csv` back: seconds with their values.
    public static func ticks(csv: String) -> [Tick] {
        let lines = csv.split(whereSeparator: \.isNewline)
        guard let head = lines.first?.split(separator: ",", omittingEmptySubsequences: false).map(String.init) else { return [] }
        return lines.dropFirst().compactMap { line in
            let cells = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard let first = cells.first, let time = Double(first) ?? (try? Date(first, strategy: .iso8601))?.timeIntervalSince1970 else { return nil }
            var v: [Signal: Double] = [:]
            for (name, cell) in zip(head, cells) { if let s = Signal(rawValue: name), let x = Double(cell) { v[s] = x } }
            return Tick(time: time, values: v)
        }
    }
}
