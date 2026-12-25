import Foundation

public struct Coordinate: Codable, Sendable, Hashable {
    public var latitude: Double
    public var longitude: Double
    public init(_ latitude: Double, _ longitude: Double) { self.latitude = latitude; self.longitude = longitude }

    static let earthRadius = 6_371_000.0

    /// Metres along the surface.
    public func distance(to b: Coordinate) -> Double {
        let (p, q) = (latitude * .pi / 180, b.latitude * .pi / 180)
        let (dp, dl) = (q - p, (b.longitude - longitude) * .pi / 180)
        let h = sin(dp / 2) * sin(dp / 2) + cos(p) * cos(q) * sin(dl / 2) * sin(dl / 2)
        return 2 * Self.earthRadius * asin(min(1, sqrt(h)))
    }

    /// Degrees clockwise from north.
    public func bearing(to b: Coordinate) -> Double {
        let (p, q, dl) = (latitude * .pi / 180, b.latitude * .pi / 180, (b.longitude - longitude) * .pi / 180)
        return Angle.wrap(atan2(sin(dl) * cos(q), cos(p) * sin(q) - sin(p) * cos(q) * cos(dl)) * 180 / .pi)
    }

    public func moved(_ metres: Double, towards bearing: Double) -> Coordinate {
        let (p, l, t, d) = (latitude * .pi / 180, longitude * .pi / 180, bearing * .pi / 180, metres / Self.earthRadius)
        let q = asin(sin(p) * cos(d) + cos(p) * sin(d) * cos(t))
        let m = l + atan2(sin(t) * sin(d) * cos(p), cos(d) - sin(p) * sin(q))
        return Coordinate(q * 180 / .pi, m * 180 / .pi)
    }
}

public enum Angle {
    /// Into 0..<360.
    public static func wrap(_ degrees: Double) -> Double { let r = degrees.truncatingRemainder(dividingBy: 360); return r < 0 ? r + 360 : r }
    /// Shortest turn from `a` to `b`, −180...180.
    public static func difference(_ a: Double, _ b: Double) -> Double { let d = wrap(b - a); return d > 180 ? d - 360 : d }
}

/// A line of points with the distance to each, so that "34 km ahead" can be turned into a place.
public struct RoutePath: Sendable, Equatable {
    public let points: [Coordinate]
    /// Metres from the start to each point.
    public let along: [Double]
    public var length: Double { along.last ?? 0 }

    public init(_ points: [Coordinate]) {
        self.points = points
        var sum = 0.0
        var list: [Double] = points.isEmpty ? [] : [0]
        for (a, b) in zip(points, points.dropFirst()) { sum += a.distance(to: b); list.append(sum) }
        along = list
    }

    private func segment(_ metres: Double) -> (Int, Double)? {
        guard points.count > 1 else { return nil }
        var (low, high) = (0, along.count - 1)
        while high - low > 1 { let mid = (low + high) / 2; if along[mid] <= metres { low = mid } else { high = mid } }
        let span = along[low + 1] - along[low]
        return (low, span > 0 ? min(1, max(0, (metres - along[low]) / span)) : 0)
    }

    public func point(at metres: Double) -> Coordinate? {
        guard let (i, k) = segment(metres) else { return points.first }
        let (a, b) = (points[i], points[i + 1])
        return Coordinate(a.latitude + (b.latitude - a.latitude) * k, a.longitude + (b.longitude - a.longitude) * k)
    }

    /// Direction of travel, taken over a kilometre so that one bend doesn't decide it.
    public func bearing(at metres: Double) -> Double? {
        guard length > 0, let a = point(at: max(0, metres - 500)), let b = point(at: min(length, metres + 500)) else { return nil }
        return a.bearing(to: b)
    }

    /// Where on the route a position is, and how far from it.
    /// - Parameter near: metres along the route where it was last. Routes that cross themselves need it.
    public func locate(_ c: Coordinate, near: Double? = nil) -> (along: Double, offset: Double)? {
        guard points.count > 1 else { return nil }
        let k = cos(c.latitude * .pi / 180)
        var best: (Double, Double, Double)?
        for i in 0..<(points.count - 1) {
            if let near, along[i + 1] < near - 2_000 || along[i] > near + 10_000 { continue }
            let (a, b) = (points[i], points[i + 1])
            // Flat geometry is exact enough within one segment.
            let (bx, by) = ((b.longitude - a.longitude) * k, b.latitude - a.latitude)
            let (cx, cy) = ((c.longitude - a.longitude) * k, c.latitude - a.latitude)
            let l = bx * bx + by * by
            let t = l > 0 ? min(1, max(0, (cx * bx + cy * by) / l)) : 0
            let (dx, dy) = (cx - t * bx, cy - t * by)
            let offset = sqrt(dx * dx + dy * dy) * .pi / 180 * Coordinate.earthRadius
            let here = along[i] + t * (along[i + 1] - along[i])
            let cost = offset + (near.map { abs(here - $0) * 0.01 } ?? 0)
            if cost < best?.2 ?? .infinity { best = (here, offset, cost) }
        }
        return best.map { ($0.0, $0.1) } ?? (near == nil ? nil : locate(c))
    }
}
