import CoreLocation
import Observation
import PositionLink
import Telemetry
import UIKit

/// Reads the iPhone's position and hands it to the iPad, also while the iPhone is locked.
@MainActor @Observable
final class LinkModel: NSObject {
    private(set) var isRunning = false
    private(set) var peer: String?
    private(set) var status = "Stopped"
    private(set) var accuracy: Double?
    private(set) var sent = 0
    private(set) var permission = CLAuthorizationStatus.notDetermined
    /// The iPad's address, only when it can't be found by itself.
    var manualAddress = UserDefaults.standard.string(forKey: "address") ?? "" {
        didSet { UserDefaults.standard.set(manualAddress, forKey: "address") }
    }

    /// The code shown on the iPad. Without it nothing is sent.
    private(set) var code = Keychain.load()
    private(set) var refused = false
    /// The iPad is there but can't be reached; the code is the first thing to check.
    private(set) var noAnswer = false
    var typedCode = ""
    func pair() {
        guard let c = PairingCode(typedCode) else { return }
        Keychain.save(c)
        code = c
        typedCode = ""
        restart()
    }

    private let location = CLLocationManager()
    private var sender: PositionSender?
    private var listening: Task<Void, Never>?
    private var log: EventLog?

    override init() {
        super.init()
        log = try? EventLog(folder: .documentsDirectory, name: "canopy-link")
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        location.activityType = .automotiveNavigation
        location.pausesLocationUpdatesAutomatically = false
        permission = location.authorizationStatus
    }

    func start() {
        guard !isRunning, let code else { return }
        isRunning = true
        refused = false
        noAnswer = false
        note("started, iOS \(UIDevice.current.systemVersion)")
        if permission == .notDetermined { location.requestWhenInUseAuthorization() }
        // Allowed with "While Using" because updates start with the app on screen; iOS shows an indicator.
        location.allowsBackgroundLocationUpdates = true
        location.showsBackgroundLocationIndicator = true
        location.startUpdatingLocation()

        let s = PositionSender(name: UIDevice.current.name, code: code, target: target)
        sender = s
        listening = Task { [weak self] in for await e in s.events { self?.handle(e) } }
        s.start()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        location.stopUpdatingLocation()
        sender?.stop()
        sender = nil
        listening?.cancel()
        peer = nil
        status = "Stopped"
        note("stopped")
    }

    func restart() { stop(); start() }

    private var target: PositionSender.Target {
        let parts = manualAddress.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard let host = parts.first else { return .automatic }
        return .address(String(host), port: parts.count > 1 ? UInt16(parts[1]) ?? PositionLinkDefaults.port : PositionLinkDefaults.port)
    }

    private func handle(_ event: PositionSender.Event) {
        switch event {
        case .searching: status = "Looking for the iPad"
        case .connected(let name): peer = name; refused = false; noAnswer = false; status = "Connected"
        case .disconnected(let why): peer = nil; status = "Lost, trying again"; note("lost: \(why)"); return
        case .refused: if !refused { note("refused: the iPad has another code") }; refused = true; status = "Another code"; return
        case .noAnswer: noAnswer = true; status = "Found, but no connection"
        case .searchFailed(let why): status = "Can't search. Allow Local Network in Settings"; note("search: \(why)"); return
        }
        note(status)
    }

    /// Never pass a position here.
    private func note(_ text: String) {
        let state = switch UIApplication.shared.applicationState { case .active: "on screen"; case .inactive: "inactive"; default: "in background" }
        log?.write("\(text) (\(state), \(sent) sent)")
    }
}

extension LinkModel: @MainActor CLLocationManagerDelegate {
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for l in locations where l.horizontalAccuracy >= 0 {
            accuracy = l.horizontalAccuracy
            guard let sender, peer != nil else { continue }
            sender.send(PositionFix(
                time: l.timestamp.timeIntervalSince1970,
                latitude: l.coordinate.latitude, longitude: l.coordinate.longitude, accuracy: l.horizontalAccuracy,
                altitude: l.verticalAccuracy > 0 ? l.altitude : nil,
                speed: l.speed >= 0 ? l.speed : nil, course: l.course >= 0 ? l.course : nil))
            sent += 1
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) { note("location: \(error.localizedDescription)") }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        permission = manager.authorizationStatus
        if isRunning { manager.startUpdatingLocation() }
    }
}
