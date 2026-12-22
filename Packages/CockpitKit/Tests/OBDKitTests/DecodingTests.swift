import Foundation
import Testing
@testable import OBDKit

@Suite struct PIDTableTests {
    /// Bytes worked out by hand from the standard's formulas, with the number they must give.
    static let known: [(String, String, Double)] = [
        ("01", "81076500", 1), ("01.1", "81076500", 129), ("04", "80", 50.196), ("05", "7B", 83), ("06", "78", -6.25), ("07", "8C", 9.375),
        ("0B", "66", 102), ("0C", "1AF8", 1726), ("0D", "76", 118), ("0E", "58", -20), ("0F", "3B", 19), ("10", "10F7", 43.43),
        ("11", "FF", 100), ("1F", "06E9", 1769), ("23", "59D8", 230_000), ("2F", "EB", 92.157), ("33", "66", 102),
        ("34", "80008000", 1), ("34.1", "80007F00", -1), ("3C", "1B6E", 662.2), ("42", "3664", 13.924), ("43", "00E3", 89.02), ("46", "38", 16),
        ("49", "27", 15.294), ("51", "04", 4), ("59", "09E3", 25_310), ("5B", "7F", 49.804), ("5C", "89", 97), ("5E", "0174", 18.6),
        ("61", "82", 5), ("62", "CC", 79), ("63", "01FD", 509), ("66.1", "0107200000", 57), ("66.2", "0200000020", 1), ("67.1", "017900", 81),
        ("67.2", "03793C", 20), ("68.1", "0336400000", 14), ("68.2", "0336400000", 24), ("68.3", "0536007000", 72),
        ("6D.1", "0709C409D871", 25_000), ("6D.2", "0709C409D871", 25_200), ("6D.3", "0709C409D871", 73),
        ("70.1", "0300000C8000", 0), ("70.2", "0300000C8000", 100), ("71.1", "0366CC", 40), ("71.2", "0366CC", 80),
        ("77.1", "0158", 48), ("77.2", "025830", 8), ("78.1", "0F055605020433040D", 96.6), ("78.2", "0F055605020433040D", 88.2),
        ("78.3", "0F055605020433040D", 67.5), ("78.4", "0F055605020433040D", 63.7), ("7A.1", "01FF79", -1.35), ("85.3", "040000000026", 14.902),
        ("87.1", "011D54", 234.625), ("87.2", "0200000CE0", 103), ("8B.2", "3301D1012C", 1), ("8B.3", "3302D1012C", 1),
        ("8B.6", "3301D1012C", 81.961), ("8B.7", "3301D1012C", 300), ("8C.5", "110000000000000000FFFF", 7.9999), ("8E", "85", 8),
        ("9A.3", "0600058AF46C", 22.156), ("9A.4", "0600058AF46C", -296.4), ("9B.1", "068536", 33.25), ("9B.2", "068536", 14),
        ("9D", "00C100C1", 3.86), ("9D.1", "00C10064", 2), ("9E", "0320", 160), ("A4.1", "03600257", 6), ("A4.2", "03600257", 0.599),
        ("A6", "00012BA5", 7670.9),
    ]

    @Test(arguments: known) func decodesKnownAnswers(_ field: String, _ hex: String, _ expected: Double) throws {
        let id = try #require(PIDTable.fields.first { $0.id.description == field }?.id)
        let bytes = try #require(AdapterReply.hexBytes(hex))
        let value = try #require(PIDTable.decode(id.pid, bytes)[id])
        #expect(abs(value - expected) <= max(0.001, abs(expected) * 0.00002), "\(field): \(value)")
    }

    @Test func everyFieldHasAKnownAnswer() {
        #expect(Set(PIDTable.fields.map(\.id.description)) == Set(Self.known.map(\.0)))
    }

    @Test func leavesOutWhatTheCarDoesNotFillIn() {
        #expect(PIDTable.decode(0x67, [1, 0x79, 0]) == [FieldID(0x67, 1): 81])
        #expect(PIDTable.decode(0x0C, [0x1A]).isEmpty)
        #expect(PIDTable.decode(0x66, []).isEmpty)
        #expect(PIDTable.decode(0xF0, [1, 2]).isEmpty)
    }

    @Test func readsSupportedPIDs() {
        // The usual textbook example.
        #expect(SupportedPIDs.decode(base: 0, [0xBE, 0x1F, 0xA8, 0x13]) ==
            [0x01, 0x03, 0x04, 0x05, 0x06, 0x07, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x13, 0x15, 0x1C, 0x1F, 0x20])
        #expect(SupportedPIDs.decode(base: 0xE0, [0, 0, 0, 1]) == [])
    }
}

@Suite struct CANMessageTests {
    @Test func readsShortAndLongAddresses() {
        #expect(AdapterReply(text: "7E804410C1AF8AAAAAA\r\r").messages == [CANMessage(ecu: 0x7E8, payload: [0x41, 0x0C, 0x1A, 0xF8])])
        #expect(AdapterReply(text: "18 DA F1 18 03 41 0D 76").messages == [CANMessage(ecu: 0x18, payload: [0x41, 0x0D, 0x76])])
    }

    @Test func joinsMixedPiecesOfTwoUnits() {
        let text = "18DAF110100A410C1AF80D76\r18DAF11803410D75AAAAAAAA\r18DAF110210549277B00000"
        // The last line has an odd number of digits, so it is damaged and only the short answer survives.
        #expect(AdapterReply(text: text).messages == [CANMessage(ecu: 0x18, payload: [0x41, 0x0D, 0x75])])
        #expect(AdapterReply(text: text + "0").messages.last?.payload == [0x41, 0x0C, 0x1A, 0xF8, 0x0D, 0x76, 0x05, 0x49, 0x27, 0x7B])
    }

    @Test func aMissingPieceSpoilsTheAnswer() {
        #expect(AdapterReply(text: "7E8101341010203040506\r7E82207080910111213").messages.isEmpty)
        #expect(AdapterReply(text: "7E8101341010203040506").messages.isEmpty)
    }

    @Test(arguments: ["", "NO DATA", "7E8", "7E80", "7E80941", "SEARCHING...", "410C1AF8", "18DAF110", "7E800", "4#0C<<"])
    func ignoresNoise(_ text: String) { #expect(AdapterReply(text: text).messages.isEmpty) }

    @Test func splitsSharedAnswers() {
        let lengths: [UInt8: Int] = [0x0C: 2, 0x0D: 1, 0x05: 1]
        func split(_ p: [UInt8], _ asked: [UInt8]) -> [UInt8]? { OBDSession.split(p, asked: asked) { lengths[$0] }?.map(\.0) }
        #expect(split([0x41, 0x0C, 0x1A, 0xF8, 0x0D, 0x76], [0x0C, 0x0D, 0x05]) == [0x0C, 0x0D])
        // Cut short, a value nobody asked for, the same value twice, another mode: all refused.
        #expect(split([0x41, 0x0D, 0x76, 0x0C, 0x1A], [0x0C, 0x0D]) == nil)
        #expect(split([0x41, 0x0C, 0x1A, 0xF8, 0x05, 0x76], [0x0C, 0x0D]) == nil)
        #expect(split([0x41, 0x0D, 0x76, 0x0D, 0x76], [0x0C, 0x0D]) == nil)
        #expect(split([0x7F, 0x01, 0x12], [0x0C, 0x0D]) == nil)
    }
}
