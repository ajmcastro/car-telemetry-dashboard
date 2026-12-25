import Foundation

/// One position, as measured by the iPhone.
public struct PositionFix: Codable, Sendable, Equatable {
    /// When it was measured, in seconds since 1970 on the iPhone's clock.
    public var time: TimeInterval
    public var latitude: Double
    public var longitude: Double
    /// Radius in metres that should contain the true position.
    public var accuracy: Double
    public var altitude: Double?
    /// Metres per second.
    public var speed: Double?
    /// Degrees clockwise from north.
    public var course: Double?

    public init(time: TimeInterval, latitude: Double, longitude: Double, accuracy: Double,
                altitude: Double? = nil, speed: Double? = nil, course: Double? = nil) {
        self.time = time
        self.latitude = latitude
        self.longitude = longitude
        self.accuracy = accuracy
        self.altitude = altitude
        self.speed = speed
        self.course = course
    }
}

enum LinkMessage: Codable, Sendable, Equatable {
    case hello(name: String, version: Int)
    case fix(PositionFix)
    /// Sent by both sides every two seconds, so that each notices a dead link even without positions.
    case alive(time: Double)
    /// The iPhone's answer: the time it was asked, and its own.
    case time(asked: Double, mine: Double)
}

/// Messages travel as one line of JSON each.
struct LinkFraming {
    static let version = 2
    /// More than this without a line end is not our protocol.
    static let limit = 16 << 10
    enum Failure: Error { case tooLong }

    private var buffer = Data()

    static func encode(_ m: LinkMessage) throws -> Data { try JSONEncoder().encode(m) + [0x0A] }

    mutating func append(_ data: Data) throws -> [LinkMessage] {
        buffer.append(data)
        var out: [LinkMessage] = []
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = Data(buffer[buffer.startIndex..<end])
            buffer = Data(buffer[(end + 1)...])
            out.append(try JSONDecoder().decode(LinkMessage.self, from: line))
        }
        if buffer.count > Self.limit { throw Failure.tooLong }
        return out
    }
}
