import Testing
@testable import Telemetry

@Suite struct ProfileAndRedactionTests {
    @Test func redZonesAreInOrder() {
        for p in CarProfile.bundled {
            if let r = p.redline { #expect((p.cautionRpm ?? r) <= r && r < p.maxRpm ?? .infinity, "\(p.id)") }
        }
        #expect(CarProfile.bundled.contains { $0.redline == 6500 })
    }

    @Test func vinsAreHiddenAndAnswersAreNot() {
        #expect(!EventLog.redact("vin JMZND6TESTCAR0000 end").contains("TESTCAR"))
        // An ordinary answer that happens to be 17 characters long.
        let answer = "7E8" + "064100BE3FA813"
        #expect(EventLog.redact(answer) == answer)
    }
}

@Suite struct NeedleTests {
    @Test func glidesWithoutPassing() {
        var n = Needle()
        #expect(n.move(to: 1000, at: 0) == 1000)
        var last = 1000.0
        for i in 1...120 {
            let x = n.move(to: 3000, at: Double(i) / 120)!
            #expect(x >= last && x <= 3000)
            last = x
        }
        #expect(last > 2990)
    }

    @Test func showsNothingForAMissingValueAndStartsAfresh() {
        var n = Needle()
        _ = n.move(to: 1000, at: 0)
        #expect(n.move(to: nil, at: 0.1) == nil)
        #expect(n.move(to: 4000, at: 0.2) == 4000)
        // After a pause it jumps: the glide would be an old story.
        #expect(n.move(to: 800, at: 5) == 800)
    }
}
