import Geo
import MapKit
import Observation
import RouteWeather

extension Coordinate { var cl: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) } }
extension CLLocationCoordinate2D { var geo: Coordinate { Coordinate(latitude, longitude) } }

/// The way to the destination, from Apple Maps, with heights and fuel stations along it.
@MainActor @Observable
final class RouteModel {
    private(set) var destination: Place?
    private(set) var path: RoutePath?
    /// Seconds Apple Maps expects for the whole path, with traffic at the time of asking.
    private(set) var expected = 0.0
    private(set) var along = 0.0
    private(set) var isBusy = false
    private(set) var failed = false
    /// Metres above sea level at equal steps along the path.
    private(set) var heights: [Double] = []
    var stops: [Stop] = []

    struct Stop: Identifiable, Equatable {
        var name: String
        var place: Coordinate
        /// Metres along the route.
        var along: Double
        var id: String { "\(name)\(along)" }
    }

    @ObservationIgnored private var askedAt = 0.0
    @ObservationIgnored private var offSince: Double?
    private let weather = OpenMeteo()

    var toGo: Double? { path.map { max(0, $0.length - along) } }
    /// Metres per second expected on the rest.
    var speed: Double { path.map { expected > 0 ? $0.length / expected : 22 } ?? 22 }
    var timeToGo: Double? { toGo.map { $0 / speed } }

    func clear() { destination = nil; path = nil; heights = []; stops = []; along = 0; failed = false; offSince = nil }

    func go(to p: Place, from start: Coordinate) async {
        destination = p
        path = nil
        stops = []
        await calculate(from: start)
    }

    private func calculate(from start: Coordinate) async {
        guard let destination, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        askedAt = ProcessInfo.processInfo.systemUptime
        let r = MKDirections.Request()
        r.source = MKMapItem(location: CLLocation(latitude: start.latitude, longitude: start.longitude), address: nil)
        r.destination = MKMapItem(location: CLLocation(latitude: destination.latitude, longitude: destination.longitude), address: nil)
        r.transportType = .automobile
        guard let route = try? await MKDirections(request: r).calculate().routes.first, self.destination == destination else { failed = path == nil; return }
        var points = [CLLocationCoordinate2D](repeating: .init(), count: route.polyline.pointCount)
        route.polyline.getCoordinates(&points, range: NSRange(location: 0, length: points.count))
        let new = RoutePath(points.map(\.geo))
        path = new
        expected = route.expectedTravelTime
        along = 0
        offSince = nil
        failed = false
        heights = []
        // Rounded to a kilometre by the provider, which smooths small hills away. For fuel, large ones matter.
        let n = min(100, max(2, Int(new.length / 2_000) + 1))
        if let h = try? await weather.elevations((0..<n).compactMap { new.point(at: new.length * Double($0) / Double(n - 1)) }), path == new { heights = h }
    }

    /// Follows the car along the route and asks for a new one after leaving it, or after ten minutes for the traffic.
    func moved(to c: Coordinate, now: Double, online: Bool) {
        guard let path, let at = path.locate(c, near: along) else {
            if destination != nil, !isBusy, online, now - askedAt > 30 { Task { await calculate(from: c) } }
            return
        }
        if at.offset < 150 { along = at.along; offSince = nil } else { offSince = offSince ?? now }
        let lost = offSince.map { now - $0 > 15 } ?? false
        if online, !isBusy, now - askedAt > (lost ? 30 : 600) { Task { await calculate(from: c) } }
    }

    /// Metres up and down between two points of the route.
    func climb(from: Double, to: Double) -> (up: Double, down: Double) {
        guard let path, heights.count > 1, path.length > 0 else { return (0, 0) }
        let step = path.length / Double(heights.count - 1)
        var (up, down) = (0.0, 0.0)
        for i in 1..<heights.count where Double(i) * step > from && Double(i - 1) * step < to {
            let d = heights[i] - heights[i - 1]
            if d > 0 { up += d } else { down -= d }
        }
        return (up, down)
    }

    /// Fuel stations close to the route around one point of it.
    func stations(around metres: Double) async -> [Stop] {
        guard let path, let c = path.point(at: metres) else { return [] }
        let r = MKLocalPointsOfInterestRequest(center: c.cl, radius: 12_000)
        r.pointOfInterestFilter = MKPointOfInterestFilter(including: [.gasStation])
        guard let items = try? await MKLocalSearch(request: r).start().mapItems else { return [] }
        return items.compactMap { i in
            let p = i.location.coordinate.geo
            guard let at = path.locate(p), at.offset < 1_500, at.along > along + 1_000 else { return nil }
            return Stop(name: i.name ?? "", place: p, along: at.along)
        }.sorted { $0.along < $1.along }
    }
}

/// Search as you type.
@MainActor @Observable
final class PlaceSearch: NSObject, @MainActor MKLocalSearchCompleterDelegate {
    private(set) var results: [MKLocalSearchCompletion] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()
    var text = "" { didSet { if text.isEmpty { results = [] } else { completer.queryFragment = text } } }

    override init() { super.init(); completer.delegate = self; completer.resultTypes = [.address, .pointOfInterest] }

    func near(_ c: Coordinate?) { if let c { completer.region = MKCoordinateRegion(center: c.cl, latitudinalMeters: 200_000, longitudinalMeters: 200_000) } }
    func completerDidUpdateResults(_ c: MKLocalSearchCompleter) { results = Array(c.results.prefix(8)) }
    func completer(_ c: MKLocalSearchCompleter, didFailWithError error: any Error) { results = [] }

    func place(_ r: MKLocalSearchCompletion) async -> Place? {
        guard let item = try? await MKLocalSearch(request: .init(completion: r)).start().mapItems.first else { return nil }
        let c = item.location.coordinate
        return Place(name: item.name ?? r.title, latitude: c.latitude, longitude: c.longitude)
    }
}
