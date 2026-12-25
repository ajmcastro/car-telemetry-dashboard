import Foundation

/// The conversation with the adapter: introduces itself, learns what the car offers, then asks for values in the
/// order the scheduler decides.
///
/// Swift note: an `actor` runs one piece of its code at a time, so its state needs no locks. Callers
/// `await` its functions.
public actor OBDSession {
    public enum State: Sendable, Equatable {
        case opening
        case identifying
        /// The adapter answers but the car doesn't, normally because the ignition is off.
        case waitingForCar
        case live
        case ended(String)
    }

    /// The reason given with `State.ended` when the adapter stopped answering.
    public static let adapterSilent = "adapter silent"

    public enum Event: Sendable, Equatable {
        case state(State)
        /// A question and its answer, word for word. `polling` marks the constant stream of live values.
        case exchange(command: String, reply: String, milliseconds: Int, polling: Bool)
        /// Values that arrived together, each named by its place in the car's answers.
        case readings([FieldID: Double])
        case car(CarDescription)
        /// Trouble codes, asked for with `requestCodes`.
        case codes([TroubleCode])
        case note(String)
    }

    public struct Timing: Sendable {
        public var answer: Duration = .seconds(2)
        /// The first request to the car can take long: the adapter tries every protocol.
        public var search: Duration = .seconds(15)
        public var carRetry: Duration = .seconds(2)
        /// Used after 30 tries: a parked car should be left to sleep.
        public var parkedRetry: Duration = .seconds(10)
        /// Silence that tells the adapter has really stopped talking.
        public var settle: Duration = .milliseconds(300)
        public init() {}
    }

    public enum Failure: Error, Equatable {
        case timeout(String)
        case linkLost
        /// Connected, but the adapter itself doesn't answer. Only a new connection, or replugging it, can help.
        case adapterSilent
        /// The car answers, but offers nothing the plan wants.
        case nothingToAsk
    }

    public nonisolated let events: AsyncStream<Event>
    private let continuation: AsyncStream<Event>.Continuation
    private let link: any AdapterLink
    private let timing: Timing
    private let plan: @Sendable (CarDescription) -> [PollItem]
    /// Protocol number of last time, which saves about 5 s of searching.
    private let protocolHint: String?

    private var car = CarDescription()
    private var scheduler = PollScheduler()
    private var focus: (@Sendable (CarDescription) -> [PollItem])?

    private var buffer = Data()
    private var pending: (id: Int, reply: CheckedContinuation<AdapterReply, any Error>)?
    private var nextID = 0
    private var lost = false
    /// One clock for the whole session: the scheduler compares times from before and after an interruption.
    private let zero = ContinuousClock.now
    private var elapsed: Double { (ContinuousClock.now - zero) / .seconds(1) }

    /// - Parameter plan: chooses what to ask for, once the car has said what it supports.
    public init(link: any AdapterLink, protocolHint: String? = nil, timing: Timing = Timing(),
                plan: @escaping @Sendable (CarDescription) -> [PollItem]) {
        self.link = link
        self.protocolHint = protocolHint
        self.timing = timing
        self.plan = plan
        (events, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(2000))
    }

    /// Changes what is asked for while running, for example when another page is shown.
    public func setPlan(_ plan: @escaping @Sendable (CarDescription) -> [PollItem]) {
        focus = plan
        if !scheduler.isEmpty { scheduler.replace(plan(car)) }
    }

    /// Asks the car for its trouble codes at the next free moment. Reading only: nothing in this app can clear them.
    public func requestCodes() { wantsCodes = true }
    private var wantsCodes = false

    private func readCodes() async throws {
        wantsCodes = false
        var found: [TroubleCode] = []
        for kind in TroubleCode.Kind.allCases {
            // A mode that a car doesn't know is answered with nothing, which is no reason to stop.
            guard let reply = try? await ask(kind.rawValue) else { await settle(); continue }
            found += reply.messages.flatMap { TroubleCode.decode($0.payload, kind) }
        }
        var seen: Set<TroubleCode> = []
        continuation.yield(.codes(found.filter { seen.insert($0).inserted }))
    }

    /// Values per request the car has proved to accept, and PIDs that stopped answering.
    public var pollingState: (packing: Int, slowed: [UInt8]) { (scheduler.packing, scheduler.slowed) }

    /// Runs until the link is lost or the task is cancelled. One use per session.
    public func run() async {
        continuation.yield(.state(.opening))
        var reason = "stopped"
        do {
            try await link.open()
            let reader = Task { [weak self, incoming = link.incoming] in
                for await data in incoming { await self?.receive(data) }
                await self?.linkEnded()
            }
            defer { reader.cancel() }
            try await identify()
            while !Task.isCancelled {
                try await findCar()
                try await poll()
            }
        } catch is CancellationError {
        } catch Failure.linkLost {
            reason = "link lost"
        } catch Failure.adapterSilent {
            reason = Self.adapterSilent
        } catch {
            reason = "\(error)"
        }
        link.close()
        continuation.yield(.state(.ended(reason)))
        continuation.finish()
    }

    // MARK: Steps

    private func identify() async throws {
        continuation.yield(.state(.identifying))
        await settle()
        // The first command may be swallowed by an adapter waking from sleep, so it gets two tries.
        do { _ = try await ask("ATZ") } catch Failure.timeout {
            do { _ = try await ask("ATZ") } catch Failure.timeout { throw Failure.adapterSilent }
        }
        for c in ["ATE0", "ATL0", "ATS0", "ATH1", "ATI", "STDI", "STI", "ATRV"] { _ = try await ask(c) }
        let hinted = protocolHint.flatMap { try? AdapterCommand("ATSPA\($0)") }
        if let hinted { _ = try await ask(hinted) } else { _ = try await ask("ATSP0") }
    }

    /// Waits for the car and asks what it supports. Also runs after the ignition was off, because some control
    /// units wake up later than others.
    private func findCar() async throws {
        var tries = 0
        while true {
            try Task.checkCancellation()
            do {
                if try await discover() {
                    let items = (focus ?? plan)(car)
                    if scheduler.isEmpty { scheduler = PollScheduler(items) } else { scheduler.replace(items); scheduler.forgetMisses() }
                    guard !scheduler.isEmpty else { throw Failure.nothingToAsk }
                    continuation.yield(.car(car))
                    continuation.yield(.state(.live))
                    return
                }
            } catch Failure.timeout {
                await settle()
                try await checkAdapter()
            }
            continuation.yield(.state(.waitingForCar))
            tries += 1
            try await Task.sleep(for: tries < 30 ? timing.carRetry : timing.parkedRetry)
        }
    }

    private func discover() async throws -> Bool {
        var base: UInt8 = 0
        while true {
            var more = false
            var answered = false
            for m in try await ask(.live([base]), timeout: base == 0 ? timing.search : nil).messages {
                guard m.payload.starts(with: [0x41, base]) else { continue }
                answered = true
                let found = SupportedPIDs.decode(base: base, m.payload.dropFirst(2))
                // The last bit of each block only says that another block exists.
                car.units[m.ecu, default: []].formUnion(found.filter { $0 % 0x20 != 0 })
                more = more || found.contains(base &+ 0x20)
            }
            // Only an answer given now counts: what the car supported before the ignition went off is no sign of life.
            if base == 0, !answered { return false }
            guard more, base < 0xE0 else { break }
            base += 0x20
        }
        car.protocolNumber = try await ask("ATDPN").text.filter { $0 != "A" }
        if car.vin == nil { car.vin = Self.vin(try await ask(.vin).messages) }
        if car.fuelType == nil, let unit = car.owner(of: 0x51) {
            let answer = try await ask(.live([0x51])).messages.first { $0.ecu == unit && $0.payload.starts(with: [0x41, 0x51]) }
            car.fuelType = answer.flatMap { $0.payload.count > 2 ? Int($0.payload[2]) : nil }
        }
        return true
    }

    static func vin(_ messages: [CANMessage]) -> String? {
        for m in messages.sorted(by: { $0.ecu < $1.ecu }) where m.payload.starts(with: [0x49, 0x02]) {
            let text = String(decoding: m.payload.dropFirst(2).filter { $0 > 0x20 && $0 < 0x7F }, as: UTF8.self)
            if text.count == 17 { return text }
        }
        return nil
    }

    /// Asks for what the scheduler wants. Returns when the car goes silent.
    private func poll() async throws {
        var misses = 0
        var silences = 0
        while true {
            try Task.checkCancellation()
            if wantsCodes { try await readCodes() }
            // Nothing left to ask can only happen with a plan of single questions.
            let pids = scheduler.next(at: elapsed)
            guard !pids.isEmpty else { try await Task.sleep(for: .milliseconds(100)); continue }
            var lengths: [UInt8: Int] = [:]
            do {
                let reply = try await ask(.live(pids), polling: true)
                silences = 0
                var readings: [FieldID: Double] = [:]
                for m in reply.messages {
                    guard let parts = Self.split(m.payload, asked: pids, length: { scheduler.length(of: $0) }) else { continue }
                    for (pid, data) in parts where car.owner(of: pid) == m.ecu {
                        lengths[pid] = data.count
                        readings.merge(PIDTable.decode(pid, data)) { $1 }
                    }
                }
                if !readings.isEmpty { continuation.yield(.readings(readings)) }
            } catch Failure.timeout {
                silences += 1
                await settle()
                if silences == 2 { try await checkAdapter() }
            }
            scheduler.record(asked: pids, lengths: lengths, at: elapsed)
            misses = lengths.isEmpty ? misses + 1 : 0
            if misses >= 5 {
                scheduler.forgetMisses()
                continuation.yield(.note("no usable answer 5 times in a row"))
                return
            }
        }
    }

    /// Takes a shared answer apart. Any surprise rejects all of it: a wrong cut would turn into wrong numbers.
    static func split(_ payload: [UInt8], asked: [UInt8], length: (UInt8) -> Int?) -> [(UInt8, [UInt8])]? {
        guard payload.count > 2, payload[0] == 0x41 else { return nil }
        if asked.count == 1 { return payload[1] == asked[0] ? [(asked[0], Array(payload[2...]))] : nil }
        var parts: [(UInt8, [UInt8])] = []
        var at = 1
        while at < payload.count {
            let pid = payload[at]
            guard asked.contains(pid), !parts.contains(where: { $0.0 == pid }), let n = length(pid), at + 1 + n <= payload.count else { return nil }
            parts.append((pid, Array(payload[(at + 1)..<(at + 1 + n)])))
            at += 1 + n
        }
        return parts
    }

    /// A silent car and a silent adapter look the same from a missing answer. Asking the adapter for its name
    /// tells them apart, because that question never reaches the car.
    private func checkAdapter() async throws {
        for _ in 0..<2 {
            do {
                _ = try await ask("ATI")
                return
            } catch Failure.timeout {
                await settle()
            }
        }
        throw Failure.adapterSilent
    }

    // MARK: One question at a time

    private func ask(_ text: String) async throws -> AdapterReply { try await ask(AdapterCommand(text)) }

    private func ask(_ command: AdapterCommand, timeout: Duration? = nil, polling: Bool = false) async throws -> AdapterReply {
        guard !lost else { throw Failure.linkLost }
        nextID += 1
        let id = nextID
        let limit = timeout ?? timing.answer
        buffer.removeAll()
        let start = ContinuousClock.now
        let timer = Task {
            try await Task.sleep(for: limit)
            self.fail(id, Failure.timeout(command.text))
        }
        defer { timer.cancel() }
        do {
            let reply = try await withCheckedThrowingContinuation { c in
                pending = (id, c)
                link.send(command)
            }
            report(command, reply.text, since: start, polling)
            return reply
        } catch {
            // What did arrive, and whether the question left at all, are the clues to why.
            let partial = String(decoding: buffer.prefix(80), as: UTF8.self).split(whereSeparator: \.isNewline).joined(separator: " | ")
            report(command, "<\(error)> received \"\(partial)\", unsent \(link.unsentBytes)", since: start, false)
            throw error
        }
    }

    private func report(_ c: AdapterCommand, _ reply: String, since start: ContinuousClock.Instant, _ polling: Bool) {
        let ms = Int((ContinuousClock.now - start) / .milliseconds(1))
        // The VIN identifies the owner, so not even its raw bytes leave this class in a report.
        let reply = c == .vin ? "<vehicle id>" : reply
        continuation.yield(.exchange(command: c.text, reply: reply, milliseconds: ms, polling: polling))
    }

    /// Stops the adapter and waits for quiet, so a late answer is never taken for the next one.
    private func settle() async {
        link.send(.interrupt)
        var seen = -1
        while seen != buffer.count, !Task.isCancelled {
            seen = buffer.count
            try? await Task.sleep(for: timing.settle)
        }
        buffer.removeAll()
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        guard let waiting = pending, let end = buffer.firstIndex(of: UInt8(ascii: ">")) else { return }
        let text = String(decoding: buffer[..<end], as: UTF8.self)
        buffer.removeAll()
        pending = nil
        waiting.reply.resume(returning: AdapterReply(text: text))
    }

    private func fail(_ id: Int, _ error: any Error) {
        guard let waiting = pending, waiting.id == id else { return }
        pending = nil
        waiting.reply.resume(throwing: error)
    }

    private func linkEnded() {
        lost = true
        if let id = pending?.id { fail(id, Failure.linkLost) }
    }
}
