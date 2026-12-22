import Foundation

/// One number inside the answer to a PID. Many newer PIDs carry several: `66.1` is the first air flow sensor.
/// The numbering follows OBDLink's app, so its logs can be compared with ours.
public struct FieldID: Hashable, Sendable, CustomStringConvertible {
    public let pid: UInt8
    public let index: Int
    public init(_ pid: UInt8, _ index: Int = 0) { self.pid = pid; self.index = index }
    public var description: String { String(format: "%02X", pid) + (index == 0 ? "" : ".\(index)") }
}

/// How each PID turns into numbers (standard SAE J1979 / ISO 15031-5). Units are metric.
public enum PIDTable {
    enum Shape: Sendable {
        case byte(Int)        // one byte at this position
        case word(Int)        // two bytes, most significant first
        case signed(Int)      // the same, with a sign
        case long(Int)        // four bytes
        case nibble(Int)      // the upper four bits of a byte
        case bit(Int, Int)    // one bit of a byte
    }

    struct Field: Sendable {
        let id: FieldID
        let shape: Shape
        let scale: Double
        let offset: Double
        /// Bit of the first byte that says whether the car really fills this field in.
        let flag: Int?
    }

    private static func f(_ pid: UInt8, _ index: Int, _ shape: Shape, _ scale: Double = 1, _ offset: Double = 0, flag: Int? = nil) -> Field {
        Field(id: FieldID(pid, index), shape: shape, scale: scale, offset: offset, flag: flag)
    }
    private static let percent = 100.0 / 255

    static let fields: [Field] = [
        f(0x01, 0, .bit(0, 7)), f(0x01, 1, .byte(0)),                    // warning lamp on; its byte also counts codes
        f(0x04, 0, .byte(0), percent),                                   // load, %
        f(0x05, 0, .byte(0), 1, -40),                                    // coolant, °C
        f(0x06, 0, .byte(0), 100.0 / 128, -100), f(0x07, 0, .byte(0), 100.0 / 128, -100),  // fuel trims, %
        f(0x0B, 0, .byte(0)),                                            // intake pressure, kPa
        f(0x0C, 0, .word(0), 0.25),                                      // rpm
        f(0x0D, 0, .byte(0)),                                            // km/h
        f(0x0E, 0, .byte(0), 0.5, -64),                                  // ignition advance, °
        f(0x0F, 0, .byte(0), 1, -40),                                    // intake air, °C
        f(0x10, 0, .word(0), 0.01),                                      // air flow, g/s
        f(0x11, 0, .byte(0), percent),                                   // throttle, %
        f(0x1F, 0, .word(0)),                                            // since start, s
        f(0x23, 0, .word(0), 10),                                        // fuel rail, kPa
        f(0x2F, 0, .byte(0), percent),                                   // tank, %
        f(0x33, 0, .byte(0)),                                            // barometer, kPa
        f(0x34, 0, .word(0), 2.0 / 65536), f(0x34, 1, .word(2), 1.0 / 256, -128),  // lambda; sensor current, mA
        f(0x3C, 0, .word(0), 0.1, -40),                                  // catalyst, °C
        f(0x42, 0, .word(0), 0.001),                                     // V
        f(0x43, 0, .word(0), percent),                                   // absolute load, %
        f(0x46, 0, .byte(0), 1, -40),                                    // outside, °C
        f(0x49, 0, .byte(0), percent),                                   // pedal, %
        f(0x51, 0, .byte(0)),                                            // fuel type: 1 petrol, 4 diesel
        f(0x59, 0, .word(0), 10),                                        // fuel rail absolute, kPa
        f(0x5B, 0, .byte(0), percent),                                   // hybrid battery charge, %
        f(0x5C, 0, .byte(0), 1, -40),                                    // oil, °C
        f(0x5E, 0, .word(0), 0.05),                                      // fuel, L/h
        f(0x61, 0, .byte(0), 1, -125), f(0x62, 0, .byte(0), 1, -125),       // torque asked for and delivered, %
        f(0x63, 0, .word(0)),                                            // reference torque, Nm
        f(0x66, 1, .word(1), 1.0 / 32, flag: 0), f(0x66, 2, .word(3), 1.0 / 32, flag: 1),  // air flow, g/s
        f(0x67, 1, .byte(1), 1, -40, flag: 0), f(0x67, 2, .byte(2), 1, -40, flag: 1),      // coolant, °C
        f(0x68, 1, .byte(1), 1, -40, flag: 0), f(0x68, 2, .byte(2), 1, -40, flag: 1), f(0x68, 3, .byte(3), 1, -40, flag: 2),
        f(0x6D, 1, .word(1), 10, flag: 0), f(0x6D, 2, .word(3), 10, flag: 1), f(0x6D, 3, .byte(5), 1, -40, flag: 2),  // rail
        f(0x70, 1, .word(1), 1.0 / 32, flag: 0), f(0x70, 2, .word(3), 1.0 / 32, flag: 1),  // boost asked for and actual, kPa
        f(0x71, 1, .byte(1), percent, flag: 0), f(0x71, 2, .byte(2), percent, flag: 1),    // turbo vanes, %
        f(0x77, 1, .byte(1), 1, -40, flag: 0), f(0x77, 2, .byte(2), 1, -40, flag: 1),      // charge air cooler, °C
        f(0x78, 1, .word(1), 0.1, -40, flag: 0), f(0x78, 2, .word(3), 0.1, -40, flag: 1),  // exhaust, °C
        f(0x78, 3, .word(5), 0.1, -40, flag: 2), f(0x78, 4, .word(7), 0.1, -40, flag: 3),
        f(0x7A, 1, .signed(1), 0.01, flag: 0),                        // particulate filter, kPa
        f(0x85, 3, .byte(5), percent, flag: 2),                       // AdBlue level, %
        f(0x87, 1, .word(1), 1.0 / 32, flag: 0), f(0x87, 2, .word(3), 1.0 / 32, flag: 1),  // intake pressure, kPa
        f(0x8B, 2, .bit(1, 0), flag: 0), f(0x8B, 3, .bit(1, 1), flag: 1),                  // regeneration: running, active kind
        f(0x8B, 6, .byte(2), percent, flag: 4), f(0x8B, 7, .word(3), flag: 5),             // how close, %; average interval, min
        f(0x8C, 5, .word(9), 8.0 / 65536, flag: 4),                   // lambda, wide range
        f(0x8E, 0, .byte(0), 1, -125),                                   // friction torque, %
        f(0x9A, 3, .word(2), 1.0 / 64, flag: 1), f(0x9A, 4, .signed(4), 0.1, flag: 2),     // hybrid battery V, A
        f(0x9B, 1, .byte(1), 0.25, flag: 1), f(0x9B, 2, .byte(2), 1, -40, flag: 2),        // AdBlue %, °C
        f(0x9D, 0, .word(0), 0.02), f(0x9D, 1, .word(2), 0.02),          // fuel, g/s: engine, vehicle
        f(0x9E, 0, .word(0), 0.2),                                       // exhaust flow, kg/h
        f(0xA4, 1, .nibble(1), flag: 0), f(0xA4, 2, .word(2), 0.001, flag: 1),             // gear, ratio
        f(0xA6, 0, .long(0), 0.1),                                       // odometer, km
    ]

    private static let byPID = Dictionary(grouping: fields, by: \.id.pid)

    public static func knows(_ field: FieldID) -> Bool { byPID[field.pid]?.contains { $0.id == field } ?? false }

    /// Numbers in the data bytes of one PID. A field the car doesn't fill in, or that was cut off, is left out.
    public static func decode(_ pid: UInt8, _ d: [UInt8]) -> [FieldID: Double] {
        var out: [FieldID: Double] = [:]
        for f in byPID[pid] ?? [] {
            if let flag = f.flag, d.isEmpty || d[0] >> UInt8(flag) & 1 == 0 { continue }
            guard let raw = raw(f.shape, d) else { continue }
            out[f.id] = raw * f.scale + f.offset
        }
        return out
    }

    private static func raw(_ shape: Shape, _ d: [UInt8]) -> Double? {
        func unsigned(_ at: Int, _ count: Int) -> UInt32? {
            guard at + count <= d.count else { return nil }
            return d[at..<at + count].reduce(0) { $0 << 8 | UInt32($1) }
        }
        return switch shape {
        case .byte(let i): unsigned(i, 1).map(Double.init)
        case .word(let i): unsigned(i, 2).map(Double.init)
        case .signed(let i): unsigned(i, 2).map { Double(Int16(bitPattern: UInt16($0))) }
        case .long(let i): unsigned(i, 4).map(Double.init)
        case .nibble(let i): unsigned(i, 1).map { Double($0 >> 4) }
        case .bit(let i, let b): unsigned(i, 1).map { Double($0 >> UInt32(b) & 1) }
        }
    }
}
