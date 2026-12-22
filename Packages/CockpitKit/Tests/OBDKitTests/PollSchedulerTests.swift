import Testing
@testable import OBDKit

@Suite struct PollSchedulerTests {
    /// Plays a car that answers `perSecond` requests, and counts how often each value arrived.
    static func play(_ s: inout PollScheduler, seconds: Double, perSecond: Double = 20, lengths: [UInt8: Int],
                     maxPerRequest: Int = 6, watch: ([UInt8]) -> Void = { _ in }) -> [UInt8: Int] {
        var count: [UInt8: Int] = [:]
        var t = 0.0
        while t < seconds {
            let asked = s.next(at: t)
            watch(asked)
            t += 1 / perSecond
            let got = asked.count > maxPerRequest ? [:] : lengths.filter { asked.contains($0.key) }
            for pid in got.keys { count[pid, default: 0] += 1 }
            s.record(asked: asked, lengths: got, at: t)
        }
        return count
    }

    static let fast: [UInt8] = [0x0D, 0x0C, 0xA4, 0x49, 0x62]
    static let page: [UInt8] = [0x04, 0x10, 0x0B, 0x11, 0x0E, 0x34, 0x5E]
    static let slow: [UInt8] = Array(0x70...0x87)
    static var items: [PollItem] {
        fast.map { PollItem($0, every: 0.1, essential: true) } + page.map { PollItem($0, every: 1) } + slow.map { PollItem($0, every: 5) } + [PollItem(0x63, every: nil)]
    }
    static var lengths: [UInt8: Int] { Dictionary(uniqueKeysWithValues: (fast + page + slow + [0x63]).map { ($0, 2) }) }

    @Test func sharesTheLinkAsPlanned() {
        var s = PollScheduler(Self.items)
        let n = Self.play(&s, seconds: 60, lengths: Self.lengths)
        for p in Self.fast { #expect(n[p]! >= 9 * 60, "\(p): \(n[p]!)") }
        for p in Self.page { #expect(n[p]! >= 60, "\(p): \(n[p]!)") }
        for p in Self.slow { #expect(n[p]! >= 12, "\(p): \(n[p]!)") }
        #expect(n[0x63] == 1)
    }

    /// Meeting many values for the first time must not freeze the needles.
    @Test func fastValuesFlowFromTheStart() {
        var s = PollScheduler(Self.items)
        var request = 0, last = 0, gap = 0
        _ = Self.play(&s, seconds: 10, lengths: Self.lengths) { request += 1; if $0.contains(0x0C) { gap = max(gap, request - last); last = request } }
        #expect(gap <= 10)  // half a second
    }

    /// Without shared requests everything still gets its turn, only less often.
    @Test func nothingStarvesOneByOne() {
        var s = PollScheduler(Self.items, packing: 1)
        let n = Self.play(&s, seconds: 60, perSecond: 16, lengths: Self.lengths) { #expect($0.count == 1) }
        // 62 answers per second are wanted and 16 are possible, so everything gets about a quarter of its share.
        for p in Self.slow { #expect(n[p, default: 0] >= 3) }
        for p in Self.page { #expect(n[p, default: 0] >= 12) }
        for p in Self.fast { #expect(n[p, default: 0] >= 100) }
    }

    @Test func asksAloneUntilTheLengthIsKnown() {
        var s = PollScheduler(Self.items)
        var known: Set<UInt8> = []
        _ = Self.play(&s, seconds: 5, lengths: Self.lengths) { asked in
            if asked.count > 1 { #expect(known.isSuperset(of: asked)) } else { known.formUnion(asked) }
        }
    }

    @Test func findsTheLimitOfTheCar() {
        var s = PollScheduler(Self.items)
        let n = Self.play(&s, seconds: 60, lengths: Self.lengths, maxPerRequest: 3)
        #expect(s.packing == 3)
        #expect(n[0x0C]! > 200)
    }

    /// The ignition going off makes every request fail. That must not be taken for a limit of the car.
    @Test func silenceIsNotALimit() {
        var s = PollScheduler(Self.items)
        _ = Self.play(&s, seconds: 5, lengths: Self.lengths)
        _ = Self.play(&s, seconds: 5, lengths: [:])
        #expect(s.packing == 6)
    }

    @Test func deadValuesAreAskedLessOftenButNotTheEssentialOnes() {
        var s = PollScheduler(Self.items)
        var lengths = Self.lengths
        _ = Self.play(&s, seconds: 5, lengths: lengths)
        lengths[0x04] = nil; lengths[0x0C] = nil
        var asked: [UInt8: Int] = [:]
        _ = Self.play(&s, seconds: 60, lengths: lengths) { for p in $0 { asked[p, default: 0] += 1 } }
        #expect(s.slowed == [0x04])
        #expect(asked[0x04]! < 20 && asked[0x0C]! > 100)
    }

    @Test func aNewPlanKeepsWhatWasLearned() {
        var s = PollScheduler(Self.items)
        _ = Self.play(&s, seconds: 5, lengths: Self.lengths)
        s.replace([PollItem(0x70, every: 1), PollItem(0x99, every: 1)])
        #expect(s.length(of: 0x70) == 2 && s.length(of: 0x99) == nil && s.length(of: 0x0C) == nil)
    }
}
