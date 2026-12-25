import SwiftUI
import OpenDATACore

enum Theme {
    static func accent(_ name: String) -> Color {
        switch name {
        case "espresso": return Color(red: 0.50, green: 0.29, blue: 0.18)
        case "ocean": return Color(red: 0.13, green: 0.46, blue: 0.78)
        case "amber": return Color(red: 0.76, green: 0.48, blue: 0.12)
        default: return Color(red: 0.07, green: 0.48, blue: 0.41) // 经典绿，致敬 OpenHOYI
        }
    }

    static let pressureBlue = Color(red: 0.25, green: 0.46, blue: 0.96)
    static let flowTeal = Color(red: 0.08, green: 0.66, blue: 0.60)
    static let weightGreen = Color(red: 0.16, green: 0.69, blue: 0.34)
    static let tempAmber = Color(red: 0.94, green: 0.63, blue: 0.16)
    static let cardBackground = Color(UIColor.secondarySystemGroupedBackground)
    static let pageBackground = Color(UIColor.systemGroupedBackground)
    static let dangerRed = Color(red: 0.89, green: 0.20, blue: 0.25)
}

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.primary.opacity(0.05), lineWidth: 1))
    }
}

extension View {
    func cardStyle() -> some View { modifier(CardStyle()) }
}
