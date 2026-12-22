import Foundation
import Testing
@testable import OBDKit

@Suite struct AdapterCommandTests {
    @Test(arguments: ["04", "08", "0400", "10 03", "11 01", "14FFFFFF", "22F190", "2E1234", "27 01", "31 01", "3E 00",
                      "ATMA", "ATH0", "ATSPA1", "ATSH7E0", "ATPP 00 ON", "STPX H:7E0,D:04", "STSLU ON,ON", "", "0", "01 0", "01 0G",
                      "010C\r04", "010C\n04", "01０C", "010C0D0B0405110F"])
    func refusesEverythingThatIsNotAPlainRead(_ text: String) {
        #expect(throws: AdapterCommand.Rejection.self) { try AdapterCommand(text) }
    }

    /// Tries every possible one-byte mode: only the six that read get through.
    @Test func onlySixModesExist() {
        let allowed = (0...255).map { String(format: "%02X", $0) }.filter { (try? AdapterCommand($0 + "00")) != nil }
        #expect(allowed == ["01", "02", "03", "07", "09", "0A"])
    }

    @Test func sendsExactBytes() throws {
        #expect(try AdapterCommand("01 0c").bytes == Data("010C\r".utf8))
        #expect(AdapterCommand.live([0x0D]).bytes == Data("010D\r".utf8))
        #expect(AdapterCommand.live([0x0C, 0x0D, 0x49]).text == "010C0D49")
        #expect(AdapterCommand.interrupt.bytes == Data(" ".utf8))
    }
}

@Suite struct AdapterReplyTests {
    @Test func namesProblems() {
        #expect(AdapterReply(text: "NO DATA").problem == .noData)
        #expect(AdapterReply(text: "SEARCHING...\rUNABLE TO CONNECT").problem == .noCar("UNABLE TO CONNECT"))
        #expect(AdapterReply(text: "?").problem == .adapter("?"))
        #expect(AdapterReply(text: "410D00").problem == nil)
    }

    @Test func readsSupportedPIDs() {
        // The usual textbook example.
        #expect(SupportedPIDs.decode(base: 0, [0xBE, 0x1F, 0xA8, 0x13]) ==
            [0x01, 0x03, 0x04, 0x05, 0x06, 0x07, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x13, 0x15, 0x1C, 0x1F, 0x20])
        #expect(SupportedPIDs.decode(base: 0xE0, [0, 0, 0, 1]) == [])
    }
}
