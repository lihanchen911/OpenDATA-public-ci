// Palette & theme values adapted from OpenHOYI (https://github.com/boolean93/openhoyi), GPL-2.0.
// Sources: mobile/src/main/res/values/colors.xml, theme_palettes.xml, shell_colors.xml, TaskProductVisualStyle.kt
import SwiftUI
import OpenDATACore

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

enum OHThemeKey: String, CaseIterable {
    case classic = "classic"
    case seaSalt = "seaSalt"
    case coffee = "coffee"
    case graphite = "graphite"

    static func fromStored(_ raw: String) -> OHThemeKey {
        switch raw {
        case "classic", "seaSalt", "coffee", "graphite": return OHThemeKey(rawValue: raw)!
        case "teal": return .classic
        case "ocean": return .seaSalt
        case "espresso": return .coffee
        default: return .classic
        }
    }

    var title: String {
        switch self {
        case .classic: return "经典绿"
        case .seaSalt: return "海盐蓝"
        case .coffee: return "咖啡棕"
        case .graphite: return "石墨灰"
        }
    }

    var accent: Color {
        switch self {
        case .classic: return Color(hex: 0x087A78)
        case .seaSalt: return Color(hex: 0x215E79)
        case .coffee: return Color(hex: 0x754C36)
        case .graphite: return Color(hex: 0x474E5B)
        }
    }

    var primary: Color {
        switch self {
        case .classic: return Color(hex: 0x006B64)
        case .seaSalt: return Color(hex: 0x215E79)
        case .coffee: return Color(hex: 0x754C36)
        case .graphite: return Color(hex: 0x474E5B)
        }
    }

    var selectedBg: Color {
        switch self {
        case .classic: return Color(hex: 0xE2F0ED)
        case .seaSalt: return Color(hex: 0xDFEFF5)
        case .coffee: return Color(hex: 0xF2E8E0)
        case .graphite: return Color(hex: 0xEAEDF1)
        }
    }

    var switchOn: Color {
        switch self {
        case .classic: return Color(hex: 0x61A98A)
        case .seaSalt: return Color(hex: 0x34748E)
        case .coffee: return Color(hex: 0x865942)
        case .graphite: return Color(hex: 0x596474)
        }
    }

    var dialArc: Color { self == .classic ? Color(hex: 0x02C55B) : accent }
}

enum Theme {
    static func key(_ settings: AppSettings? = nil) -> OHThemeKey { OHThemeKey.fromStored(settings?.accentName ?? "classic") }
    static func accent(_ name: String) -> Color { OHThemeKey.fromStored(name).accent }

    static let pageBackground = Color(hex: 0xF6F4F0)
    static let cardBackground = Color.white
    static let softCard = Color(hex: 0xF3F7F6)
    static let accentSoft = Color(hex: 0xE6F2EF)
    static let selectedSoft = Color(hex: 0xE2F0ED)
    static let ink = Color(hex: 0x1C2631)
    static let muted = Color(hex: 0x647183)
    static let border = Color(hex: 0xE0E5EA)
    static let shellBorder = Color(hex: 0xBDCFCB)
    static let readyGreen = Color(hex: 0x009E48)
    static let success = Color(hex: 0x0B9D70)
    static let dangerRed = Color(hex: 0xC73D38)
    static let stopRed = Color(hex: 0xD9413C)
    static let warningBg = Color(hex: 0xFFF5E8)
    static let warningBorder = Color(hex: 0xEDC58E)

    static let pressureBlue = Color(hex: 0x3066D1)
    static let flowTeal = Color(hex: 0x006B64)
    static let waterGreen = Color(hex: 0x28916B)
    static let weightOrange = Color(hex: 0xCC7027)
    static let coffeePurple = Color(hex: 0x874FB1)
    static let tempRed = Color(hex: 0xB4414C)
    static let chartGrid = Color(hex: 0xE0E1E2)
    static let chartAxis = Color(hex: 0x828990)
    static let chartFutureArea = Color(hex: 0xE6F2EF)

    static let stageColors: [Color] = [Color(hex: 0x006B64), Color(hex: 0x3066D1), Color(hex: 0xA34B00), Color(hex: 0x7941A5)]

    static func surface(for scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x1A2226) : Color.white }
    static func pageBg(for scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x111719) : Color(hex: 0xF6F4F0) }
    static func textInk(for scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0xECF2F0) : Color(hex: 0x1C2631) }
    static func mutedInk(for scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x9AA8A5) : Color(hex: 0x647183) }
    static func borderColor(for scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x2C393E) : Color(hex: 0xE0E5EA) }
}

struct CardStyle: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(Theme.surface(for: scheme))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.borderColor(for: scheme), lineWidth: 1))
    }
}

extension View {
    func cardStyle() -> some View { modifier(CardStyle()) }
}

struct OHCompactSwitch: View {
    var isOn: Bool
    var onTint: Color
    var width: CGFloat = 38
    var height: CGFloat = 22
    var action: () -> Void

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule().fill(isOn ? onTint : Color(hex: 0xD5DDD9))
            Circle().fill(Color.white).padding(2.5)
                .shadow(color: .black.opacity(0.12), radius: 1.5, x: 0, y: 1)
        }
        .frame(width: width, height: height)
        .contentShape(Rectangle().inset(by: -6))
        .onTapGesture { action() }
    }
}

struct ActivityShareView: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
