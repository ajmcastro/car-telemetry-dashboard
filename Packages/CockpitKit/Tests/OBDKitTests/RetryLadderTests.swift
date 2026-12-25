import Testing
@testable import OBDKit

@Suite struct RetryLadderTests {
    @Test func slowsDownAndStartsAfresh() {
        var l = RetryLadder()
        var pauses: [Duration] = []
        for _ in 0..<9 { l.ended(adapterSilent: true); pauses.append(l.pause) }
        #expect(pauses == [2, 2, 2, 12, 12, 12, 12, 30, 30].map { .seconds($0) })
        #expect(l.isStuck)
        l.answered()
        #expect(!l.isStuck && l.pause == .seconds(2))
        // Ignition off or a pulled plug is no silent adapter.
        l.ended(adapterSilent: false)
        #expect(l.silent == 0)
    }
}
