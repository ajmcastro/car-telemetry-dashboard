import CryptoKit
import Foundation
import Geo
import Telemetry

/// Everything the app remembers, in one SQLite file. Trips are written as they happen, once per second.
///
/// Swift note: an `actor` lets one caller in at a time, which is what a database connection needs.
public actor TripStore {
    private let db: Database
    private var signalIDs: [Signal: Int64] = [:]

    public init(url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        db = try Database(url.path)
        for sql in [
            "CREATE TABLE IF NOT EXISTS setting (name TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID",
            "CREATE TABLE IF NOT EXISTS vehicle (id TEXT PRIMARY KEY, profile TEXT, name TEXT, seen REAL) WITHOUT ROWID",
            "CREATE TABLE IF NOT EXISTS signal (id INTEGER PRIMARY KEY, name TEXT UNIQUE)",
            """
            CREATE TABLE IF NOT EXISTS trip (id INTEGER PRIMARY KEY, vehicle TEXT, start REAL, last REAL, ended INTEGER, distance REAL, fuel REAL,
              moving REAL, maxSpeed REAL, climb REAL, fuelKnown INTEGER, version INTEGER DEFAULT 1)
            """,
            "CREATE TABLE IF NOT EXISTS sample (trip INTEGER REFERENCES trip(id) ON DELETE CASCADE, signal INTEGER, time REAL, value REAL)",
            "CREATE INDEX IF NOT EXISTS sampleByTrip ON sample (trip, signal, time)",
            "CREATE TABLE IF NOT EXISTS position (trip INTEGER REFERENCES trip(id) ON DELETE CASCADE, time REAL, latitude REAL, longitude REAL, altitude REAL, speed REAL, accuracy REAL, estimated INTEGER)",
            "CREATE INDEX IF NOT EXISTS positionByTrip ON position (trip, time)",
            "CREATE TABLE IF NOT EXISTS alert (trip INTEGER REFERENCES trip(id) ON DELETE CASCADE, rule TEXT, level INTEGER, start REAL, facts TEXT)",
            "CREATE TABLE IF NOT EXISTS forecast (trip INTEGER REFERENCES trip(id) ON DELETE CASCADE, made REAL, due REAL, latitude REAL, longitude REAL, kind TEXT, text TEXT)",
            "CREATE TABLE IF NOT EXISTS baseline (vehicle TEXT, signal TEXT, condition TEXT, trip INTEGER REFERENCES trip(id) ON DELETE CASCADE, value REAL, PRIMARY KEY (vehicle, signal, condition, trip)) WITHOUT ROWID",
        ] { try db.run(sql) }
        for row in try db.run("SELECT id, name FROM signal") { if let i = row[0].int, let s = row[1].string.flatMap(Signal.init) { signalIDs[s] = i } }
    }

    // MARK: Vehicles

    /// A name for one car that can't be turned back into its VIN: the hash is mixed with a random number that never
    /// leaves this iPad.
    public func vehicleID(vin: String?, profile: String) throws -> String {
        let salt: String
        if let s = try db.run("SELECT value FROM setting WHERE name = 'salt'").first?[0].string { salt = s }
        else { salt = UUID().uuidString; try db.run("INSERT INTO setting VALUES ('salt', ?)", [.text(salt)]) }
        let digest = SHA256.hash(data: Data((salt + (vin ?? profile)).utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    public func remember(vehicle: String, profile: String, name: String, at time: Double) throws {
        try db.run("INSERT OR REPLACE INTO vehicle VALUES (?, ?, ?, ?)", [.text(vehicle), .text(profile), .text(name), .real(time)])
    }

    // MARK: Writing

    func begin(vehicle: String, at time: Double) throws -> Trip {
        try db.run("INSERT INTO trip (vehicle, start, last, ended, distance, fuel, moving, maxSpeed, climb, fuelKnown) VALUES (?, ?, ?, 0, 0, 0, 0, 0, 0, 0)",
                   [.text(vehicle), .real(time), .real(time)])
        return Trip(id: db.lastID, vehicle: vehicle, start: time, last: time)
    }

    /// One second of a trip, and its totals so far, in one step: a crash loses at most the second in progress.
    func write(_ t: Tick, changed: [Signal: Double], trip: Trip) throws {
        try db.transaction {
            for (s, v) in changed {
                try db.run("INSERT INTO sample VALUES (?, ?, ?, ?)", [.int(trip.id), .int(try id(of: s)), .real(t.time), .real(v)])
            }
            if let p = t.position {
                try db.run("INSERT INTO position VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                           [.int(trip.id), .real(p.time), .real(p.place.latitude), .real(p.place.longitude), .init(p.altitude), .init(p.speed), .real(p.accuracy), .int(p.estimated ? 1 : 0)])
            }
            try save(trip)
        }
    }

    func save(_ t: Trip) throws {
        try db.run("UPDATE trip SET vehicle = ?, last = ?, ended = ?, distance = ?, fuel = ?, moving = ?, maxSpeed = ?, climb = ?, fuelKnown = ? WHERE id = ?",
                   [.text(t.vehicle), .real(t.last), .int(t.ended ? 1 : 0), .real(t.distance), .real(t.fuel), .real(t.moving), .real(t.maxSpeed), .real(t.climb),
                    .int(t.fuelKnown ? 1 : 0), .int(t.id)])
    }

    private func id(of s: Signal) throws -> Int64 {
        if let i = signalIDs[s] { return i }
        try db.run("INSERT INTO signal (name) VALUES (?)", [.text(s.rawValue)])
        signalIDs[s] = db.lastID
        return db.lastID
    }

    public func addAlert(trip: Int64, rule: String, level: Int, at time: Double, facts: String) throws {
        try db.run("INSERT INTO alert VALUES (?, ?, ?, ?, ?)", [.int(trip), .text(rule), .int(Int64(level)), .real(time), .text(facts)])
    }

    /// Keeps what was announced, so that it can be compared with what was met.
    public func addForecast(trip: Int64, made: Double, due: Double, place: Coordinate, kind: String, text: String) throws {
        try db.run("INSERT INTO forecast VALUES (?, ?, ?, ?, ?, ?, ?)", [.int(trip), .real(made), .real(due), .real(place.latitude), .real(place.longitude), .text(kind), .text(text)])
    }

    public func delete(trip: Int64) throws { try db.run("DELETE FROM trip WHERE id = ?", [.int(trip)]) }

    /// Trips of a few metres, such as moving the car out of a garage, only fill the list.
    public func dropTiny() throws { try db.run("DELETE FROM trip WHERE ended = 1 AND distance < 200") }

    // MARK: Reading

    private static let columns = "trip.id, trip.vehicle, start, last, ended, distance, fuel, moving, maxSpeed, climb, fuelKnown, vehicle.name"
    private static func trip(_ r: [Database.Value]) -> Trip {
        Trip(id: r[0].int ?? 0, vehicle: r[1].string ?? "", carName: r[11].string ?? "", start: r[2].double ?? 0, last: r[3].double ?? 0, ended: r[4].int == 1,
             distance: r[5].double ?? 0, fuel: r[6].double ?? 0, moving: r[7].double ?? 0, maxSpeed: r[8].double ?? 0, climb: r[9].double ?? 0, fuelKnown: r[10].int == 1)
    }

    /// Newest first.
    public func trips(vehicle: String? = nil) throws -> [Trip] {
        let filter = vehicle == nil ? "" : "WHERE trip.vehicle = ? "
        return try db.run("SELECT \(Self.columns) FROM trip LEFT JOIN vehicle ON vehicle.id = trip.vehicle \(filter)ORDER BY start DESC", vehicle.map { [.text($0)] } ?? []).map(Self.trip)
    }

    func unfinished() throws -> Trip? {
        try db.run("SELECT \(Self.columns) FROM trip LEFT JOIN vehicle ON vehicle.id = trip.vehicle WHERE ended = 0 ORDER BY start DESC LIMIT 1").first.map(Self.trip)
    }

    public func samples(trip: Int64, _ signals: [Signal]? = nil) throws -> [Signal: [TelemetryHub.Point]] {
        var out: [Signal: [TelemetryHub.Point]] = [:]
        for (s, i) in signalIDs where signals?.contains(s) ?? true {
            let rows = try db.run("SELECT time, value FROM sample WHERE trip = ? AND signal = ? ORDER BY time", [.int(trip), .int(i)])
            if !rows.isEmpty { out[s] = rows.map { .init(time: $0[0].double ?? 0, value: $0[1].double ?? 0) } }
        }
        return out
    }

    public func positions(trip: Int64) throws -> [TripPosition] {
        try db.run("SELECT time, latitude, longitude, altitude, speed, accuracy, estimated FROM position WHERE trip = ? ORDER BY time", [.int(trip)]).map {
            TripPosition(time: $0[0].double ?? 0, place: Coordinate($0[1].double ?? 0, $0[2].double ?? 0), altitude: $0[3].double, speed: $0[4].double,
                         accuracy: $0[5].double ?? 0, estimated: $0[6].int == 1)
        }
    }

    /// Where a trip began and ended, to recognise the same way.
    public func ends(trip: Int64) throws -> (Coordinate, Coordinate)? {
        func one(_ order: String) throws -> Coordinate? {
            try db.run("SELECT latitude, longitude FROM position WHERE trip = ? ORDER BY time \(order) LIMIT 1", [.int(trip)]).first.map { Coordinate($0[0].double ?? 0, $0[1].double ?? 0) }
        }
        guard let a = try one("ASC"), let b = try one("DESC") else { return nil }
        return (a, b)
    }

    /// Other trips that began and ended within a kilometre of this one, with about the same length.
    public func sameWay(as trip: Trip) throws -> Set<Int64> {
        guard let (a, b) = try ends(trip: trip.id) else { return [] }
        return Set(try trips(vehicle: trip.vehicle).filter { t in
            guard t.id != trip.id, abs(t.distance - trip.distance) < 0.15 * trip.distance, let (c, d) = try ends(trip: t.id) else { return false }
            return a.distance(to: c) < 1000 && b.distance(to: d) < 1000
        }.map(\.id))
    }

    public struct StoredAlert: Sendable, Equatable { public let rule: String; public let level: Int; public let time: Double; public let facts: String }
    public func alerts(trip: Int64) throws -> [StoredAlert] {
        try db.run("SELECT rule, level, start, facts FROM alert WHERE trip = ? ORDER BY start", [.int(trip)]).map {
            StoredAlert(rule: $0[0].string ?? "", level: Int($0[1].int ?? 0), time: $0[2].double ?? 0, facts: $0[3].string ?? "")
        }
    }

    // MARK: Baselines

    public func saveBaseline(vehicle: String, trip: Int64, _ values: [String: [String: Double]]) throws {
        try db.transaction {
            for (signal, byCondition) in values { for (condition, v) in byCondition {
                try db.run("INSERT OR REPLACE INTO baseline VALUES (?, ?, ?, ?, ?)", [.text(vehicle), .text(signal), .text(condition), .int(trip), .real(v)])
            } }
        }
    }

    /// One typical value per earlier trip, by signal and condition.
    public func baselines(vehicle: String) throws -> [String: [String: [Double]]] {
        var out: [String: [String: [Double]]] = [:]
        for r in try db.run("SELECT signal, condition, value FROM baseline WHERE vehicle = ? ORDER BY trip", [.text(vehicle)]) {
            out[r[0].string ?? "", default: [:]][r[1].string ?? "", default: []].append(r[2].double ?? 0)
        }
        return out
    }
}
