import Foundation
import Testing
@testable import Telemetry

@Suite struct RateMeterTests {
    @Test func measuresRateAndGaps() {
        var m = RateMeter(window: 5)
        for i in 0...40 { m.add(at: Double(i) * 0.1) }
        #expect(abs(m.rate(at: 4) - 10) < 0.01)
        m.add(at: 7)
        #expect(abs(m.longestGap - 3) < 1e-9)
        #expect(m.longestGap(at: 12) == 5)
        #expect(m.rate(at: 30) == 0)
        #expect(m.count == 42)
    }
}

@Suite struct EventLogTests {
    @Test func hidesWhatIdentifiesACar() {
        // Made-up number.
        #expect(!EventLog.redact("VIN JMZND6TESTCAR0000 read").contains("TESTCAR"))
        #expect(!EventLog.redact("0902 → 014 | 0:4902014A4D5A | 1:54455354303030").contains("4A4D5A"))
        #expect(EventLog.redact("OBDLink MX+ 48318") == "OBDLink MX+ <serial>")
    }

    @Test func leavesOrdinaryAnswersAlone() {
        for s in ["010C → 410C1AF8", "0100 → 4100BE3FA813 | 410080000001", "0120 → 412080000000", "OBDLink MX+ r3.2.1"] {
            #expect(EventLog.redact(s) == s)
        }
    }

    @Test func writesLines() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = try EventLog(folder: folder, name: "t")
        log.write("one"); log.write("two"); log.flush()
        let lines = try String(contentsOf: log.url, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 2 && lines[1].hasSuffix(" two"))
    }
}
