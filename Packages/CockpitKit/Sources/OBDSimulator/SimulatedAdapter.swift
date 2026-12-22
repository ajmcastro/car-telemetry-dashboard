import Foundation
import OBDKit
import os

/// A pretend MX+ plugged into a simulated car. It answers the same text commands as the real one, so the
/// whole session code runs without hardware.
public final class SimulatedAdapter: AdapterLink {
    /// What can go wrong. Change it while a session runs.
    public struct Conditions: Sendable {
        public var ignition = true
        /// Swallow the next commands without answering.
        public var ignoreNext = 0
        /// Answer the next command this late, after the caller has given up.
        public var delayNext: Duration?
        /// Answer the next command with noise.
        public var garbageNext = false
        /// Stop answering for good while staying connected, as the real one did in the first car test.
        public var frozen = false
        /// Lose one piece of the next long answer.
        public var loseFrameNext = false
        /// Requests for more values than this get no answer, as in some older cars.
        public var maxPerRequest = 6
        public var latency: Duration = .milliseconds(30)
        public init() {}
    }

    private struct Shared: Sendable {
        var conditions: Conditions
        var sent: [String] = []
        var generation = 0
    }

    public let incoming: AsyncStream<Data>
    private let output: AsyncStream<Data>.Continuation
    private let shared: OSAllocatedUnfairLock<Shared>
    private let start: ContinuousClock.Instant
    public let car: SimulatedCar

    /// - Parameter elapsed: how long the drive has lasted already, to begin with a warm engine for example.
    public init(_ car: SimulatedCar.Kind = .petrol, _ conditions: Conditions = Conditions(), elapsed: Double = 0) {
        self.car = SimulatedCar(car)
        start = .now - .seconds(elapsed)
        shared = OSAllocatedUnfairLock(initialState: Shared(conditions: conditions))
        (incoming, output) = AsyncStream.makeStream()
    }

    public func change(_ edit: @Sendable (inout Conditions) -> Void) { shared.withLock { edit(&$0.conditions) } }
    /// Every command received, for tests.
    public var received: [String] { shared.withLock { $0.sent } }

    public func open() async throws {}
    public func close() { output.finish() }
    /// The adapter is pulled out of its socket.
    public func unplug() { output.finish() }

    public func send(_ command: AdapterCommand) {
        guard command.bytes.last == UInt8(ascii: "\r") else { return }
        let c = shared.withLock { s -> Conditions? in
            s.sent.append(command.text)
            let now = s.conditions
            if now.frozen { return nil }
            if s.conditions.ignoreNext > 0 { s.conditions.ignoreNext -= 1; return nil }
            s.conditions.delayNext = nil
            s.conditions.garbageNext = false
            if now.loseFrameNext, command.text.hasPrefix("01"), command.text.count > 6 { s.conditions.loseFrameNext = false }
            return now
        }
        guard let c else { return }
        let reply = c.garbageNext ? "4#0C\u{0}<<" : answer(command.text, c)
        Task { [output] in
            try? await Task.sleep(for: c.delayNext ?? c.latency)
            // In two pieces, because a real link splits answers anywhere.
            let bytes = Data((reply + "\r\r>").utf8)
            output.yield(bytes.prefix(3))
            output.yield(bytes.dropFirst(3))
        }
    }

    private func answer(_ text: String, _ c: Conditions) -> String {
        switch text {
        case "ATZ", "ATI": return "ELM327 v1.4b"
        case "STDI": return "OBDLink MX+ (simulated)"
        case "ATRV": return c.ignition ? "13.9V" : "12.4V"
        case "ATDPN": return car.longAddresses ? "A7" : "A6"
        case _ where text.hasPrefix("AT"): return "OK"
        default: break
        }
        guard c.ignition else { return "NO DATA" }
        let digits = Array(text)
        let request = stride(from: 0, to: digits.count - 1, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
        let t = (ContinuousClock.now - start) / .seconds(1)
        let answers = car.answers(request, at: t, maxPerRequest: c.maxPerRequest).map { car.frames($0.0, $0.1) }
        // Frames of several control units arrive mixed.
        var lines: [String] = []
        for i in 0..<(answers.map(\.count).max() ?? 0) { for a in answers where i < a.count { lines.append(a[i]) } }
        if c.loseFrameNext, lines.count > 2 { lines.remove(at: 1) }
        return lines.isEmpty ? "NO DATA" : lines.joined(separator: "\r")
    }
}
