import Foundation

public enum Language: String, Sendable, CaseIterable, Codable {
    case english = "en", portuguese = "pt-PT"

    public func pick(_ en: String, _ pt: String) -> String { self == .english ? en : pt }

    /// A number the way it's written in this language, without needless decimals.
    public func number(_ x: Double, _ digits: Int = 0) -> String {
        x.formatted(.number.precision(.fractionLength(digits)).grouping(.never).locale(Locale(identifier: rawValue)))
    }

    /// "25 min" or "1 h 10".
    public func time(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded())
        return m < 60 ? "\(m) min" : "\(m / 60) h \(String(format: "%02d", m % 60))"
    }
}
