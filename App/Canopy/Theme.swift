import Geo
import SwiftUI

/// Colours by meaning. A calm cockpit is grey and white with one accent; amber and red always mean something.
struct Theme: Equatable {
    var ground, panel, line, text, quiet, accent, caution, warning: Color
    /// Needles and bars get thicker for bright sun.
    var stroke: CGFloat = 1
    var isDark = true

    private static func c(_ hex: UInt32) -> Color { Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }

    static let night = Theme(ground: c(0x000000), panel: c(0x0A0F13), line: c(0x1E2A32), text: c(0xEAF2F6), quiet: c(0x8597A3), accent: c(0x4FD8EB), caution: c(0xFFB020), warning: c(0xFF5147))
    /// Red light disturbs eyes that are used to the dark least.
    static let dimmed = Theme(ground: c(0x000000), panel: c(0x070303), line: c(0x2A1410), text: c(0xC4705A), quiet: c(0x7D4437), accent: c(0xD9654A), caution: c(0xC98A1E), warning: c(0xFF3B30))
    static let day = Theme(ground: c(0xDDE3E7), panel: c(0xF8FAFB), line: c(0xB9C4CB), text: c(0x070D11), quiet: c(0x44525C), accent: c(0x006A80), caution: c(0x9A5200), warning: c(0xBF0F16), stroke: 1.35, isDark: false)

    @MainActor static func now(_ choice: ThemeChoice, at place: Coordinate?) -> Theme {
        switch choice {
        case .night: .night
        case .dimmed: .dimmed
        case .day: .day
        case .automatic:
            if let place { Sun.position(at: place, Date()).elevation > 2 ? .day : .night }
            else { (8..<18).contains(Calendar.current.component(.hour, from: Date())) ? .day : .night }
        }
    }
}

extension EnvironmentValues { @Entry var theme = Theme.night }

extension Font {
    /// Digits of equal width, so that numbers don't jump.
    static func figure(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight).monospacedDigit() }
    static let label = Font.system(size: 15, weight: .medium)
}

extension View {
    func portal(_ theme: Theme, highlight: Color? = nil) -> some View {
        background(theme.panel, in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(highlight ?? theme.line, lineWidth: highlight == nil ? 1 : 2) }
            .contentShape(.rect(cornerRadius: 14))
    }
}
