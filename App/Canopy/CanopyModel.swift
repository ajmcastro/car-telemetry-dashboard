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
    /// An iPhone tried with another code and none is connected since.
    private(set) var phoneRefused = false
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

    private(set) var isSimulated: Bool
    /// The code Canopy Link must have. Kept in the keychain.
    private(set) var code: PairingCode
    /// Raised after every contact with the car, so that others can react without watching each value.
    @ObservationIgnored private(set) var car: CarDescription?
    @ObservationIgnored var onEvent: (OBDSession.Event) -> Void = { _ in }
    @ObservationIgnored private var focus: Set<Signal> = []
    var simulatedKind = SimulatedCar.Kind.petrol { didSet { if simulatedKind != oldValue { note("simulated car: \(simulatedKind.rawValue)"); simulated?.unplug() } } }
    private(set) var ignition = true
    private var simulated: SimulatedAdapter?
    private var session: OBDSession?
    private var log: EventLog?
    private var lineCount = 0
    private var started = false
    private var link: MFiAdapterLink?
    private var ladder = RetryLadder()
    /// Only pulling the plug can help.
    var isStuck: Bool { ladder.isStuck && !isLive }
    private let network = NWPathMonitor(requiredInterfaceType: .wifi)
    private var positions: PositionReceiver
    private var positionTask: Task<Void, Never>?
    var logURL: URL? { log?.flush(); return log?.url }

    init() {
        #if targetEnvironment(simulator)
        isSimulated = true
        #else
        isSimulated = CommandLine.arguments.contains("-simulated") || UserDefaults.standard.bool(forKey: "demo")
        #endif
        let code = Keychain.code()
        self.code = code
        positions = PositionReceiver(name: UIDevice.current.name, code: code)
        if let kind = UserDefaults.standard.string(forKey: "car").flatMap(SimulatedCar.Kind.init) { simulatedKind = kind }
    }

    static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start() {
        guard !started else { return }
        started = true
        UIApplication.shared.isIdleTimerDisabled = true
        log = try? EventLog(folder: .documentsDirectory, name: "canopy")
        note("Canopy \(Self.version), iPadOS \(UIDevice.current.systemVersion)\(isSimulated ? ", SIMULATED CAR" : "")")
        if !isSimulated {
            watchAccessories()
            listAccessories()
        }
        watchWiFi()
        Task { await runAdapter() }
        positionTask = Task { await runPositions() }
        Task { await checkInternet() }
        Task { await summarise() }
    }

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"

    /// Changes between the real and the simulated car.
    func setDemo(_ on: Bool) {
        guard on != isSimulated else { return }
        UserDefaults.standard.set(on, forKey: "demo")
        isSimulated = on
        note(on ? "demo on, SIMULATED CAR" : "demo off")
        hub = TelemetryHub()
        car = nil
        carName = "–"
        fix = nil
        if on { link?.close() } else { simulated?.unplug(); watchAccessories() }
    }

    /// A new code: every paired iPhone has to be paired again.
    func newCode() {
        code = .random()
        Keychain.save(code)
        positionTask?.cancel()
        positions.stop()
        positions = PositionReceiver(name: UIDevice.current.name, code: code)
        positionTask = Task { await runPositions() }
        note("position: new pairing code")
    }

    /// The signals on screen are asked for more often.
    func setFocus(_ signals: Set<Signal>) {
        guard signals != focus else { return }
        focus = signals
        let session = session
        Task { await session?.setPlan { SignalPlan(car: $0, profile: .matching($0)).items(focus: signals) } }
    }

    func requestCodes() { let session = session; Task { await session?.requestCodes() } }

    /// Values that don't come from the car.
    func put(_ signal: Signal, _ value: Double, estimated: Bool = false) { hub.put(signal, value, at: Self.now, estimated: estimated) }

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

    private var watching = false
    private func watchAccessories() {
        guard !watching else { return }
        watching = true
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
                Self.setFaults(&c, hasFaults)
                c.frozen = isHung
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
            try? await Task.sleep(for: ladder.pause)
        }
    }

    // Faults of the simulated car.
    func setIgnition(_ on: Bool) { ignition = on; note("simulated ignition \(on ? "on" : "off")"); simulated?.change { $0.ignition = on } }
    func freezeAdapter() { note("simulated adapter stall"); simulated?.change { $0.frozen = true } }
    /// Makes something wrong with the simulated car, to see what the app does.
    var hasFaults = UserDefaults.standard.bool(forKey: "faults") { didSet { note("simulated faults \(hasFaults)"); let on = hasFaults; simulated?.change { Self.setFaults(&$0, on) } } }
    /// The adapter answers nothing, also after connecting again, until this is off: the hang of the first car
    /// test, which only unplugging ended.
    var isHung = false { didSet { note("simulated hang \(isHung)"); let on = isHung; simulated?.change { $0.frozen = on } } }
    /// Bad weather made up ahead of the simulated car.
    var hasStorm = UserDefaults.standard.bool(forKey: "storm")
    nonisolated private static func setFaults(_ c: inout SimulatedAdapter.Conditions, _ on: Bool) {
        c.storedCodes = on ? [0x0128, 0x0420] : []
        c.pendingCodes = on ? [0x0171] : []
        // 121 °C, and the warning lamp with two codes.
        c.fixed = on ? [0x05: [161], 0x67: [1, 161, 0], 0x01: [0x82, 0x07, 0x65, 0]] : [:]
    }
    func unplugAdapter() { note("simulated adapter unplugged"); simulated?.unplug() }

    private func run(_ link: any AdapterLink) async {
        // The protocol found last time is tried first. If the car is another one, the adapter searches as usual.
        let hint = isSimulated ? nil : UserDefaults.standard.string(forKey: "protocol")
        let session = OBDSession(link: link, protocolHint: hint) { [focus] in SignalPlan(car: $0, profile: .matching($0)).items(focus: focus) }
        self.session = session
        let task = Task { await session.run() }
        for await event in session.events { handle(event) }
        await task.value
    }

    private func handle(_ event: OBDSession.Event) {
        let now = Self.now
        defer { onEvent(event) }
        switch event {
        case .state(let s):
            isLive = s == .live
            if isLive { ladder.answered(); rpmMeter = RateMeter(); requestMeter = RateMeter(); valueMeter = RateMeter() }
            else if silentSince == nil, rpmMeter.count > 0 { silentSince = rpmMeter.last }
            if case .ended(let why) = s { ladder.ended(adapterSilent: why == OBDSession.adapterSilent) }
            // The adapter answers again, even if the car doesn't.
            if s == .waitingForCar { ladder.answered() }
            adapterState = switch s {
            case .opening: "Opening the session"
            case .identifying: "Talking to the adapter"
            case .waitingForCar: "Adapter OK, car silent (ignition off?)"
            case .live: "Live"
            case .ended(OBDSession.adapterSilent):
                !ladder.isStuck ? "MX+ not answering, reconnecting" : "MX+ not answering: unplug it and plug it in again"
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
            self.car = car
            let profile = CarProfile.matching(car)
            let plan = SignalPlan(car: car, profile: profile)
            hub.start(plan: plan, profile: profile)
            carName = profile.name
            if !isSimulated { UserDefaults.standard.set(car.protocolNumber, forKey: "protocol") }
            note("car: \(profile.id), \(car)")
            note("signals: " + plan.sources.map { "\($0.key.rawValue) \($0.value)" }.sorted().joined(separator: ", "))
        case .codes(let codes): note("trouble codes: " + (codes.isEmpty ? "none" : codes.map { "\($0.code) \($0.kind)" }.joined(separator: ", ")))
        case .note(let text): note("adapter: \(text)")
        }
    }

    /// An answer made only of complete lines from control units, without an error message among them.
    private static func looksNormal(_ reply: String) -> Bool {
        reply.split(separator: "|").allSatisfy { $0.trimmingCharacters(in: .whitespaces).allSatisfy(\.isHexDigit) }
    }

    // MARK: Position

    private func runPositions() async {
        let positions = positions
        positions.start()
        for await event in positions.events where !isSimulated || !demoPositions {
            switch event {
            case .listening(let port):
                address = Self.wifiAddress().map { "\($0):\(port)" } ?? "no Wi-Fi address"
                note("position: listening on port \(port)")
            case .connected(let name):
                phoneConnected = true
                phoneRefused = false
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
            case .refused:
                // The iPhone tries every few seconds; one line in the log is enough.
                if !phoneRefused { note("position: an iPhone with another code was refused") }
                phoneRefused = true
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

    /// The simulated car brings its own position.
    @ObservationIgnored var demoPositions = !UserDefaults.standard.bool(forKey: "realPhone")
    func demo(_ f: PositionFix) { fix = f; fixDelay = 0; fixMeter.add(at: Self.now) }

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
