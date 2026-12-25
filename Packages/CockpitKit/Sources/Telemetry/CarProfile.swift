import Foundation
import OBDKit

/// What is known about a type of car and can't be asked from it. One JSON file each, in `Profiles`.
/// Everything except the first three is optional; the app works without a profile too.
public struct CarProfile: Codable, Sendable, Equatable {
    public enum Fuel: String, Codable, Sendable { case petrol, diesel }

    public var id: String
    public var name: String
    /// First characters of the VIN: maker and model. Never put more than 8 here, the rest leads to one car.
    public var vinPrefixes: [String]
    public var fuel: Fuel?
    public var tankLitres: Double?
    /// Where the red zone of the rev counter begins, the hatched zone before it if there is one, and the end of the dial.
    public var redline: Double?
    public var cautionRpm: Double?
    public var maxRpm: Double?
    /// Coolant and oil temperatures that deserve a caution. Unset means cautious general limits.
    public var coolantLimit: Double?
    public var oilLimit: Double?
    /// Kilograms with driver, and frontal area times drag coefficient in m², for the fuel estimate.
    public var mass: Double?
    public var dragArea: Double?
    /// Which way the car counts the hybrid battery's current. Unset means that it's unknown and not shown.
    public var chargingCurrentIsNegative: Bool?
    /// Engine speed divided by road speed in each gear, for cars that don't report the gear.
    public var rpmPerKmhByGear: [Double]?
    /// Preferred PID per signal, where the usual one reads wrongly in this car. Example: {"airFlow": "66.1"}
    public var sources: [String: String]?

    public static let unknown = CarProfile(id: "unknown", name: "Unknown car", vinPrefixes: [])

    public static let bundled: [CarProfile] = {
        let urls = Bundle.module.urls(forResourcesWithExtension: "json", subdirectory: "Profiles") ?? []
        return urls.compactMap { try? JSONDecoder().decode(CarProfile.self, from: Data(contentsOf: $0)) }.sorted { $0.id < $1.id }
    }()

    /// The profile whose VIN prefix fits best. One for the other fuel is refused: same model, another engine.
    public static func matching(_ car: CarDescription, in profiles: [CarProfile] = bundled) -> CarProfile {
        let fuel: Fuel? = switch car.fuelType { case 1: .petrol; case 4: .diesel; default: nil }
        var best: (length: Int, profile: CarProfile)?
        for p in profiles where p.fuel == nil || fuel == nil || p.fuel == fuel {
            for prefix in p.vinPrefixes where car.vin?.hasPrefix(prefix) == true && prefix.count > (best?.length ?? 0) {
                best = (prefix.count, p)
            }
        }
        var found = best?.profile ?? unknown
        if found.fuel == nil { found.fuel = fuel }
        return found
    }
}
