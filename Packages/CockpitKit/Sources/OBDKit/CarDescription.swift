import Foundation

/// What the car says about itself when the conversation starts.
public struct CarDescription: Sendable, Equatable, CustomStringConvertible {
    /// Identifies this one car. Never log, show or store it; `description` leaves it out.
    public var vin: String?
    /// PID 51: 1 petrol, 4 diesel.
    public var fuelType: Int?
    /// PIDs each control unit answers.
    public var units: [UInt16: Set<UInt8>] = [:]
    /// The adapter's number for the protocol, such as "7": CAN with long addresses.
    public var protocolNumber = ""

    public init() {}

    public var supported: Set<UInt8> { units.values.reduce(into: []) { $0.formUnion($1) } }

    /// The control unit to believe for a PID that several answer: the lowest address, which is the engine's.
    public func owner(of pid: UInt8) -> UInt16? { units.filter { $0.value.contains(pid) }.keys.min() }

    public var description: String {
        let list = units.sorted { $0.key < $1.key }.map { u in
            String(format: "%X: ", u.key) + u.value.sorted().map { String(format: "%02X", $0) }.joined(separator: " ")
        }
        return "protocol \(protocolNumber), fuel type \(fuelType.map(String.init) ?? "?"), VIN \(vin == nil ? "not given" : "known") | " + list.joined(separator: " | ")
    }
}
