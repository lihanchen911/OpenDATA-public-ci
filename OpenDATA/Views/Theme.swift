// Color tokens ported 1:1 from OpenHOYI STUDIO (xBloom-style) default interface style:
// TaskProductVisualStyle.kt, TaskShellVisualStyle.kt, StudioVisualComponents.kt,
// HoyiSwitch.kt, MorandiRecipePalette.kt and colors.xml (GPL-2.0-only).
import SwiftUI
import OpenDATACore

enum OHThemeKey: String, CaseIterable {
    case classic
    case seaSalt
    case coffee
    case graphite

    static func fromStored(_ raw: String) -> OHThemeKey {
        switch raw {
        case "seaSalt": return .seaSalt
        case "coffee": return .coffee
        case "graphite": return .graphite
        default: return .classic
        }
    }

    var accent: Color {
        switch self {
        case .classic: return Color(hex: 0x111113)
        case .seaSalt: return Color(hex: 0x215E79)
        case .coffee: return Color(hex: 0x754C36)
        case .graphite: return Color(hex: 0x474E5B)
        }
    }

    var selectedBg: Color { Color(hex: 0xE6E6E2) }

    var title: String {
        switch self {
        case .classic: return "Studio 黑白"
        case .seaSalt: return "海盐蓝"
        case .coffee: return "咖啡棕"
        case .graphite: return "石墨灰"
        }
    }

    var dialArc: Color { accent }
    var switchOn: Color { accent }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

enum Theme {
    // MARK: STUDIO palette (TaskProductVisualStyle Studio + TaskShellVisualStyle Studio)
    static func studioPage(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x000000) : Color(hex: 0xF2F2EF)
    }
    static func shellBg(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x09090B) : Color(hex: 0xEFEFED)
    }
    static func studioCard(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x161618) : Color(hex: 0xFFFFFF)
    }
    static func studioSurface(_ scheme: ColorScheme) -> Color { studioCard(scheme) }
    static func studioInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFFFFFF) : Color(hex: 0x0D0D0F)
    }
    static func shellInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFFFFFF) : Color(hex: 0x111113)
    }
    static func studioMuted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x9A9AA0) : Color(hex: 0x66666B)
    }
    static func studioBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x2A2A2E) : Color(hex: 0xE4E4E0)
    }
    static func shellBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x222226) : Color(hex: 0xDEDEDB)
    }
    static func studioPrimary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFFFFFF) : Color(hex: 0x111113)
    }
    static func studioOnPrimary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x000000) : Color(hex: 0xFFFFFF)
    }
    static func studioSelected(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x26262A) : Color(hex: 0xE6E6E2)
    }
    static func actionIdleBg(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x222226) : Color(hex: 0xEAEAE7)
    }

    // MorandiRecipePalette.kt exact hex values
    static let morandiDustyBlue = Color(hex: 0xA8BED9)
    static let morandiSageGreen = Color(hex: 0xB8C8A6)
    static let morandiWarmOat = Color(hex: 0xDBC6AB)
    static let morandiSoftBlush = Color(hex: 0xDFB4B8)
    static let morandiMistLavender = Color(hex: 0xBEB7D8)
    static let morandiLastChip = Color(hex: 0xD6D6D2)
    static let morandiPalette: [Color] = [
        morandiDustyBlue, morandiSageGreen, morandiWarmOat, morandiSoftBlush, morandiMistLavender
    ]

    static func morandiColor(forCategory index: Int) -> Color {
        let i = ((index % morandiPalette.count) + morandiPalette.count) % morandiPalette.count
        return morandiPalette[i]
    }

    // MARK: Legacy static tokens retained so non-shell sheets share Studio neutrals
    static let surface = Color(hex: 0xFFFFFF)
    static let softCard = Color(hex: 0xF2F2EF)
    static let selectedSoft = Color(hex: 0xE6E6E2)
    static let border = Color(hex: 0xE4E4E0)
    static let stopRed = Color(hex: 0xD9413C)      // mobile_stop_button
    static let dangerRed = Color(hex: 0xC73D38)    // mobile_danger
    static let readyGreen = Color(hex: 0x0B9D70)   // mobile_success
    static let warningBg = Color(hex: 0xFDF3E7)
    static let warningBorder = Color(hex: 0xE8C48C)
    static let pressureBlue = Color(hex: 0x3066D1)
    static let flowTeal = Color(hex: 0x007A78)
    static let tempRed = Color(hex: 0xC73D38)
    static let weightOrange = Color(hex: 0xC77414)
    static let waterGreen = Color(hex: 0x0B9D70)
    static let chartGrid = Color(hex: 0xE4E4E0)
    static let chartAxis = Color(hex: 0x66666B)
    static let chartFutureArea = Color(hex: 0x111113).opacity(0.06)

    static let ink = Color(hex: 0x0D0D0F)
    static let muted = Color(hex: 0x66666B)
    static let textInkStatic = Color(hex: 0x111113)

    static func accent(_ name: String) -> Color {
        OHThemeKey.fromStored(name).accent
    }

    static func pageBg(for scheme: ColorScheme) -> Color { studioPage(scheme) }
    static func mutedInk(for scheme: ColorScheme) -> Color { studioMuted(scheme) }
    static func textInk(for scheme: ColorScheme) -> Color { studioInk(scheme) }
    static func borderColor(for scheme: ColorScheme) -> Color { studioBorder(scheme) }
}

extension View {
    func cardStyle() -> some View {
        self
            .padding(14)
            .background(Color(hex: 0xFFFFFF))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(hex: 0xE4E4E0), lineWidth: 1))
    }

    func studioCardStyle(scheme: ColorScheme, radius: CGFloat = 14) -> some View {
        self
            .background(Theme.studioCard(scheme))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Theme.studioBorder(scheme), lineWidth: 1)
            )
    }
}


struct OHCompactSwitch: View {
    var isOn: Bool
    var onTint: Color
    var width: CGFloat = 34
    var height: CGFloat = 20
    var onTap: () -> Void = {}

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? onTint : Color(hex: 0xD4D4D0))
                Circle().fill(Color.white).padding(2)
            }
            .frame(width: width, height: height)
        }
        .buttonStyle(.plain)
    }
}
