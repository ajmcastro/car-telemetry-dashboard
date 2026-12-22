import Foundation

/// One complete answer from the adapter: everything up to its `>` prompt.
public struct AdapterReply: Sendable, Equatable {
    public let lines: [String]

    /// Why an answer holds no data.
    public enum Problem: Sendable, Equatable {
        /// The car is silent: ignition off, or this value isn't supported.
        case noData
        /// No contact with the car at all.
        case noCar(String)
        /// The adapter was interrupted, restarted or didn't understand.
        case adapter(String)
    }

    public init(text: String) {
        lines = text.split(whereSeparator: { $0.isNewline || $0 == "\0" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("SEARCHING") }
    }

    public var text: String { lines.joined(separator: " | ") }

    public var problem: Problem? {
        for line in lines {
            if line.contains("NO DATA") { return .noData }
            if line.contains("UNABLE TO CONNECT") || line.contains("BUS") || line.contains("CAN ERROR") {
                return .noCar(line)
            }
            if line == "?" || line.contains("STOPPED") || line.contains("BUFFER FULL") || line.contains("LV RESET")
                || line.contains("ACT ALERT") || line.contains("DATA ERROR") || line.contains("RX ERROR")
                || line.contains("FB ERROR") || line.hasPrefix("ERR") {
                return .adapter(line)
            }
        }
        return nil
    }

    /// The answers of all control units, put together from the CAN frames.
    public var messages: [CANMessage] { CANMessage.assemble(lines) }

    static func hexBytes(_ line: String) -> [UInt8]? {
        let digits = Array(line.filter { $0 != " " })
        guard !digits.isEmpty, digits.count.isMultiple(of: 2) else { return nil }
        var out: [UInt8] = []
        for i in stride(from: 0, to: digits.count, by: 2) {
            guard let byte = UInt8(String(digits[i...i + 1]), radix: 16) else { return nil }
            out.append(byte)
        }
        return out
    }
}
