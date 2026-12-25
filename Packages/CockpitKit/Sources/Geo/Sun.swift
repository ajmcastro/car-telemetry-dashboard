import Foundation

/// Where the sun stands, from NOAA's equations. Good to a fraction of a degree, far better than glare needs.
public enum Sun {
    /// - Returns: degrees above the horizon, and degrees clockwise from north.
    public static func position(at c: Coordinate, _ date: Date) -> (elevation: Double, azimuth: Double) {
        let rad = Double.pi / 180
        let days = date.timeIntervalSince1970 / 86_400 + 2_440_587.5 - 2_451_545
        let anomaly = (357.529 + 0.98560028 * days) * rad
        let mean = 280.459 + 0.98564736 * days
        let ecliptic = (mean + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * rad
        let tilt = (23.439 - 0.00000036 * days) * rad
        let ascension = atan2(cos(tilt) * sin(ecliptic), cos(ecliptic))
        let declination = asin(sin(tilt) * sin(ecliptic))
        // Greenwich sidereal time in hours: its value at the start of 2000 and its gain per day.
        let atEpoch = 18.697374558
        let sidereal = (atEpoch + 24.06570982441908 * days) * 15 + c.longitude
        let hour = sidereal * rad - ascension
        let lat = c.latitude * rad
        let elevation = asin(sin(lat) * sin(declination) + cos(lat) * cos(declination) * cos(hour))
        let azimuth = atan2(-sin(hour), tan(declination) * cos(lat) - sin(lat) * cos(hour))
        return (elevation / rad, Angle.wrap(azimuth / rad))
    }

    public static func isUp(at c: Coordinate, _ date: Date) -> Bool { position(at: c, date).elevation > -0.8 }
}
