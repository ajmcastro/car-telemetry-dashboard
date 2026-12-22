import ExternalAccessory
import Network
import Observation
import OBDKit
import OBDSimulator
import PositionLink
import Telemetry
import UIKit

/// Runs the links to car and iPhone, fills the hub, and keeps a log of how well it all went.
@MainActor @Observable
final class CanopyModel {
    struct Line: Identifiable { let id: Int; let text: String }

    // Adapter
    private(set) var adapterState = "Not started"
    private(set) var isLive = false
    private(set) var carName = "–"
    /// Swift note: `@ObservationIgnored` keeps the 20 changes per second from redrawing the screen each time.
    /// Views read a snapshot at their own pace instead.
    @ObservationIgnored private(set) var hub = TelemetryHub()
    @ObservationIgnored private(set) var rpmMeter = RateMeter()
    @ObservationIgnored private(set) var requestMeter = RateMeter()
    @ObservationIgnored private(set) var valueMeter = RateMeter()
    @ObservationIgnored private(set) var packing = 0
    @ObservationIgnored private var silentSince: TimeInterval?
    // Position
    private(set) var phoneState = "Waiting for the iPhone"
    private(set) var phoneConnected = false
    private(set) var fix: PositionFix?
    private(set) var fixDelay: Double?
    private(set) var fixMeter = RateMeter(window: 10)
    private(set) var phoneDrops = 0
    // The rest
    private(set) var internet: Bool?
    private(set) var address = ""
    private(set) var lines: [Line] = []

    let isSimulated: Bool
    var simulatedKind = SimulatedCar.Kind.petrol { didSet { if simulatedKind != oldValue { note("simulated car: \(simulatedKind.rawValue)"); simulated?.unplug() } } }
    private(set) var ignition = true
    private var simulated: SimulatedAdapter?
    private var session: OBDSession?
    private var log: EventLog?
    private var lineCount = 0
    private var started = false
    private var link: MFiAdapterLink?
    private var silentSessions = 0
    private let network = NWPathMonitor(requiredInterfaceType: .wifi)
    private let positions = PositionReceiver(name: UIDevice.current.name)
    var logURL: URL? { log?.flush(); return log?.url }

    init() {
        #if targetEnvironment(simulator)
        isSimulated = true
        #else
        isSimulated = CommandLine.arguments.contains("-simulated")
        #endif
        if let kind = UserDefaults.standard.string(forKey: "car").flatMap(SimulatedCar.Kind.init) { simulatedKind = kind }
    }

    static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start() {
        guard !started else { return }
        started = true
        UIApplication.shared.isIdleTimerDisabled = true
        log = try? EventLog(folder: .documentsDirectory, name: "canopy")
        note("Canopy M1, iPadOS \(UIDevice.current.systemVersion)\(isSimulated ? ", SIMULATED CAR" : "")")
        if !isSimulated {
            watchAccessories()
            listAccessories()
        }
        watchWiFi()
        Task { await runAdapter() }
        Task { await runPositions() }
        Task { await checkInternet() }
        Task { await summarise() }
    }

    func mark(_ text: String) { note("MARK \(text)") }
    func appPhase(_ phase: String) { note("app is \(phase)") }

    func note(_ text: String) {
        log?.write(text)
        lineCount += 1
        lines.append(Line(id: lineCount, text: "\(EventLog.time(Date())) \(EventLog.redact(text))"))
        if lines.count > 300 { lines.removeFirst(lines.count - 300) }
    }

    // MARK: Adapter

    /// Shows iPadOS's own list of nearby adapters, for pairing.
    func pair() {
        Task {
            do {
                try await EAAccessoryManager.shared().showBluetoothAccessoryPicker(withNameFilter: nil)
                note("picker: paired")
            } catch { note("picker: \(error.localizedDescription)") }
        }
    }

    func listAccessories() {
        let all = EAAccessoryManager.shared().connectedAccessories
        if all.isEmpty { note("accessories: none connected") }
        for a in all {
            // The serial number is left out on purpose.
            note("accessory: \(a.name) | \(a.manufacturer) | \(a.modelNumber) | fw \(a.firmwareRevision) | hw \(a.hardwareRevision) | protocols \(a.protocolStrings)")
        }
    }

    private func watchAccessories() {
        EAAccessoryManager.shared().registerForLocalNotifications()
        let center = NotificationCenter.default
        center.addObserver(forName: .EAAccessoryDidConnect, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.note("accessory connected"); self?.listAccessories() }
        }
        center.addObserver(forName: .EAAccessoryDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.note("accessory disconnected")
                if MFiAdapterLink.connectedAdapter() == nil { self?.link?.close() }
            }
        }
    }

    private func runAdapter() async {
        while !Task.isCancelled {
            if isSimulated {
                var c = SimulatedAdapter.Conditions()
                c.ignition = ignition
                let a = SimulatedAdapter(simulatedKind, c, elapsed: 60)
                simulated = a
                await run(a)
            } else if MFiAdapterLink.connectedAdapter() != nil {
                let l = MFiAdapterLink()
                link = l
                await run(l)
                link = nil
            } else {
                adapterState = "No adapter connected"
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    // Faults of the simulated car.
    func setIgnition(_ on: Bool) { ignition = on; note("simulated ignition \(on ? "on" : "off")"); simulated?.change { $0.ignition = on } }
    func freezeAdapter() { note("simulated adapter stall"); simulated?.change { $0.frozen = true } }
    func unplugAdapter() { note("simulated adapter unplugged"); simulated?.unplug() }

    private func run(_ link: any AdapterLink) async {
        // The protocol found last time is tried first. If the car is another one, the adapter searches as usual.
        let hint = isSimulated ? nil : UserDefaults.standard.string(forKey: "protocol")
        let session = OBDSession(link: link, protocolHint: hint) { SignalPlan(car: $0, profile: .matching($0)).items() }
        self.session = session
        let task = Task { await session.run() }
        for await event in session.events { handle(event) }
        await task.value
    }

    private func handle(_ event: OBDSession.Event) {
        let now = Self.now
        switch event {
        case .state(let s):
            isLive = s == .live
            if isLive { silentSessions = 0; rpmMeter = RateMeter(); requestMeter = RateMeter(); valueMeter = RateMeter() }
            else if silentSince == nil, rpmMeter.count > 0 { silentSince = rpmMeter.last }
            if s == .ended(OBDSession.adapterSilent) { silentSessions += 1 }
            adapterState = switch s {
            case .opening: "Opening the session"
            case .identifying: "Talking to the adapter"
            case .waitingForCar: "Adapter OK, car silent (ignition off?)"
            case .live: "Live"
            case .ended(OBDSession.adapterSilent):
                silentSessions < 3 ? "MX+ not answering, reconnecting" : "MX+ not answering: unplug it and plug it in again"
            case .ended(let why): "Ended: \(why)"
            }
            note("adapter: \(adapterState)")
        case .exchange(let command, let reply, let ms, let polling):
            if polling { requestMeter.add(at: now) }
            // The constant good answers would drown the log; the 10-second summary covers them.
            if !polling || !Self.looksNormal(reply) { note("\(command) → \(reply)  [\(ms) ms]") }
        case .readings(let readings):
            hub.add(readings, at: now)
            valueMeter.add(readings.count, at: now)
            if readings[FieldID(0x0C)] != nil { rpmMeter.add(at: now) }
            if let since = silentSince {
                note("values are back after \(Self.f(now - since)) s")
                silentSince = nil
            }
        case .car(let car):
            let profile = CarProfile.matching(car)
            let plan = SignalPlan(car: car, profile: profile)
            hub.start(plan: plan, profile: profile)
            carName = profile.name
            if !isSimulated { UserDefaults.standard.set(car.protocolNumber, forKey: "protocol") }
            note("car: \(profile.id), \(car)")
            note("signals: " + plan.sources.map { "\($0.key.rawValue) \($0.value)" }.sorted().joined(separator: ", "))
        case .note(let text): note("adapter: \(text)")
        }
    }

    /// An answer made only of complete lines from control units, without an error message among them.
    private static func looksNormal(_ reply: String) -> Bool {
        reply.split(separator: "|").allSatisfy { $0.trimmingCharacters(in: .whitespaces).allSatisfy(\.isHexDigit) }
    }

    // MARK: Position

    private func runPositions() async {
        positions.start()
        for await event in positions.events {
            switch event {
            case .listening(let port):
                address = Self.wifiAddress().map { "\($0):\(port)" } ?? "no Wi-Fi address"
                note("position: listening on port \(port)")
            case .connected(let name):
                phoneConnected = true
                phoneState = "Connected to \(name)"
                note("position: iPhone connected")
            case .fix(let f):
                fix = f
                fixDelay = Date().timeIntervalSince1970 - f.time
                fixMeter.add(at: Self.now)
            case .disconnected(let why):
                phoneConnected = false
                phoneDrops += 1
                phoneState = "Lost: \(why)"
                note("position: lost, \(why)")
            case .failed(let why): note("position: \(why)")
            }
        }
    }

    /// Notes when the iPad leaves and joins a Wi-Fi network, to tell a slow hotspot from a slow link.
    private func watchWiFi() {
        network.pathUpdateHandler = { [weak self] path in
            let on = path.status == .satisfied
            Task { @MainActor in self?.note("wifi: \(on ? "connected" : "off")") }
        }
        network.start(queue: .main)
    }

    static func wifiAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        for i in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let a = i?.pointee, a.ifa_addr?.pointee.sa_family == UInt8(AF_INET), String(cString: a.ifa_name) == "en0" else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(a.ifa_addr, socklen_t(a.ifa_addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            return String(decoding: host.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
        }
        return nil
    }

    // MARK: Evidence

    /// Loads Apple's small test page, the one iPadOS itself uses to detect a working connection.
    private func checkInternet() async {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        let web = URLSession(configuration: config)
        while !Task.isCancelled {
            let answer = try? await web.data(from: URL(string: "https://captive.apple.com/hotspot-detect.html")!)
            let ok = answer.map { String(decoding: $0.0, as: UTF8.self).contains("Success") } ?? false
            if ok != internet { note("internet: \(ok ? "yes" : "no")") }
            internet = ok
            try? await Task.sleep(for: .seconds(20))
        }
    }

    private func summarise() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(10))
            let now = Self.now
            let heat = ["nominal", "fair", "serious", "critical"][min(ProcessInfo.processInfo.thermalState.rawValue, 3)]
            var slowed: [UInt8] = []
            if let state = await session?.pollingState { packing = state.packing; slowed = state.slowed }
            var s = "10 s: rpm \(Self.f(rpmMeter.rate(at: now))) Hz, requests \(Self.f(requestMeter.rate(at: now)))/s"
            s += ", values \(Self.f(valueMeter.rate(at: now)))/s, \(packing) per request, rejected \(hub.rejected)"
            if !slowed.isEmpty { s += ", silent \(slowed.map { String(format: "%02X", $0) }.joined(separator: " "))" }
            s += ", max rpm gap \(Self.f(rpmMeter.longestGap(at: now))) s"
            s += " | fixes \(fixMeter.count), \(Self.f(fixMeter.rate(at: now))) Hz, max gap \(Self.f(fixMeter.longestGap(at: now))) s"
            if let fix, phoneConnected { s += ", accuracy \(Self.f(fix.accuracy)) m, delay \(Self.f(fixDelay ?? 0)) s" }
            if let speed = hub.current(.speed, at: now), let gps = fix?.speed { s += ", car \(Int(speed)) vs GPS \(Int((gps * 3.6).rounded())) km/h" }
            note(s + " | internet \(internet == true ? "yes" : "no"), heat \(heat)")
        }
    }

    static func f(_ x: Double) -> String { x.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_US"))) }
}
