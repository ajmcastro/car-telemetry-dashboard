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
        /// Trouble codes as the car sends them, two bytes each: 0x0133 is P0133.
        public var storedCodes: [UInt16] = []
        public var pendingCodes: [UInt16] = []
        /// Data bytes to answer for a PID whatever the drive does, such as an overheated engine.
        public var fixed: [UInt8: [UInt8]] = [:]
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
        case "STI": return "STN2255 v5.13.1"
        case "ATRV": return c.ignition ? "13.9V" : "12.4V"
        case "ATDPN": return car.longAddresses ? "A7" : "A6"
        case _ where text.hasPrefix("AT"): return "OK"
        default: break
        }
        guard c.ignition else { return "NO DATA" }
        let digits = Array(text)
        let request = stride(from: 0, to: digits.count - 1, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
        let t = (ContinuousClock.now - start) / .seconds(1)
        if let mode = request.first, [0x03, 0x07, 0x0A].contains(mode) {
            let codes = mode == 0x07 ? c.pendingCodes : c.storedCodes
            let payload = [mode + 0x40, UInt8(codes.count)] + codes.flatMap { [UInt8($0 >> 8), UInt8($0 & 255)] }
            return car.frames(car.units[0].address, payload).joined(separator: "\r")
        }
        let answers = car.answers(request, at: t, maxPerRequest: c.maxPerRequest, fixed: c.fixed).map { car.frames($0.0, $0.1) }
        // Frames of several control units arrive mixed.
        var lines: [String] = []
        for i in 0..<(answers.map(\.count).max() ?? 0) { for a in answers where i < a.count { lines.append(a[i]) } }
        if c.loseFrameNext, lines.count > 2 { lines.remove(at: 1) }
        return lines.isEmpty ? "NO DATA" : lines.joined(separator: "\r")
    }
}
