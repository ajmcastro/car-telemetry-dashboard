import Foundation

/// A PID to keep asking for.
public struct PollItem: Sendable, Equatable {
    public let pid: UInt8
    /// Wanted seconds between answers. `nil` means once is enough.
    public var interval: Double?
    /// Never asked less often, whatever happens: alerts depend on it.
    public var essential: Bool

    public init(_ pid: UInt8, every interval: Double?, essential: Bool = false) {
        self.pid = pid; self.interval = interval; self.essential = essential
    }
}

/// Decides what to ask next: the value that is most overdue, with others that are nearly due in the same request.
///
/// It knows nothing about clocks or adapters. Time comes in as a number, so tests need no waiting.
///
/// Values of a shared answer are only found by knowing how long each one is. That is learned instead of
/// assumed: every PID is asked alone first, and shares a request only when its length is known.
public struct PollScheduler: Sendable {
    private struct Entry {
        var item: PollItem
        var last: Double?
        var waitingSince: Double?
        var length: Int?
        var misses = 0
        /// The car left it out of shared answers, so it is asked alone.
        var alone = false
        var slowdown = 1.0
        var done = false

        func overdue(_ now: Double) -> Double {
            guard !done else { return 0 }
            // Never asked: urgent, but not at the price of the fast values, which reach the same after 0.3 s. It grows
            // while waiting, or a slow car would never get to it.
            guard let last else { return 3 + 0.3 * (now - (waitingSince ?? now)) }
            return (now - last) / ((item.interval ?? 5) * slowdown)
        }
    }

    private var entries: [Entry] = []
    /// Values per request. Starts at the standard's limit and falls if the car can't do it.
    public private(set) var packing: Int
    private var packFailed = false
    private var confirmedPackFailures = 0
    /// Keeps an answer short enough that one lost piece costs little.
    private let maxAnswerBytes = 40
    /// Share of its interval after which a value may travel along with a more urgent one. At 20 requests per second,
    /// 0.4 gave the best rates of all settings tried, because one more value costs far less than one more request.
    private let joinAt = 0.4

    public init(_ items: [PollItem] = [], packing: Int = 6) {
        self.packing = packing
        replace(items)
    }

    /// Changes what is wanted, keeping what was learned about each PID.
    public mutating func replace(_ items: [PollItem]) {
        let old = Dictionary(entries.map { ($0.item.pid, $0) }, uniquingKeysWith: { a, _ in a })
        entries = items.map { item in
            guard var e = old[item.pid] else { return Entry(item: item) }
            e.item = item
            if item.interval != nil { e.done = false }
            return e
        }
    }

    public var isEmpty: Bool { entries.isEmpty }
    /// PIDs asked less often because they stopped answering.
    public var slowed: [UInt8] { entries.filter { $0.slowdown > 1 }.map(\.item.pid) }
    public func length(of pid: UInt8) -> Int? { entries.first { $0.item.pid == pid }?.length }

    public func next(at now: Double) -> [UInt8] {
        // `enumerated` keeps the plan's order between equals: the most important come first.
        let order = entries.enumerated().map { (i: $0.offset, e: $0.element, due: $0.element.overdue(now)) }
            .filter { !$0.e.done }
            .sorted { $0.due != $1.due ? $0.due > $1.due : $0.i < $1.i }
        guard let first = order.first else { return [] }
        guard packing > 1, !packFailed, !first.e.alone, var bytes = first.e.length.map({ $0 + 2 }) else { return [first.e.item.pid] }
        var pids = [first.e.item.pid]
        for (_, e, due) in order.dropFirst() where pids.count < packing && due >= joinAt && !e.alone {
            guard let n = e.length, bytes + n + 1 <= maxAnswerBytes else { continue }
            pids.append(e.item.pid)
            bytes += n + 1
        }
        return pids
    }

    /// - Parameter lengths: data bytes of each PID that was answered.
    public mutating func record(asked: [UInt8], lengths: [UInt8: Int], at now: Double) {
        for i in entries.indices where entries[i].waitingSince == nil { entries[i].waitingSince = now }
        let shared = asked.count > 1
        if shared {
            if lengths.isEmpty { packFailed = true } else { confirmedPackFailures = 0 }
        } else if packFailed {
            // The shared request failed. Only if a single one works right after was sharing to blame.
            packFailed = false
            if !lengths.isEmpty { confirmedPackFailures += 1 }
            if confirmedPackFailures >= 3 {
                confirmedPackFailures = 0
                packing = max(1, packing / 2)
            }
        }
        for i in entries.indices where asked.contains(entries[i].item.pid) {
            if let n = lengths[entries[i].item.pid] {
                if !shared { entries[i].length = n }
                entries[i].misses = 0
                entries[i].slowdown = 1
                entries[i].done = entries[i].item.interval == nil
            } else if !(shared && lengths.isEmpty) {
                entries[i].misses += 1
                if entries[i].misses >= 3 {
                    entries[i].misses = 0
                    if shared { entries[i].alone = true }
                    else if !entries[i].item.essential { entries[i].slowdown = min(entries[i].slowdown * 4, 64) }
                }
            }
            // A failed shared request leaves its values overdue, so they come up again at once.
            if !(shared && lengths.isEmpty) { entries[i].last = now }
        }
    }

    /// The car went silent as a whole. That says nothing about single values.
    public mutating func forgetMisses() {
        packFailed = false
        for i in entries.indices { entries[i].misses = 0; entries[i].slowdown = 1 }
    }
}
