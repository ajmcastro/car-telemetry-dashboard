import Foundation

/// A plain text log, written line by line so that a crash loses nothing. Meant to be shared, so it
/// removes what identifies a car, and callers must never give it a position.
public final class EventLog: @unchecked Sendable {
    public let url: URL
    private let queue = DispatchQueue(label: "canopy.log")  // all access to `handle` happens here
    private let handle: FileHandle

    public init(folder: URL, name: String, now: Date = Date()) throws {
        let stamp = now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
            .dateTimeSeparator(.standard).time(includingFractionalSeconds: false)).replacingOccurrences(of: ":", with: "")
        url = folder.appendingPathComponent("\(name)-\(stamp).log")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: url)
        handle = try FileHandle(forWritingTo: url)
    }

    deinit { try? handle.close() }

    public func write(_ text: String, at date: Date = Date()) {
        let line = "\(Self.time(date)) \(Self.redact(text))\n"
        queue.async { [handle] in try? handle.write(contentsOf: Data(line.utf8)) }
    }

    /// Waits until everything written so far is in the file.
    public func flush() { queue.sync { try? handle.synchronize() } }

    public static func time(_ date: Date) -> String {
        date.formatted(Date.VerbatimFormatStyle(
            format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits).\(secondFraction: .fractional(3))",
            timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    }

    /// Hides anything shaped like a VIN, answers that carry one, and the adapter's serial digits.
    public static func redact(_ text: String) -> String {
        text.replacingOccurrences(of: "49 ?0[24][0-9A-F: |]*", with: "<vehicle id>", options: .regularExpression)
            // Not the 17 digits of an ordinary answer such as 7E8 064100983FA813, which begin with a control unit's address.
            .replacingOccurrences(of: "\\b(?!7E[89A-F][0-3])[A-HJ-NPR-Z0-9]{17}\\b", with: "<vehicle id>", options: .regularExpression)
            .replacingOccurrences(of: "(MX\\+ )\\d{3,}", with: "$1<serial>", options: .regularExpression)
    }
}
