import Foundation

/// Moves a needle smoothly towards the last reading. It never passes it: a glide past the real value would show a
/// number the car never gave.
public struct Needle: Sendable {
    public private(set) var shown: Double?
    private var last: Double?
    /// Seconds in which about two thirds of the way is covered.
    let ease: Double

    public init(ease: Double = 0.09) { self.ease = ease }

    /// - Parameter now: seconds on a clock that never jumps.
    public mutating func move(to target: Double?, at now: Double) -> Double? {
        defer { last = now }
        guard let target else { shown = nil; return nil }
        guard let from = shown, let last, now > last, now - last < 1 else { shown = shown == nil || last.map { now - $0 >= 1 } ?? true ? target : shown; return shown }
        shown = target + (from - target) * exp(-(now - last) / ease)
        return shown
    }
}
