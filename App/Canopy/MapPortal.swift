import Geo
import MapKit
import RouteWeather
import SwiftUI

/// Apple's map with the track behind the car and the weather ahead of it.
///
/// Swift note: SwiftUI's own map can't show rain radar tiles, so this wraps the older `MKMapView`. The coordinator
/// remembers what is drawn and changes only what is new.
struct MapPortal: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.theme) private var theme
    @State private var follow = Follow.close
    var controls = false

    enum Follow: CaseIterable { case close, wide, route }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            CockpitMap(cockpit: cockpit, follow: follow, theme: theme, replayed: cockpit.replay != nil, controls: controls)
            VStack(spacing: 10) {
                button("location.north.line.fill", .close, cockpit.t("Close", "Perto"))
                button("map", .wide, cockpit.t("Wide", "Longe"))
                if cockpit.route.path != nil { button("point.topleft.down.to.point.bottomright.curvepath", .route, cockpit.t("Whole route", "Todo o percurso")) }
            }
            .padding(12)
            if cockpit.position == nil, cockpit.replay == nil {
                Text(cockpit.t("Waiting for the position from the iPhone", "À espera da posição do iPhone"))
                    .font(.system(size: 17, weight: .medium)).foregroundStyle(theme.text).padding(12).background(theme.panel, in: .capsule)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if cockpit.position?.estimated == true {
                Label(cockpit.t("Estimated position", "Posição estimada"), systemImage: "location.slash").font(.label).foregroundStyle(theme.caution)
                    .padding(8).background(theme.panel, in: .capsule).padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func button(_ symbol: String, _ f: Follow, _ label: String) -> some View {
        Button { follow = f } label: {
            Image(systemName: symbol).font(.system(size: 21, weight: .semibold)).frame(width: 56, height: 56)
                .foregroundStyle(follow == f ? theme.panel : theme.text).background(follow == f ? theme.accent : theme.panel.opacity(0.92), in: .rect(cornerRadius: 12))
        }
        .accessibilityLabel(label)
    }
}

private struct CockpitMap: UIViewRepresentable {
    let cockpit: Cockpit
    let follow: MapPortal.Follow
    let theme: Theme
    let replayed: Bool
    let controls: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let m = MKMapView()
        m.delegate = context.coordinator
        m.showsCompass = false
        m.isPitchEnabled = false
        m.isRotateEnabled = false
        let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        config.pointOfInterestFilter = MKPointOfInterestFilter(including: [.gasStation, .parking, .evCharger])
        config.showsTraffic = true
        m.preferredConfiguration = config
        return m
    }

    func updateUIView(_ m: MKMapView, context: Context) {
        let c = context.coordinator
        // Apple's name and the legal link must stay visible above our own buttons.
        m.layoutMargins = UIEdgeInsets(top: 8, left: 8, bottom: controls ? 82 : 8, right: 8)
        m.overrideUserInterfaceStyle = theme.isDark ? .dark : .light
        let r = cockpit.replay
        let track = r.map { r in r.positions.filter { $0.time <= r.time }.map { TrackPoint(place: $0.place, speed: $0.speed, consumption: nil, altitude: $0.altitude, estimated: $0.estimated) } } ?? cockpit.track
        c.colour = cockpit.settings.trackColour
        c.theme = theme
        c.drawTrack(m, track, reset: r?.trip.id ?? cockpit.trip?.id ?? 0)
        c.drawRoute(m, r == nil ? cockpit.route.path : nil, cockpit.forecast?.hasRoute == true ? cockpit.forecast?.threats ?? [] : [], cockpit.route.stops, cockpit.route.destination, cockpit)
        c.drawRadar(m, cockpit.settings.radar)
        let here = r?.position ?? cockpit.position
        guard let here else { return }
        let course = r == nil ? cockpit.course : (track.count > 1 ? track[max(0, track.count - 4)].place.bearing(to: here.place) : 0)
        c.moveCar(m, here.place, course, estimated: here.estimated)
        c.aim(m, follow, here.place, course, speed: here.speed ?? 0, route: r == nil ? cockpit.route.path : nil)
    }

    final class Line: MKPolyline { var colour = UIColor.white; var width: CGFloat = 5; var dashed = false }
    final class Pin: MKPointAnnotation { var symbol = ""; var colour = UIColor.white }

    @MainActor final class Coordinator: NSObject, @MainActor MKMapViewDelegate {
        var colour = TrackColour.speed
        var theme = Theme.night
        private var drawn = 0
        private var trackKey = ""
        private var routeKey = ""
        private var trackLines: [Line] = []
        private var routeItems: ([Line], [Pin]) = ([], [])
        private let car = Pin()
        private weak var carView: MKAnnotationView?
        private var radar: MKTileOverlay?
        private var radarAt = Date.distantPast
        private var heading = 0.0
        private var lastAim: (MapPortal.Follow, Date)?

        // MARK: Track

        private func shade(_ p: TrackPoint) -> UIColor {
            // From blue over yellow to red, also told apart by people who confuse red and green.
            let x: Double? = switch colour { case .speed: p.speed.map { $0 / 130 }; case .consumption: p.consumption.map { $0 / 14 }; case .altitude: p.altitude.map { $0 / 800 } }
            guard let x else { return UIColor(theme.accent) }
            let k = min(1, max(0, x)), stops: [(Double, Double, Double)] = [(0.25, 0.45, 0.95), (0.35, 0.80, 0.90), (0.98, 0.85, 0.35), (0.90, 0.25, 0.20)]
            let i = min(2, Int(k * 3)), f = k * 3 - Double(i), a = stops[i], b = stops[i + 1]
            return UIColor(red: a.0 + (b.0 - a.0) * f, green: a.1 + (b.1 - a.1) * f, blue: a.2 + (b.2 - a.2) * f, alpha: 1)
        }

        func drawTrack(_ m: MKMapView, _ t: [TrackPoint], reset: Int64) {
            let key = "\(reset)\(colour)\(theme.isDark)"
            if key != trackKey || t.count < drawn { m.removeOverlays(trackLines); trackLines = []; drawn = 0; trackKey = key }
            // In pieces of up to 8 points, each with one colour. Only finished pieces are drawn, the rest waits.
            while t.count - drawn > 1, t.count - drawn >= 8 || drawn == 0 || trackLines.count < 3 {
                let end = min(t.count, drawn + 8), piece = Array(t[max(0, drawn - 1)..<end])
                guard piece.count > 1 else { break }
                var c = piece.map(\.place.cl)
                let l = Line(coordinates: &c, count: c.count)
                l.colour = shade(piece[piece.count / 2])
                l.dashed = piece.contains(where: \.estimated)
                m.addOverlay(l, level: .aboveRoads)
                trackLines.append(l)
                drawn = end
            }
        }

        // MARK: Route and weather

        func drawRoute(_ m: MKMapView, _ path: RoutePath?, _ threats: [Threat], _ stops: [RouteModel.Stop], _ destination: Place?, _ c: Cockpit) {
            let key = path.map { p in "\(p.length)\(p.points.count)\(theme.isDark)" + threats.map { "\($0.kind)\(Int($0.from / 2000))\(Int($0.to / 2000))\($0.level)" }.joined() + stops.map(\.id).joined() } ?? ""
            guard key != routeKey else { return }
            routeKey = key
            m.removeOverlays(routeItems.0)
            m.removeAnnotations(routeItems.1)
            routeItems = ([], [])
            guard let path else { return }
            var all = path.points.map(\.cl)
            let base = Line(coordinates: &all, count: all.count)
            base.colour = UIColor(theme.accent); base.width = 7
            m.insertOverlay(base, at: 0, level: .aboveRoads)
            routeItems.0.append(base)
            for t in threats where t.to > t.from {
                var part = stride(from: t.from, through: t.to, by: 500).compactMap { path.point(at: $0)?.cl }
                guard part.count > 1 else { continue }
                let l = Line(coordinates: &part, count: part.count)
                l.colour = UIColor(theme.caution).withAlphaComponent(t.level > 1 ? 1 : 0.6); l.width = 9
                m.addOverlay(l, level: .aboveRoads)
                routeItems.0.append(l)
                let pin = Pin()
                pin.coordinate = part[part.count / 2]
                pin.title = t.kind.name(c.language, level: t.level) + " " + c.settings.clock(Date(timeIntervalSince1970: t.start))
                pin.symbol = t.kind.symbol; pin.colour = l.colour
                routeItems.1.append(pin)
            }
            for s in stops { let p = Pin(); p.coordinate = s.place.cl; p.title = s.name; p.symbol = "fuelpump.fill"; p.colour = UIColor(theme.accent); routeItems.1.append(p) }
            if let destination { let p = Pin(); p.coordinate = destination.coordinate.cl; p.title = destination.name; p.symbol = "flag.checkered"; p.colour = UIColor(theme.text); routeItems.1.append(p) }
            m.addAnnotations(routeItems.1)
        }

        /// The newest radar picture, renewed every ten minutes.
        func drawRadar(_ m: MKMapView, _ on: Bool) {
            guard on else { if let radar { m.removeOverlay(radar); self.radar = nil; radarAt = .distantPast }; return }
            guard Date().timeIntervalSince(radarAt) > 600 else { return }
            radarAt = Date()
            Task { [weak self, weak m] in
                struct Maps: Decodable { struct Radar: Decodable { struct Frame: Decodable { var path: String }; var past: [Frame] }; var host: String; var radar: Radar }
                guard let data = try? await URLSession.shared.data(from: URL(string: "https://api.rainviewer.com/public/weather-maps.json")!).0,
                      let maps = try? JSONDecoder().decode(Maps.self, from: data), let last = maps.radar.past.last, let self, let m else { return }
                let o = MKTileOverlay(urlTemplate: "\(maps.host)\(last.path)/256/{z}/{x}/{y}/2/1_1.png")
                o.maximumZ = 7
                if let old = radar { m.removeOverlay(old) }
                radar = o
                m.addOverlay(o, level: .aboveLabels)
            }
        }

        // MARK: Car and camera

        func moveCar(_ m: MKMapView, _ c: Coordinate, _ course: Double, estimated: Bool) {
            if car.symbol.isEmpty { car.symbol = "location.north.fill"; car.coordinate = c.cl; m.addAnnotation(car) }
            UIView.animate(withDuration: 1, delay: 0, options: [.curveLinear, .beginFromCurrentState]) { self.car.coordinate = c.cl }
            heading = course
            carView?.alpha = estimated ? 0.5 : 1
            carView?.transform = CGAffineTransform(rotationAngle: (course - m.camera.heading) * .pi / 180)
        }

        func aim(_ m: MKMapView, _ f: MapPortal.Follow, _ c: Coordinate, _ course: Double, speed: Double, route: RoutePath?) {
            let changed = lastAim?.0 != f
            // A hand on the map gets ten seconds.
            guard changed || Date().timeIntervalSince(lastAim?.1 ?? .distantPast) >= 1 else { return }
            lastAim = (f, Date())
            switch f {
            case .route:
                guard changed, let route else { return }
                let rect = route.points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1.cl), size: .init(width: 1, height: 1))) }
                m.camera.heading = 0
                m.setVisibleMapRect(rect, edgePadding: .init(top: 60, left: 60, bottom: 60, right: 90), animated: true)
            case .close, .wide:
                // Further out when faster, so that the view ahead lasts about the same time.
                let far = f == .close ? 1_800 + speed * 35 : 60_000
                let up = f == .close ? course : 0
                // The car sits low in the picture: what lies ahead matters more.
                let centre = f == .close ? c.moved(far * 0.13, towards: up) : c
                let camera = MKMapCamera(lookingAtCenter: centre.cl, fromDistance: far, pitch: 0, heading: up)
                UIView.animate(withDuration: changed ? 0.5 : 1, delay: 0, options: [.curveLinear, .beginFromCurrentState, .allowUserInteraction]) { m.camera = camera }
                carView?.transform = CGAffineTransform(rotationAngle: (course - up) * .pi / 180)
            }
        }

        // MARK: Drawing

        /// The car: an arrow with a dark edge, readable on any map.
        private var arrow: UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: 48, height: 52)).image { _ in
                let p = UIBezierPath()
                p.move(to: CGPoint(x: 24, y: 4)); p.addLine(to: CGPoint(x: 43, y: 47)); p.addLine(to: CGPoint(x: 24, y: 37)); p.addLine(to: CGPoint(x: 5, y: 47)); p.close()
                p.lineJoinStyle = .round; p.lineWidth = 6
                UIColor.black.setStroke(); p.stroke()
                p.lineWidth = 2; UIColor.white.setFill(); p.fill()
            }
        }

        func mapView(_ m: MKMapView, rendererFor o: any MKOverlay) -> MKOverlayRenderer {
            if let t = o as? MKTileOverlay { let r = MKTileOverlayRenderer(tileOverlay: t); r.alpha = 0.6; return r }
            guard let l = o as? Line else { return MKOverlayRenderer(overlay: o) }
            let r = MKPolylineRenderer(polyline: l)
            r.strokeColor = l.colour
            r.lineWidth = l.width
            r.lineCap = .round
            if l.dashed { r.lineDashPattern = [4, 9] }
            return r
        }

        func mapView(_ m: MKMapView, viewFor a: any MKAnnotation) -> MKAnnotationView? {
            guard let p = a as? Pin else { return nil }
            if p === car {
                let v = MKAnnotationView(annotation: a, reuseIdentifier: nil)
                v.image = arrow
                v.zPriority = .max
                v.displayPriority = .required
                carView = v
                return v
            }
            let v = MKMarkerAnnotationView(annotation: a, reuseIdentifier: nil)
            v.glyphImage = UIImage(systemName: p.symbol)
            v.markerTintColor = p.colour
            v.glyphTintColor = theme.isDark ? .black : .white
            v.titleVisibility = .visible
            v.displayPriority = .required
            return v
        }
    }
}
