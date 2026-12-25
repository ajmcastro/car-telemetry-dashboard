import Foundation

/// A made-up car that behaves like a real type: which control units and PIDs it has, and how it drives.
/// The PID lists are those of the real models; every number is invented by the formulas below.
public struct SimulatedCar: Sendable {
    public enum Kind: String, CaseIterable, Sendable { case petrol, diesel, roadster }

    public let kind: Kind
    public let name: String
    /// Long CAN addresses (18DAF1xx) instead of short ones (7E8…).
    let longAddresses: Bool
    let vinPrefix: String
    /// PIDs of each control unit, the engine's first.
    let units: [(address: UInt16, pids: Set<UInt8>)]
    let redline: Double
    /// Engine speed divided by road speed in each gear.
    let gears: [Double]
    let torque: Double

    public init(_ kind: Kind) {
        self.kind = kind
        switch kind {
        case .petrol:
            name = "Petrol mild hybrid"; longAddresses = true; vinPrefix = "YCMKM0"
            units = [(0x10, [0x01, 0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x1F, 0x23, 0x2F, 0x33, 0x34, 0x3C,
                              0x42, 0x43, 0x49, 0x51, 0x59, 0x5B, 0x5E, 0x62, 0x63, 0x66, 0x67, 0x68, 0x6D, 0x87, 0x8E, 0x9A, 0x9D, 0x9E, 0xA6]),
                     (0x18, [0x01, 0x0C, 0x0D, 0xA4])]
            redline = 6300; gears = [105, 60, 45, 33, 25, 20]; torque = 300
        case .diesel:
            name = "Diesel mild hybrid"; longAddresses = true; vinPrefix = "JMZKH0"
            units = [(0x10, [0x01, 0x04, 0x05, 0x0C, 0x0D, 0x0F, 0x11, 0x1F, 0x23, 0x2F, 0x33, 0x42, 0x43, 0x46, 0x49, 0x51, 0x5B, 0x5C, 0x5E,
                              0x62, 0x63, 0x66, 0x67, 0x68, 0x6D, 0x70, 0x71, 0x77, 0x78, 0x7A, 0x85, 0x87, 0x8B, 0x8C, 0x8E, 0x9A, 0x9B, 0x9D, 0x9E]),
                     (0x18, [0x01, 0x0C, 0x0D, 0xA4])]
            redline = 5000; gears = [115, 75, 52, 41, 31.5, 24, 20, 15.2]; torque = 509
        case .roadster:
            name = "Small petrol roadster"; longAddresses = false; vinPrefix = "JMZND6"
            units = [(0x7E8, [0x01, 0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x1F, 0x2F, 0x33, 0x34, 0x3C, 0x42, 0x43,
                               0x49, 0x51, 0x59, 0x68])]
            redline = 7500; gears = [135, 81, 54, 42, 33.5, 26]; torque = 150
        }
    }

    /// Clearly not a real one.
    var vin: String { vinPrefix + "TESTCAR0000" }

    /// Everything about the car at one moment, `t` seconds into a drive that repeats every 5 minutes:
    /// standing, town, open road, motorway, and back to a stop.
    struct Moment {
        var speed = 0.0, acceleration = 0.0, rpm = 0.0, gear = 0, effort = 0.0
        var running: Double { rpm > 0 ? 1 : 0 }
    }

    func moment(_ t: Double) -> Moment {
        let plan: [(Double, Double)] = [(0, 0), (8, 0), (20, 48), (45, 52), (58, 18), (70, 50), (90, 0), (100, 0), (122, 92), (160, 88), (180, 121),
                                        (240, 118), (255, 70), (275, 45), (290, 0), (300, 0)]
        let x = t.truncatingRemainder(dividingBy: 300)
        func speed(_ x: Double) -> Double {
            guard let i = plan.lastIndex(where: { $0.0 <= x }), i + 1 < plan.count else { return 0 }
            let (a, b) = (plan[i], plan[i + 1])
            let k = (x - a.0) / (b.0 - a.0)
            // An S curve instead of a straight line: no jolts.
            return a.1 + (b.1 - a.1) * k * k * (3 - 2 * k)
        }
        var m = Moment()
        m.speed = speed(x)
        m.acceleration = speed(min(300, x + 0.5)) - speed(max(0, x - 0.5))
        let idle = 750.0 + 15 * sin(t * 1.3)
        if m.speed < 3 { m.rpm = idle; m.gear = 0 }
        else {
            // The lowest gear that keeps the engine below a relaxed speed, higher when pulling hard.
            let limit = redline * (m.acceleration > 2 ? 0.5 : 0.36)
            let i = gears.firstIndex { $0 * m.speed <= limit } ?? gears.count - 1
            m.gear = i + 1
            m.rpm = max(idle, gears[i] * m.speed)
        }
        m.effort = m.acceleration < -1.5 ? 0 : min(0.95, max(0.03, 0.06 + m.speed / 520 + max(0, m.acceleration) * 0.11))
        return m
    }

    // MARK: Answers

    /// The data bytes a control unit gives for one PID.
    func data(_ pid: UInt8, at t: Double) -> [UInt8] {
        let m = moment(t)
        let warm = 1 - exp(-t / 150)
        let slow = sin(t / 40)
        func byte(_ x: Double) -> UInt8 { UInt8(min(255, max(0, x.rounded()))) }
        func percent(_ x: Double) -> UInt8 { byte(x * 2.55) }
        func word(_ x: Double) -> [UInt8] { let n = UInt16(min(65535, max(0, x.rounded()))); return [UInt8(n >> 8), UInt8(n & 255)] }
        func signed(_ x: Double) -> [UInt8] { let n = UInt16(bitPattern: Int16(min(32767, max(-32768, x.rounded())))); return [UInt8(n >> 8), UInt8(n & 255)] }
        func join(_ parts: [UInt8]...) -> [UInt8] { parts.flatMap { $0 } }
        func zeros(_ n: Int) -> [UInt8] { [UInt8](repeating: 0, count: n) }
        let diesel = kind == .diesel
        let coolant = 18 + 70 * warm + 2 * slow
        let intake = diesel ? 101 + 110 * m.effort : 28 + 74 * m.effort
        let air = m.running * m.rpm * (diesel ? 3.3 : kind == .petrol ? 2.5 : 1.5) * intake / 24_500
        let lambda = m.effort == 0 ? 2.0 : diesel ? 1.3 + (1 - m.effort) * 3 : 1.0 + 0.01 * slow
        let fuelGrams = m.effort == 0 ? 0 : air / ((diesel ? 14.4 : 14.1) * lambda)
        let friction = 6 + m.rpm / 900
        let rail = diesel ? 40_000 + 180_000 * m.effort : 3_000 + 20_000 * m.effort
        // The battery takes in energy when slowing down and helps when pulling.
        let charging = m.acceleration < -1.5 ? 90.0 : m.acceleration > 2 ? -60 : 4
        let regenerating = diesel && t.truncatingRemainder(dividingBy: 300) > 185 && t.truncatingRemainder(dividingBy: 300) < 250

        switch pid {
        case 0x01: return [0, 0x07, 0x65, 0]
        case 0x04: return [percent(m.effort * 100)]
        case 0x05: return [byte(coolant + 40)]
        case 0x06: return [byte((2 * sin(t) + 100) * 1.28)]
        case 0x07: return [byte((2.5 + 100) * 1.28)]
        case 0x0B: return [byte(intake)]
        case 0x0C: return word(m.rpm * 4)
        case 0x0D: return [byte(m.speed)]
        case 0x0E: return [byte((12 + 20 * (1 - m.effort) + 64) * 2)]
        case 0x0F: return [byte(19 + 6 * warm + 40)]
        case 0x10: return word(air * 100)
        case 0x11: return [percent(12 + 70 * m.effort)]
        case 0x1F: return word(t)
        case 0x23, 0x59: return word(rail / 10)
        case 0x2F: return [percent(max(5, 72 - t / 400))]
        case 0x33: return [byte(101)]
        case 0x34: return join(word(lambda * 32768), word(32768))
        case 0x3C: return word((120 + 480 * warm + 90 * m.effort + 40) * 10)
        case 0x42: return word(14_050 + 80 * slow)
        case 0x43: return word(m.effort * 255)
        case 0x46: return [byte(16 + 40)]
        case 0x49: return [percent(15.3 + 45 * m.effort)]
        case 0x51: return [diesel ? 4 : 1]
        case 0x5B: return [percent(52 + 8 * slow)]
        case 0x5C: return [byte(16 + 78 * (1 - exp(-t / 260)) + 40)]
        case 0x5E: return word(fuelGrams * 3.6 / (diesel ? 0.832 : 0.745) * 20)
        case 0x62: return [byte(m.effort == 0 ? 125 : friction + (100 - friction) * m.effort + 125)]
        case 0x63: return word(torque)
        case 0x66: return join([1], word(air * 32), zeros(2))
        case 0x67: return [1, byte(coolant + 40), 0]
        case 0x68: return [3, byte(19 + 6 * warm + 40), byte(24 + 9 * warm + 40), 0, 0, 0, 0]
        case 0x6D: return join([7], word(rail / 10), word(rail / 10), [byte(75 + 30 * warm)], zeros(5))
        case 0x70: return join([1], word(intake * 32), zeros(7))
        case 0x71: return [3, percent(80 - 60 * m.effort), percent(79 - 60 * m.effort), 0, 0, 0]
        case 0x77: return [1, byte(20 + 25 * m.effort + 40), 0, 0, 0]
        case 0x78:
            let extra: Double = 150 * m.effort + (regenerating ? 280 : 0) + 40
            let base: [Double] = [310, 260, 220, 190]
            return join([15], base.flatMap { word(($0 * warm + extra) * 10) })
        case 0x7A: return join([1], signed((1 + 14 * m.effort) * 100), zeros(4))
        case 0x85: return [4, 0, 0, 0, 0, percent(31), 0, 0, 0, 0]
        case 0x87: return join([1], word(intake * 32), zeros(2))
        case 0x8B: return [0x33, regenerating ? 1 : 0, percent(regenerating ? 60 : 82), 0, 0, 0, 0]
        case 0x8C: return join([0x11], zeros(8), word(lambda * 8192), zeros(6))
        case 0x8E: return [byte(friction + 125)]
        // The real cars disagree on which direction is positive, so the simulated ones do too.
        case 0x9A: return join([6, 0], word((diesel ? 45.5 : 22.4) * 64), signed((diesel ? charging : -charging) * 10))
        case 0x9B: return [6, byte(33.25 * 4), byte(14 + 40), 0]
        case 0x9D: return join(word(fuelGrams * 50), word(fuelGrams * 50))
        case 0x9E: return word(air * 3.6 * 5)
        case 0xA4:
            let ratio: Double = m.gear > 0 ? gears[m.gear - 1] / gears[gears.count - 1] : 0
            return join([3, UInt8(m.gear) << 4], word(ratio * 1000))
        case 0xA6: return withUnsafeBytes(of: UInt32(76_800 + t / 3).bigEndian) { Array($0) }
        default: return []
        }
    }

    func bitmap(_ base: UInt8, of pids: Set<UInt8>) -> [UInt8]? {
        let highest = Int(pids.max() ?? 0)
        guard Int(base) < highest || base == 0 else { return nil }
        var bytes: [UInt8] = [0, 0, 0, 0]
        for bit in 0..<32 {
            let pid = Int(base) + bit + 1
            // The last bit says that another block follows.
            if bit == 31 ? highest > pid : pids.contains(UInt8(min(pid, 255))) { bytes[bit / 8] |= 0x80 >> UInt8(bit % 8) }
        }
        return bytes
    }

    /// The payload each control unit answers to a request, or nothing if it stays silent.
    func answers(_ request: [UInt8], at t: Double, maxPerRequest: Int, fixed: [UInt8: [UInt8]] = [:]) -> [(UInt16, [UInt8])] {
        guard let mode = request.first else { return [] }
        if request == [0x09, 0x02] { return [(units[0].address, [0x49, 0x02, 0x01] + Array(vin.utf8))] }
        guard mode == 0x01, request.count > 1, request.count - 1 <= maxPerRequest else { return [] }
        return units.compactMap { unit in
            var out: [UInt8] = [0x41]
            for pid in request.dropFirst() {
                if pid % 0x20 == 0 { if let b = bitmap(pid, of: unit.pids) { out += [pid] + b } }
                else if unit.pids.contains(pid) { out += [pid] + (fixed[pid] ?? data(pid, at: t)) }
            }
            return out.count > 1 ? (unit.address, out) : nil
        }
    }

    /// Cuts a payload into CAN frames, as the adapter prints them with headers on.
    func frames(_ ecu: UInt16, _ payload: [UInt8]) -> [String] {
        let header = longAddresses ? String(format: "18DAF1%02X", ecu) : String(format: "%03X", ecu)
        func line(_ d: [UInt8]) -> String { header + (d + [UInt8](repeating: 0xAA, count: 8 - d.count)).map { String(format: "%02X", $0) }.joined() }
        guard payload.count > 7 else { return [line([UInt8(payload.count)] + payload)] }
        var lines = [line([0x10 | UInt8(payload.count >> 8), UInt8(payload.count & 255)] + payload.prefix(6))]
        var rest = payload.dropFirst(6)
        var n: UInt8 = 1
        while !rest.isEmpty {
            lines.append(line([0x20 | n] + rest.prefix(7)))
            rest = rest.dropFirst(7)
            n = (n + 1) & 0x0F
        }
        return lines
    }
}
