import Foundation

/// A command that is safe to send to the adapter.
///
/// This type is how the app stays read-only towards the car: `AdapterLink` accepts nothing else, and
/// the only public way to make one checks it against an allow-list. Clearing codes (mode 04), tests
/// (mode 08) and manufacturer requests can't be expressed.
public struct AdapterCommand: Sendable, Equatable, CustomStringConvertible {
    public let text: String
    /// What goes over the wire.
    public let bytes: Data

    public enum Rejection: Error, Equatable {
        case notAllowed(String)
    }

    /// Settings and questions for the adapter itself. None of them reaches the car.
    static let adapterCommands: Set<String> = [
        "ATZ",             // restart the adapter
        "ATI", "STDI", "STI",  // who are you: emulated chip, hardware revision, firmware version
        "ATE0", "ATL0", "ATS0",  // no echo, line feeds or spaces in answers
        "ATH1",            // say which control unit answers
        "ATSP0",           // find the car's protocol by itself
        "ATSPA6", "ATSPA7", "ATSPA8", "ATSPA9",  // the same, but try the CAN protocol of last time first
        "ATDPN",           // which protocol was found
        "ATRV",            // voltage at the OBD socket
    ]

    /// Standard modes that only read: live data, freeze frame, stored / pending / permanent codes, vehicle info.
    static let readModes: Set<String> = ["01", "02", "03", "07", "09", "0A"]

    public init(_ raw: String) throws(Rejection) {
        let text = raw.uppercased().filter { $0 != " " }
        guard Self.isAllowed(text) else { throw .notAllowed(raw) }
        self.init(text: text, bytes: Data((text + "\r").utf8))
    }

    private init(text: String, bytes: Data) {
        self.text = text
        self.bytes = bytes
    }

    /// Ask for one live value (mode 01).
    public static func live(_ pid: UInt8) -> AdapterCommand {
        let text = String(format: "01%02X", pid)
        return AdapterCommand(text: text, bytes: Data((text + "\r").utf8))
    }

    /// Ask for one to six live values in one request (mode 01).
    public static func live(_ pids: [UInt8]) -> AdapterCommand {
        precondition((1...6).contains(pids.count), "one request holds 1 to 6 values")
        let text = "01" + pids.map { String(format: "%02X", $0) }.joined()
        return AdapterCommand(text: text, bytes: Data((text + "\r").utf8))
    }

    /// The car's identification number, needed to choose its profile.
    static let vin = AdapterCommand(text: "0902", bytes: Data("0902\r".utf8))

    /// A single space: stops whatever the adapter is doing, and is ignored if it is idle.
    static let interrupt = AdapterCommand(text: "␣", bytes: Data(" ".utf8))

    private static func isAllowed(_ text: String) -> Bool {
        if adapterCommands.contains(text) { return true }
        // Requests: whole bytes in hexadecimal, a read-only mode first, one CAN frame at most (7 bytes).
        guard text.count.isMultiple(of: 2), (2...14).contains(text.count),
              text.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return false }
        return readModes.contains(String(text.prefix(2)))
    }

    public var description: String { text }
}
