import CommonCrypto
import Foundation
import Network

/// The secret both devices share: eight characters shown on the iPad and typed once on the iPhone. The connection is
/// encrypted with a key made from it, so a device without the code neither gets a position nor can send one.
public struct PairingCode: Sendable, Equatable {
    /// No characters that look alike.
    static let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    static let length = 8
    public let text: String
    /// "ABCD EFGH"
    public var pretty: String { "\(text.prefix(4)) \(text.suffix(4))" }

    /// Nil unless it can be a code. Spaces, dashes and small letters are fine.
    public init?(_ typed: String) {
        let t = typed.uppercased().filter { !" -".contains($0) }
        guard t.count == Self.length, t.allSatisfy(Self.alphabet.contains) else { return nil }
        text = t
    }

    /// Swift note: the system's random generator is meant for secrets.
    public static func random() -> PairingCode { PairingCode(String((0..<length).map { _ in alphabet.randomElement()! }))! }

    /// Slow on purpose: someone who recorded a connection can't try all codes in any useful time.
    var key: Data {
        var out = [UInt8](repeating: 0, count: 32)
        let salt = Array("canopy-link-v2".utf8)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), text, text.utf8.count, salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 200_000, &out, out.count)
        precondition(status == kCCSuccess)
        return Data(out)
    }

    func tlsOptions() -> NWProtocolTLS.Options {
        let o = NWProtocolTLS.Options()
        func dispatch(_ d: Data) -> dispatch_data_t { d.withUnsafeBytes { DispatchData(bytes: $0) } as dispatch_data_t }
        sec_protocol_options_add_pre_shared_key(o.securityProtocolOptions, dispatch(key), dispatch(Data("canopy".utf8)))
        sec_protocol_options_append_tls_ciphersuite(o.securityProtocolOptions, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_min_tls_protocol_version(o.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(o.securityProtocolOptions, .TLSv12)
        return o
    }
}

/// Finds how far the iPhone's clock is from the iPad's, from questions and answers that carry the time. The quickest
/// answer is the most exact.
struct ClockOffset {
    private(set) var value = 0.0
    private var best = Double.infinity

    mutating func add(asked: Double, theirs: Double, answered: Double) {
        let trip = answered - asked
        // Slowly forgets, because clocks drift.
        best *= 1.05
        guard trip >= 0, trip <= best else { return }
        best = trip
        value = theirs - (asked + answered) / 2
    }
}
