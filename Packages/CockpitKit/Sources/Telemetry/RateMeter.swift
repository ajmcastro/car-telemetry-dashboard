import Foundation

/// How often something arrives, and the longest it has stayed away.
public struct RateMeter: Sendable {
    public private(set) var count = 0
    public private(set) var longestGap: TimeInterval = 0
    public private(set) var last: TimeInterval?
    private var recent: [TimeInterval] = []
    private let window: TimeInterval

    /// - Parameter window: seconds over which the rate is averaged.
    public init(window: TimeInterval = 5) { self.window = window }

    /// - Parameter now: seconds on any clock that never jumps.
    public mutating func add(at now: TimeInterval) {
        if let last { longestGap = max(longestGap, now - last) }
        last = now
        count += 1
        recent.append(now)
        recent.removeAll { now - $0 > window }
    }

    /// Several at once, such as the values of one answer.
    public mutating func add(_ n: Int, at now: TimeInterval) { for _ in 0..<n { add(at: now) } }

    /// Arrivals per second at `now`; falls to zero when they stop.
    public func rate(at now: TimeInterval) -> Double {
        let inside = recent.filter { now - $0 <= window }
        guard let first = inside.first, inside.count > 1 else { return 0 }
        return Double(inside.count - 1) / max(now - first, .ulpOfOne)
    }

    public func age(at now: TimeInterval) -> TimeInterval? { last.map { now - $0 } }

    /// Longest silence, counting one still going on.
    public func longestGap(at now: TimeInterval) -> TimeInterval { max(longestGap, age(at: now) ?? 0) }
}
