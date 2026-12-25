import Foundation
import Testing
@testable import PositionLink

@Suite(.timeLimit(.minutes(1))) struct PositionLinkTests {
    static let code = PairingCode("ABCD-efgh")!

    // Made-up position in the sea.
    static func fix(_ i: Int) -> PositionFix {
        PositionFix(time: Double(i), latitude: 40, longitude: -20, accuracy: 5, speed: 30, course: 90)
    }

    @Test func framingSurvivesAnySplit() throws {
        let all = try [LinkMessage.hello(name: "a\nb", version: 2), .fix(Self.fix(1)), .alive(time: 3), .time(asked: 1, mine: 2)]
        let bytes = try all.map(LinkFraming.encode).reduce(Data(), +)
        for size in [1, 7, 1000] {
            var f = LinkFraming(); var out: [LinkMessage] = []
            for s in stride(from: 0, to: bytes.count, by: size) { out += try f.append(bytes[s..<min(s + size, bytes.count)]) }
            #expect(out == all)
        }
    }

    @Test func framingRejectsForeignData() {
        var f = LinkFraming()
        #expect(throws: (any Error).self) { try f.append(Data("GET / HTTP/1.1\r\n".utf8)) }
        var g = LinkFraming()
        #expect(throws: (any Error).self) { try g.append(Data(repeating: 65, count: 20_000)) }
    }

    /// Positions arrive, and arrive again after the iPad's side disappears and comes back.
    @Test func deliversAndReconnects() async {
        let port: UInt16 = 52781
        let sender = PositionSender(name: "phone", code: Self.code, target: .address("127.0.0.1", port: port), loopbackOnly: true, silenceLimit: 1)
        sender.start()
        let feeder = Task { var i = 0; while !Task.isCancelled { sender.send(Self.fix(i)); i += 1; try? await Task.sleep(for: .milliseconds(20)) } }
        defer { feeder.cancel(); sender.stop() }
        for _ in 0..<2 {
            let receiver = PositionReceiver(name: nil, code: Self.code, port: port, loopbackOnly: true, silenceLimit: 1)
            receiver.start()
            var named = false, fixes = 0
            for await e in receiver.events {
                if e == .connected("phone") { named = true }
                if case .fix(let f) = e { fixes += 1; #expect(f.latitude == 40 && f.speed == 30) }
                if fixes == 10 { break }
            }
            #expect(named)
            receiver.stop()
        }
    }

    /// With no positions to send, the heartbeat alone keeps the link up.
    @Test func quietLinkStaysUp() async throws {
        let port: UInt16 = 52782
        let receiver = PositionReceiver(name: nil, code: Self.code, port: port, loopbackOnly: true, silenceLimit: 0.6)
        receiver.start()
        let sender = PositionSender(name: "phone", code: Self.code, target: .address("127.0.0.1", port: port), loopbackOnly: true, silenceLimit: 0.6)
        sender.start()
        defer { sender.stop() }
        Task { try? await Task.sleep(for: .seconds(2)); receiver.stop() }
        var log: [PositionReceiver.Event] = []
        for await e in receiver.events {
            log.append(e)
            if case .disconnected = e { break }
        }
        #expect(log.last == .disconnected("stopped"))
    }

    @Test func codesAreForgivingButExact() {
        #expect(Self.code.text == "ABCDEFGH" && Self.code.pretty == "ABCD EFGH")
        #expect(PairingCode("ABCD") == nil && PairingCode("ABCDEFG0") == nil)
        #expect(PairingCode.random() != PairingCode.random())
    }

    /// The done-when of M4: an iPhone sends nothing to an iPad it isn't paired with, and is told why.
    @Test func anotherCodeGetsNothing() async {
        let port: UInt16 = 52783
        let receiver = PositionReceiver(name: nil, code: PairingCode("ZZZZZZZZ")!, port: port, loopbackOnly: true, silenceLimit: 1)
        receiver.start()
        let sender = PositionSender(name: "phone", code: Self.code, target: .address("127.0.0.1", port: port), loopbackOnly: true, silenceLimit: 1)
        sender.start()
        let feeder = Task { while !Task.isCancelled { sender.send(Self.fix(1)); try? await Task.sleep(for: .milliseconds(20)) } }
        Task { try? await Task.sleep(for: .seconds(3)); sender.stop(); receiver.stop(); receiver.finish(); sender.finish() }
        var refused = false, heard: [PositionReceiver.Event] = []
        for await e in sender.events { if case .refused = e { refused = true }; if case .connected = e { Issue.record("connected without the code") } }
        var told = false
        for await e in receiver.events { switch e { case .listening: break; case .refused: told = true; default: heard.append(e) } }
        feeder.cancel()
        #expect(refused && told && heard.isEmpty, "\(heard)")
    }

    @Test func correctsTheClock() {
        var c = ClockOffset()
        // The phone is 5 s ahead. Slow answers with uneven ways must not disturb a quick one.
        c.add(asked: 100, theirs: 105.01, answered: 100.02)
        c.add(asked: 102, theirs: 107.9, answered: 103)
        #expect(abs(c.value - 5) < 0.001)
    }
}
