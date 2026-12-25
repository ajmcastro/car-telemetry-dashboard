import Foundation

/// A fault the car noted by itself, such as P0420.
public struct TroubleCode: Hashable, Sendable, CustomStringConvertible {
    /// The raw value is the read-only request that asks for this kind.
    public enum Kind: String, CaseIterable, Sendable {
        /// Confirmed: the warning lamp is or was on.
        case stored = "03"
        /// Seen once, not yet confirmed.
        case pending = "07"
        /// Stays until the car itself has checked the repair.
        case permanent = "0A"
    }

    public let code: String
    public let kind: Kind
    public var description: String { code }

    public init(_ code: String, _ kind: Kind) { self.code = code; self.kind = kind }

    /// Answer in CAN cars: mode + 0x40, how many, then two bytes each.
    static func decode(_ payload: [UInt8], _ kind: Kind) -> [TroubleCode] {
        guard let mode = UInt8(kind.rawValue, radix: 16), payload.count >= 2, payload[0] == mode + 0x40 else { return [] }
        return stride(from: 2, to: payload.count - 1, by: 2).prefix(Int(payload[1])).compactMap { i in
            let (a, b) = (payload[i], payload[i + 1])
            guard a != 0 || b != 0 else { return nil }
            // Powertrain, chassis, body, network.
            return TroubleCode("\(["P", "C", "B", "U"][Int(a >> 6)])\(a >> 4 & 3)" + String(format: "%X%02X", a & 15, b), kind)
        }
    }
}
