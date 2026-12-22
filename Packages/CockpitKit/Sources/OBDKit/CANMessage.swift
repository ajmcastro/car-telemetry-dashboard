import Foundation

/// One complete answer of one control unit.
///
/// A CAN frame carries at most 8 bytes, so longer answers arrive in pieces, and the pieces of several
/// control units can be mixed. The header of each frame says who sent it.
public struct CANMessage: Sendable, Equatable {
    /// Address of the control unit. The engine's is the lowest: 7E8, or 10 in cars with long addresses.
    public let ecu: UInt16
    public let payload: [UInt8]

    static func assemble(_ lines: [String]) -> [CANMessage] {
        struct Partial { var length: Int; var bytes: [UInt8]; var next: UInt8 }
        var done: [CANMessage] = []
        var open: [UInt16: Partial] = [:]
        for line in lines {
            guard let (ecu, d) = frame(line), let first = d.first else { continue }
            switch first >> 4 {
            case 0:  // the whole answer; what follows its length is filling
                let n = Int(first & 0x0F)
                guard (1...7).contains(n), d.count > n else { continue }
                done.append(CANMessage(ecu: ecu, payload: Array(d[1...n])))
            case 1:  // first piece, with the total length
                guard d.count == 8 else { continue }
                open[ecu] = Partial(length: Int(first & 0x0F) << 8 | Int(d[1]), bytes: Array(d[2...]), next: 1)
            case 2:  // next piece; a missing one makes the whole answer useless
                guard var p = open[ecu] else { continue }
                guard first & 0x0F == p.next else { open[ecu] = nil; continue }
                p.bytes += d.dropFirst()
                p.next = (p.next + 1) & 0x0F
                open[ecu] = p
                if p.bytes.count >= p.length {
                    done.append(CANMessage(ecu: ecu, payload: Array(p.bytes.prefix(p.length))))
                    open[ecu] = nil
                }
            default: continue
            }
        }
        return done
    }

    /// Splits a line into sender and data: `7E8…` in cars with short addresses, `18DAF1xx…` with long ones.
    private static func frame(_ raw: String) -> (UInt16, [UInt8])? {
        let line = raw.filter { $0 != " " }
        if line.hasPrefix("18DAF1"), let b = AdapterReply.hexBytes(line), b.count > 4 { return (UInt16(b[3]), Array(b[4...])) }
        if line.hasPrefix("7E"), line.count > 3, let id = UInt16(line.prefix(3), radix: 16), (0x7E8...0x7EF).contains(id),
           let b = AdapterReply.hexBytes(String(line.dropFirst(3))) { return (id, b) }
        return nil
    }
}

public enum SupportedPIDs {
    /// PIDs named by the answer to 0100, 0120, …: 32 bits, the highest being `base + 1`.
    public static func decode(base: UInt8, _ d: some Sequence<UInt8>) -> Set<UInt8> {
        var found: Set<UInt8> = []
        for (i, byte) in d.prefix(4).enumerated() {
            for bit in 0..<8 where byte & (0x80 >> UInt8(bit)) != 0 {
                let pid = Int(base) + i * 8 + bit + 1
                if pid <= 0xFF { found.insert(UInt8(pid)) }
            }
        }
        return found
    }
}
