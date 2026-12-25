import Testing
@testable import OBDKit

@Suite struct TroubleCodeTests {
    @Test func decodesKnownAnswers() {
        #expect(TroubleCode.decode([0x43, 0x02, 0x01, 0x33, 0xC1, 0x00], .stored).map(\.code) == ["P0133", "U0100"])
        #expect(TroubleCode.decode([0x47, 0x01, 0x20, 0xEE], .pending).map(\.code) == ["P20EE"])
        #expect(TroubleCode.decode([0x43, 0x00], .stored).isEmpty)
        // Padding is no code, and the answer to one question is not the answer to another.
        #expect(TroubleCode.decode([0x43, 0x01, 0x04, 0x20, 0x00, 0x00], .stored).map(\.code) == ["P0420"])
        #expect(TroubleCode.decode([0x43, 0x01, 0x04, 0x20], .pending).isEmpty)
    }
}
