import Foundation

/// How long to wait before the next session. Quick at first, because most stalls end with the first new connection.
/// An adapter that stays silent gets longer and longer pauses: a drive on 25 December 2026 showed that asking every few
/// seconds for a minute didn't wake it, and constant asking may keep it from recovering.
public struct RetryLadder: Sendable, Equatable {
    /// Sessions in a row that ended with a silent adapter.
    public private(set) var silent = 0
    /// Only pulling the plug has helped once this is true.
    public var isStuck: Bool { silent >= 4 }

    public init() {}

    public mutating func ended(adapterSilent: Bool) { if adapterSilent { silent += 1 } }
    public mutating func answered() { silent = 0 }

    public var pause: Duration { silent < 4 ? .seconds(2) : silent < 8 ? .seconds(12) : .seconds(30) }
}
