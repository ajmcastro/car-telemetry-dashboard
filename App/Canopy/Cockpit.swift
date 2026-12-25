import CoreLocation
import Geo
import Intelligence
import OBDKit
import Observation
import PositionLink
import RouteWeather
import Telemetry
import Trips
import UIKit

enum Page: String, CaseIterable { case fly, eng, sys, fuel, nav, log }

struct TrackPoint: Equatable { var place: Coordinate; var speed: Double?; var consumption: Double?; var altitude: Double?; var estimated: Bool }

/// Joins the parts once per second: car, position, trip, weather, fuel and alerts. The pages only read from here.
@MainActor @Observable
final class Cockpit {
    let links: CanopyModel
    let settings = Settings()
    let route = RouteModel()
    @ObservationIgnored let voice = Voice()
    @ObservationIgnored private let motion = Motion()

    // What is shown
    var page = Page.fly { didSet { if page != oldValue { updateFocus() } } }
    var companion: Panel = .map
    var showsSettings = false
    /// Signals this car really delivers. Changes seldom, so pages can lay themselves out by it.
    private(set) var available: Set<Signal> = []
    private(set) var profile = CarProfile.unknown

    // Position
    private(set) var position: TripPosition?
    private(set) var course = 0.0
    private(set) var track: [TrackPoint] = []

    // Trip
    private(set) var trip: Trip?
    private(set) var trips: [Trip] = []
    private(set) var store: TripStore?
    private(set) var recordingFailed = false
    private(set) var debrief: [String] = []
    private(set) var briefing: [String] = []

    // Weather
    private(set) var forecast: RouteForecast?
    private(set) var warnings: [OfficialWarning] = []
    private(set) var weatherFailed = false

    // Alerts and state
    private(set) var alerts: [Alert] = []
    private(set) var phase = DrivingPhase.parked
    private(set) var codes: [TroubleCode]?
    private(set) var drivingFor = 0.0
    private(set) var isMoving = false
    var unlocked = false
    /// Settings, lists and typing are out of reach while driving, unless a passenger unlocks them.
    var isLocked: Bool { isMoving && !unlocked }

    // Fuel
    private(set) var tankLitres: Double?
    private(set) var fuelOnArrival: Double?
    private(set) var range: Double?
    private(set) var usualConsumption: Double?
    private(set) var predictor: FuelPredictor?
    private(set) var learning = true

    // Replay
    private(set) var replay: Replay?

    @ObservationIgnored private var engine = AlertEngine()
    @ObservationIgnored private var phases = PhaseDetector()
    @ObservationIgnored private var rest = RestTimer()
    @ObservationIgnored private var baseline = Baseline()
    @ObservationIgnored private var gauge = TankGauge()
    @ObservationIgnored private var recorder: TripRecorder?
    @ObservationIgnored private var vehicle = "unknown"
    @ObservationIgnored private var lastFix: PositionFix?
    @ObservationIgnored private var lastFixAt: Double?
    @ObservationIgnored private var heightTrail: [(metres: Double, altitude: Double)] = []
    @ObservationIgnored private var driven = 0.0
    @ObservationIgnored private var weatherHours: (points: [Double], hours: [[HourForecast]], path: RoutePath?, place: Coordinate, made: Double)?
    @ObservationIgnored private var weatherAsked = -1e9
    @ObservationIgnored private var warningsAsked = -1e9
    @ObservationIgnored private var weatherBusy = false
    @ObservationIgnored private var runningAt: Double?
    @ObservationIgnored private var handPicked: Double?
    @ObservationIgnored private var stopSearch = -1e9
    @ObservationIgnored private var demoDrive = DemoDrive()
    @ObservationIgnored private var ownLocation: OwnLocation?
    @ObservationIgnored private let provider = OpenMeteo()
    @ObservationIgnored private let ipma = IPMA()
    @ObservationIgnored private var started = false
    @ObservationIgnored private var briefed = false

    var language: Language { settings.language }
    func t(_ en: String, _ pt: String) -> String { settings.language.pick(en, pt) }
    var now: Double { CanopyModel.now }

    /// What the instruments show: the car, or a replayed trip.
    var hub: TelemetryHub { replay?.hub ?? links.hub }
    var hubNow: Double {
        // Reading `beat` makes every view that asks for the time redraw each second. Without it a view redraws only
        // when a value arrives, so when the car goes silent its last values would stay on screen looking alive.
        _ = beat
        return replay?.time ?? now
    }
    private var beat = 0

    init(links: CanopyModel) { self.links = links }

    func start() {
        guard !started else { return }
        started = true
        links.onEvent = { [weak self] in self?.handle($0) }
        openStore()
        links.start()
        motion.start { [weak self] f, r in
            self?.links.put(.acceleration, f)
            self?.links.put(.cornering, r)
        }
        Task {
            var next = ContinuousClock.now
            while !Task.isCancelled {
                next += .seconds(1)
                try? await Task.sleep(until: next, clock: .continuous)
                // After the app was asleep, once is enough.
                if ContinuousClock.now - next > .seconds(2) { next = .now }
                await tick()
            }
        }
    }

    /// The simulated car has its own file, so that made-up drives never mix with real ones.
    private func openStore() {
        let url = URL.applicationSupportDirectory.appending(path: links.isSimulated ? "demo.sqlite" : "canopy.sqlite")
        do {
            let s = try TripStore(url: url)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var folder = url.deletingLastPathComponent()
            try? folder.setResourceValues(values)
            store = s
            let r = TripRecorder(store: s)
            recorder = r
            recordingFailed = false
            Task {
                let e = try? await r.resume(at: Date().timeIntervalSince1970)
                if case .resumed(let t) = e {
                    trip = t
                    let old = (try? await s.positions(trip: t.id)) ?? []
                    track = old.map { TrackPoint(place: $0.place, speed: $0.speed, consumption: nil, altitude: $0.altitude, estimated: $0.estimated) }
                    links.note("trip: continued after a restart")
                }
                try? await s.dropTiny()
                await reloadTrips()
            }
        } catch {
            recordingFailed = true
            links.note("storage: \(error)")
        }
    }

    func setDemo(_ on: Bool) {
        guard on != links.isSimulated else { return }
        stopReplay()
        let old = recorder
        Task { _ = try? await old?.finish() }
        links.setDemo(on)
        trip = nil; track = []; available = []; profile = .unknown; position = nil; vehicle = "unknown"
        lastFix = nil; lastFixAt = nil; forecast = nil; weatherHours = nil; weatherAsked = -1e9; codes = nil; runningAt = nil
        tankLitres = nil; fuelOnArrival = nil; range = nil; usualConsumption = nil; predictor = nil
        gauge = TankGauge(); engine = AlertEngine(); alerts = []; demoDrive = DemoDrive()
        route.clear()
        openStore()
    }

    // MARK: Once per second

    private func tick() async {
        beat += 1
        let clock = now, wall = Date().timeIntervalSince1970
        updatePosition(clock, wall)
        var values: [Signal: Double] = [:]
        for s in Signal.allCases { if let v = links.hub.current(s, at: clock) { values[s] = v } }
        let known = Set(links.hub.known)
        if known != available { available = known; updateFocus() }
        if links.hub.profile != profile { profile = links.hub.profile }

        let speed = values[.speed] ?? position?.speed ?? 0
        if speed > 5 { isMoving = true } else if speed < 1, isMoving { isMoving = false; unlocked = false }
        if speed > 5, !links.isSimulated { stopReplay() }
        if (values[.rpm] ?? 0) > 0 { runningAt = clock }

        // Recording
        let tick = Tick(time: wall, values: values, position: position)
        if let recorder, !recordingFailed {
            do {
                switch try await recorder.tick(tick) {
                case .started(let t): await tripStarted(t)
                case .ended(let t): await tripEnded(t)
                case .resumed, nil: break
                }
                trip = await recorder.current
            } catch {
                // Most likely no storage left. Driving goes on without recording.
                recordingFailed = true
                links.note("recording stopped: \(error)")
            }
        }
        if trip != nil, let p = position, track.last.map({ $0.place.distance(to: p.place) > 15 }) ?? true {
            track.append(TrackPoint(place: p.place, speed: speed, consumption: values[.consumption], altitude: p.altitude, estimated: p.estimated))
        }

        // State
        rest.update(moving: speed > 1, at: clock)
        if Int(rest.driving) / 60 != Int(drivingFor) / 60 || rest.driving == 0 { drivingFor = rest.driving }
        let newPhase = phases.update(values, toGo: route.toGo, at: clock)
        if newPhase != phase { phase = newPhase; links.note("phase: \(newPhase.rawValue)"); automaticPage() }
        updateFuel(values, clock)
        updateWeather(clock, wall)

        // Alerts
        var s = Situation(now: wall, values: values, profile: profile)
        let anomalies = baseline.add(values)
        if !links.isLive, let runningAt, clock - runningAt < 900, isMoving || clock - runningAt < 60 { s.carSilent = clock - runningAt }
        s.adapterStuck = links.isStuck
        if trip != nil, let lastFixAt { s.positionSilent = clock - lastFixAt }
        s.threats = forecast?.threats ?? []
        s.warnings = warnings
        s.fuelOnArrival = fuelOnArrival
        s.reserve = settings.reserve
        s.drivingFor = rest.driving
        s.anomalies = anomalies
        s.iPadHot = ProcessInfo.processInfo.thermalState.rawValue >= 2
        for e in engine.update(s) { announce(e, wall) }
        let active = engine.active
        if active != alerts { alerts = active }
    }

    private func announce(_ e: AlertEngine.Event, _ wall: Double) {
        switch e {
        case .raised(let a):
            let text = AlertText(a, language, now: wall, along: route.path == nil ? nil : route.along)
            links.note("alert: \(a.kind.rawValue) \(a.detail) level \(a.level.rawValue)")
            if settings.voice, a.level >= .caution { voice.say(text.spoken, language, urgent: a.level == .warning, tone: a.level) }
            guard let id = trip?.id, let store else { return }
            Task {
                try? await store.addAlert(trip: id, rule: a.kind.rawValue, level: a.level.rawValue, at: wall, facts: text.title)
                if let t = a.finding.threat, let place = route.path?.point(at: t.from) ?? position?.place {
                    try? await store.addForecast(trip: id, made: wall, due: t.start, place: place, kind: t.kind.rawValue, text: text.title)
                }
            }
        case .again(let a):
            if settings.voice { voice.say(AlertText(a, language, now: wall).spoken, language, urgent: true, tone: a.level) }
        case .cleared(let a): links.note("alert over: \(a.kind.rawValue) \(a.detail)")
        }
    }

    var topAlert: Alert? { alerts.first { !$0.acknowledged } }
    func text(_ a: Alert) -> AlertText { AlertText(a, language, now: Date().timeIntervalSince1970, along: route.path == nil ? nil : route.along) }

    func acknowledge(_ a: Alert) {
        engine.acknowledge(a.id)
        alerts = engine.active
        voice.silence()
    }

    static func page(for a: AlertPage) -> Page { switch a { case .engine: .eng; case .systems: .sys; case .fuel: .fuel; case .map: .nav; case .log: .log } }

    // MARK: Pages

    func pick(_ p: Page) { handPicked = now; page = p }

    private func automaticPage() {
        // A page chosen by hand stays for ten minutes.
        guard settings.automaticPages, replay == nil, now - (handPicked ?? -1e9) > 600 else { return }
        switch phase {
        case .parked: break
        case .start, .warmUp: page = .sys
        case .town: page = .fly
        case .cruise, .arrival: page = route.path == nil ? .fly : .nav
        }
    }

    private func updateFocus() {
        links.setFocus(Set(Panel.signals(on: page) + companion.signals).intersection(available))
    }

    // MARK: Position

    private func updatePosition(_ clock: Double, _ wall: Double) {
        if links.isSimulated, links.demoPositions, let v = links.hub.current(.speed, at: clock) {
            links.demo(demoDrive.next(speed: v, route: route.path, time: wall))
        } else if settings.ownGPS, !links.isSimulated {
            if ownLocation == nil { ownLocation = OwnLocation() }
            // The iPhone measures better than most iPads, so it goes first.
            if !links.phoneConnected, let f = ownLocation?.fix, wall - f.time < 3, f.accuracy < 50 { links.demo(f) }
        }
        if let f = links.fix, f != lastFix, f.accuracy < 100 {
            if let speed = f.speed, speed > 2, let c = f.course { course = c }
            measureGradient(f)
            lastFix = f
            lastFixAt = clock
            position = TripPosition(time: wall, place: Coordinate(f.latitude, f.longitude), altitude: f.altitude, speed: f.speed.map { $0 * 3.6 }, accuracy: f.accuracy)
        } else if let old = position, let lastFixAt, clock - lastFixAt > 2 {
            // Tunnel or lost link: goes on with the car's own speed, along the route if there is one.
            guard clock - lastFixAt < 180, let v = links.hub.current(.speed, at: clock) else { position = nil; return }
            var place = old.place
            if let path = route.path, let at = path.locate(old.place, near: route.along), at.offset < 150, let next = path.point(at: at.along + v / 3.6) { place = next }
            else if clock - lastFixAt < 30 { place = old.place.moved(v / 3.6, towards: course) }
            else { position = nil; return }
            position = TripPosition(time: wall, place: place, speed: v, accuracy: 30 + (clock - lastFixAt) * 3, estimated: true)
        }
        if let position { route.moved(to: position.place, now: clock, online: links.internet == true) }
    }

    /// The slope over the last 200 m or so. GPS heights are too rough for less.
    private func measureGradient(_ f: PositionFix) {
        guard let a = f.altitude else { return }
        if let l = lastFix { driven += Coordinate(l.latitude, l.longitude).distance(to: Coordinate(f.latitude, f.longitude)) }
        heightTrail.append((driven, a))
        heightTrail.removeAll { driven - $0.metres > 250 }
        guard let first = heightTrail.first, driven - first.metres > 150 else { return }
        links.put(.gradient, (a - first.altitude) / (driven - first.metres) * 100, estimated: true)
    }

    // MARK: Fuel

    private func updateFuel(_ v: [Signal: Double], _ clock: Double) {
        guard let capacity = profile.tankLitres, let percent = v[.tank] else { return }
        let litres = gauge.update(percent: percent, capacity: capacity, used: (v[.fuelRate] ?? 0) / 3600, at: clock)
        if tankLitres.map({ abs($0 - litres) > 0.05 }) ?? true { tankLitres = litres }
        guard let predictor else { return }
        let usual = usualConsumption ?? predictor.litres(.init(distance: 100_000, time: 5_000))
        // This trip counts once it is long enough to say something.
        let per100 = trip.flatMap { t in t.kilometres > 15 ? t.litresPer100 : nil } ?? usual
        let km = max(0, litres) / per100 * 100
        if range.map({ abs($0 - km) > 1 }) ?? true { range = km }
        if let left = route.toGo, let time = route.timeToGo, let path = route.path {
            let h = route.climb(from: route.along, to: path.length)
            let need = predictor.litres(.init(distance: left, time: time, climb: h.up, descent: h.down, headwind: forecast?.meanHeadwind ?? 0,
                                              temperature: forecast?.meanTemperature ?? v[.outside] ?? 15))
            let x = litres - need
            if fuelOnArrival.map({ abs($0 - x) > 0.2 }) ?? true { fuelOnArrival = x }
            findStop(litres, need: need, left: left, clock)
        } else if fuelOnArrival != nil { fuelOnArrival = nil }
    }

    /// Looks for the last sensible fuel stop: before the tank falls to the reserve, with 15 km to spare. With enough
    /// fuel it looks for a place to rest halfway through the next two hours instead.
    private func findStop(_ litres: Double, need: Double, left: Double, _ clock: Double) {
        guard clock - stopSearch > 600, links.internet == true, left > 20_000 else { return }
        stopSearch = clock
        let short = litres - need < settings.reserve
        let until = short ? max(5_000, (litres - settings.reserve) / max(need, 0.1) * left - 15_000) : max(5_000, (7_200 - rest.driving) * route.speed)
        guard until < left else { route.stops = []; return }
        let at = route.along + until
        Task { route.stops = Array(await route.stations(around: at).filter { !short || $0.along <= at + 10_000 }.suffix(3)) }
    }

    // MARK: Weather

    private func updateWeather(_ clock: Double, _ wall: Double) {
        guard let place = position?.place else { return }
        let path = route.path
        let changed = weatherHours.map { $0.path != path || (path == nil && $0.place.distance(to: place) > 8_000) } ?? true
        if !weatherBusy, links.internet == true, clock - weatherAsked > (weatherFailed ? 60 : changed ? 5 : 900) { Task { await loadWeather(place, path, clock, wall) } }
        if clock - warningsAsked > 1800, links.internet == true {
            warningsAsked = clock
            let places = path.map { p in stride(from: route.along, through: p.length, by: 40_000).compactMap { p.point(at: $0) } } ?? [place]
            Task { if let w = try? await ipma.warnings(near: places, now: wall) { warnings = w } else { warningsAsked = clock - 1500 } }
        }
        guard Int(clock) % 5 == 0, let w = weatherHours else { return }
        if let p = w.path, p == path { forecast = RouteForecast(path: p, points: w.points, hours: w.hours, position: route.along, speed: route.speed, now: wall, made: w.made) }
        else if path == nil, w.path == nil, let h = w.hours.first { forecast = RouteForecast(here: w.place, hours: h, now: wall, made: w.made) }
    }

    func reloadWeather() { weatherAsked = -1e9; weatherHours = nil; forecast = nil }

    private func loadWeather(_ place: Coordinate, _ path: RoutePath?, _ clock: Double, _ wall: Double) async {
        weatherBusy = true
        defer { weatherBusy = false }
        weatherAsked = clock
        let points = path.map { RouteForecast.places(on: $0, from: route.along) } ?? [0]
        let places = path.map { p in points.compactMap { p.point(at: $0) } } ?? [place]
        do {
            let source: any ForecastProvider = links.isSimulated && links.hasStorm ? DemoStorm() : provider
            let hours = try await source.hourly(at: places, hours: path == nil ? 9 : min(24, Int((route.timeToGo ?? 0) / 3600) + 4))
            weatherHours = (points, hours, path, place, wall)
            weatherFailed = false
        } catch {
            weatherFailed = true
            links.note("weather: not available")
        }
    }

    // MARK: Trips

    private func handle(_ e: OBDSession.Event) {
        switch e {
        case .car(let c):
            let p = CarProfile.matching(c)
            Task {
                guard let store, let recorder, let id = try? await store.vehicleID(vin: c.vin, profile: p.id) else { return }
                try? await store.remember(vehicle: id, profile: p.id, name: p.name, at: Date().timeIntervalSince1970)
                await recorder.setVehicle(id)
                if id != vehicle { vehicle = id; gauge = TankGauge(); tankLitres = nil; await learn(p) }
            }
            links.requestCodes()
        case .codes(let c): codes = c
        default: break
        }
    }

    /// What earlier trips of this car say about its thirst and its temperatures.
    private func learn(_ p: CarProfile) async {
        guard let store else { return }
        let done = ((try? await store.trips(vehicle: vehicle)) ?? []).filter { $0.ended && $0.fuelKnown }
        var f = FuelPredictor(p)
        f.learn(done.prefix(50).map { (.init(distance: $0.distance, time: $0.duration, climb: $0.climb, descent: $0.climb), litres: $0.fuel) })
        predictor = f
        let recent = done.filter { $0.distance > 3_000 }.prefix(10)
        let km = recent.reduce(0) { $0 + $1.kilometres }
        usualConsumption = km > 20 ? recent.reduce(0) { $0 + $1.fuel } / km * 100 : nil
        baseline = Baseline(earlier: (try? await store.baselines(vehicle: vehicle)) ?? [:])
        learning = baseline.isLearning
    }

    private func tripStarted(_ t: Trip) async {
        links.note("trip: started")
        track = []
        debrief = []
        baseline = Baseline(earlier: baseline.earlier)
        await reloadTrips()
    }

    private func tripEnded(_ t: Trip) async {
        links.note("trip: ended, \(CanopyModel.f(t.kilometres)) km")
        guard let store else { return }
        try? await store.saveBaseline(vehicle: t.vehicle, trip: t.id, baseline.summary)
        try? await store.dropTiny()
        await reloadTrips()
        if t.distance > 1000 { debrief = await Writer.reword(await debriefLines(t), language) }
        await learn(profile)
    }

    func debriefLines(_ t: Trip) async -> [String] {
        guard let store else { return [] }
        let same = (try? await store.sameWay(as: t)) ?? []
        let alerts = ((try? await store.alerts(trip: t.id)) ?? []).filter { $0.level > 1 }.count
        return Debrief(t, among: trips, sameWay: same, alerts: alerts, price: settings.price > 0 ? settings.price : nil).text(language)
    }

    func reloadTrips() async { trips = (try? await store?.trips()) ?? [] }

    func delete(_ t: Trip) { Task { try? await store?.delete(trip: t.id); await reloadTrips() } }

    // MARK: Briefing

    func brief() async {
        var b = Briefing()
        b.destination = route.destination?.name
        b.distance = route.toGo
        b.time = route.timeToGo
        b.threats = forecast?.threats ?? []
        b.temperature = forecast?.samples.first?.weather.temperature
        b.tankLitres = tankLitres
        b.fuelOnArrival = fuelOnArrival
        b.reserve = settings.reserve
        b.codes = codes?.filter { $0.kind != .pending }.count ?? 0
        b.alerts = alerts.filter { ![.weather, .officialWarning, .belowReserve].contains($0.kind) }.map { text($0).title + "." }
        briefing = b.text(language, now: Date().timeIntervalSince1970)
        let better = await Writer.reword(briefing, language)
        briefing = better
        if settings.voice { voice.say(better.joined(separator: " "), language) }
    }

    // MARK: Replay

    func startReplay(_ t: Trip) async {
        guard let store, !isLocked, let samples = try? await store.samples(trip: t.id) else { return }
        let positions = (try? await store.positions(trip: t.id)) ?? []
        replay = Replay(t, samples, positions)
        page = .fly
    }
    func stopReplay() { if replay != nil { replay?.stop(); replay = nil } }
}

/// The iPad's own position, for models that can measure it.
@MainActor
final class OwnLocation: NSObject, @MainActor CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private(set) var fix: PositionFix?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations list: [CLLocation]) {
        guard let l = list.last, l.horizontalAccuracy >= 0 else { return }
        fix = PositionFix(time: l.timestamp.timeIntervalSince1970, latitude: l.coordinate.latitude, longitude: l.coordinate.longitude, accuracy: l.horizontalAccuracy,
                          altitude: l.verticalAccuracy > 0 ? l.altitude : nil, speed: l.speed >= 0 ? l.speed : nil, course: l.course >= 0 ? l.course : nil)
    }
}
