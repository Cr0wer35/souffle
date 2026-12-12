import SwiftUI

/// Palette des maquettes : gamme citron (50 → 950) et neutres.
enum Theme {
    static let lime50 = Color(hex: 0xF6FEE7)
    static let lime100 = Color(hex: 0xEAFCCB)
    static let lime200 = Color(hex: 0xD6FA9C)
    static let lime400 = Color(hex: 0x9DE833)
    static let lime600 = Color(hex: 0x64AB0C)
    static let lime700 = Color(hex: 0x497D0E)
    static let lime950 = Color(hex: 0x192E05)

    static let ink = Color(hex: 0x141414)
    static let surface = Color(hex: 0xF4F5F1)
    static let border = Color(hex: 0xE2E5DD)
    static let secondaryText = Color(hex: 0x5C5F58)
    static let muted = Color(hex: 0xA3A69E)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
