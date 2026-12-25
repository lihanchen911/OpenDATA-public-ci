// Studio (xBloom-style) visual components ported 1:1 from OpenHOYI StudioVisualComponents.kt,
// HoyiSwitch.kt, MachineHomeView.kt (GPL-2.0-only). Colors, dot pitch, radii and paths match source.
import SwiftUI
import OpenDATACore

// MARK: - StudioNavIconView (24x24 viewBox, stroke 1.9, round cap/join)
struct StudioNavIcon: View {
    let dest: OHDest
    var color: Color = .black

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 24.0
            var c = ctx
            c.translateBy(x: (size.width - 24 * s) / 2, y: (size.height - 24 * s) / 2)
            c.scaleBy(x: s, y: s)
            let style = StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round)

            switch dest {
            case .home:
                var p = Path()
                p.move(to: CGPoint(x: 3, y: 10.5))
                p.addLine(to: CGPoint(x: 12, y: 3))
                p.addLine(to: CGPoint(x: 21, y: 10.5))
                p.addLine(to: CGPoint(x: 21, y: 20))
                p.addQuadCurve(to: CGPoint(x: 20, y: 21), control: CGPoint(x: 21, y: 21))
                p.addLine(to: CGPoint(x: 15, y: 21))
                p.addLine(to: CGPoint(x: 15, y: 15))
                p.addLine(to: CGPoint(x: 9, y: 15))
                p.addLine(to: CGPoint(x: 9, y: 21))
                p.addLine(to: CGPoint(x: 4, y: 21))
                p.addQuadCurve(to: CGPoint(x: 3, y: 20), control: CGPoint(x: 3, y: 21))
                p.closeSubpath()
                c.stroke(p, with: .color(color), style: style)
            case .curves:
                var p = Path()
                p.move(to: CGPoint(x: 3, y: 17))
                p.addLine(to: CGPoint(x: 8, y: 11))
                p.addLine(to: CGPoint(x: 12, y: 14))
                p.addLine(to: CGPoint(x: 17, y: 6))
                p.addLine(to: CGPoint(x: 21, y: 11))
                c.stroke(p, with: .color(color), style: style)
            case .history:
                c.stroke(Path(ellipseIn: CGRect(x: 4, y: 4, width: 16, height: 16)), with: .color(color), style: style)
                var p = Path()
                p.move(to: CGPoint(x: 12, y: 8))
                p.addLine(to: CGPoint(x: 12, y: 12))
                p.addLine(to: CGPoint(x: 15, y: 14))
                c.stroke(p, with: .color(color), style: style)
            case .beans:
                var bc = c
                bc.translateBy(x: 12, y: 12)
                bc.rotate(by: .degrees(-25))
                bc.translateBy(x: -12, y: -12)
                bc.stroke(Path(roundedRect: CGRect(x: 6, y: 3.2, width: 12, height: 17.6), cornerRadius: 6), with: .color(color), style: style)
                var p = Path()
                p.move(to: CGPoint(x: 12, y: 3.5))
                p.addCurve(to: CGPoint(x: 12, y: 20.5), control1: CGPoint(x: 10, y: 8.5), control2: CGPoint(x: 14, y: 15.5))
                bc.stroke(p, with: .color(color), style: style)
            case .scale:
                c.stroke(Path(roundedRect: CGRect(x: 4, y: 6, width: 16, height: 14), cornerRadius: 3), with: .color(color), style: style)
                var p = Path()
                p.move(to: CGPoint(x: 8, y: 10.5))
                p.addLine(to: CGPoint(x: 16, y: 10.5))
                c.stroke(p, with: .color(color), style: style)
            case .grinder:
                // 磨豆机刀盘/机身轮廓：料斗梯形 + 圆柱刀仓 + 出粉短管
                var hopper = Path()
                hopper.move(to: CGPoint(x: 6.5, y: 3.2))
                hopper.addLine(to: CGPoint(x: 17.5, y: 3.2))
                hopper.addLine(to: CGPoint(x: 16.2, y: 7.2))
                hopper.addLine(to: CGPoint(x: 7.8, y: 7.2))
                hopper.closeSubpath()
                c.stroke(hopper, with: .color(color), style: style)
                c.stroke(Path(roundedRect: CGRect(x: 5.5, y: 7.8, width: 13, height: 10.5), cornerRadius: 2.5), with: .color(color), style: style)
                c.stroke(Path(ellipseIn: CGRect(x: 9.6, y: 10.5, width: 4.8, height: 4.8)), with: .color(color), style: style)
                var base = Path()
                base.move(to: CGPoint(x: 4, y: 20.6))
                base.addLine(to: CGPoint(x: 20, y: 20.6))
                c.stroke(base, with: .color(color), style: style)
            case .settings:
                c.stroke(Path(ellipseIn: CGRect(x: 8.8, y: 8.8, width: 6.4, height: 6.4)), with: .color(color), style: style)
                for i in 0..<6 {
                    var gc = c
                    gc.translateBy(x: 12, y: 12)
                    gc.rotate(by: .degrees(Double(i * 60)))
                    gc.translateBy(x: -12, y: -12)
                    var p = Path()
                    p.move(to: CGPoint(x: 12, y: 3.6))
                    p.addLine(to: CGPoint(x: 12, y: 6.2))
                    gc.stroke(p, with: .color(color), style: style)
                }
                c.stroke(Path(ellipseIn: CGRect(x: 5.2, y: 5.2, width: 13.6, height: 13.6)), with: .color(color), style: style)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - StudioActionIcons + minimal shell action glyphs (24x24)
struct StudioGlyph: View {
    let kind: String
    var color: Color = .black

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 24.0
            var c = ctx
            c.translateBy(x: (size.width - 24 * s) / 2, y: (size.height - 24 * s) / 2)
            c.scaleBy(x: s, y: s)
            let stroke = StrokeStyle(lineWidth: kind == "todayMenu" ? 1.85 : 1.8, lineCap: .round, lineJoin: .round)

            switch kind {
            case "todayMenu":
                var back = Path()
                back.move(to: CGPoint(x: 6.5, y: 6.2))
                back.addLine(to: CGPoint(x: 6.5, y: 4.8))
                back.addQuadCurve(to: CGPoint(x: 8.1, y: 3.2), control: CGPoint(x: 6.5, y: 3.2))
                back.addLine(to: CGPoint(x: 18.4, y: 3.2))
                back.addQuadCurve(to: CGPoint(x: 20, y: 4.8), control: CGPoint(x: 20, y: 3.2))
                back.addLine(to: CGPoint(x: 20, y: 16.4))
                back.addQuadCurve(to: CGPoint(x: 18.4, y: 18), control: CGPoint(x: 20, y: 18))
                back.addLine(to: CGPoint(x: 17.5, y: 18))
                c.stroke(back, with: .color(color), style: stroke)
                c.stroke(Path(roundedRect: CGRect(x: 4, y: 6.2, width: 12.8, height: 14.6), cornerRadius: 2.2), with: .color(color), style: stroke)
                for (y, x2) in [(11.4, 16.2), (15.0, 13.8), (17.8, 11.6)] {
                    var l = Path()
                    l.move(to: CGPoint(x: y == 11.4 ? 4.6 : 7.0, y: y))
                    l.addLine(to: CGPoint(x: x2, y: y))
                    c.stroke(l, with: .color(color), style: stroke)
                }
            case "spark":
                func star(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> Path {
                    let k = r * 0.22
                    var p = Path()
                    p.move(to: CGPoint(x: cx, y: cy - r))
                    p.addCurve(to: CGPoint(x: cx + r, y: cy), control1: CGPoint(x: cx + k, y: cy - k), control2: CGPoint(x: cx + k, y: cy - k))
                    p.addCurve(to: CGPoint(x: cx, y: cy + r), control1: CGPoint(x: cx + k, y: cy + k), control2: CGPoint(x: cx + k, y: cy + k))
                    p.addCurve(to: CGPoint(x: cx - r, y: cy), control1: CGPoint(x: cx - k, y: cy + k), control2: CGPoint(x: cx - k, y: cy + k))
                    p.addCurve(to: CGPoint(x: cx, y: cy - r), control1: CGPoint(x: cx - k, y: cy - k), control2: CGPoint(x: cx - k, y: cy - k))
                    p.closeSubpath()
                    return p
                }
                c.fill(star(10.2, 13.4, 7.8), with: .color(color))
                c.fill(star(18.6, 6.0, 3.8), with: .color(color))
            case "edit":
                var box = Path()
                box.move(to: CGPoint(x: 12, y: 4.5))
                box.addLine(to: CGPoint(x: 6.5, y: 4.5))
                box.addQuadCurve(to: CGPoint(x: 4.5, y: 6.5), control: CGPoint(x: 4.5, y: 4.5))
                box.addLine(to: CGPoint(x: 4.5, y: 17.5))
                box.addQuadCurve(to: CGPoint(x: 6.5, y: 19.5), control: CGPoint(x: 4.5, y: 19.5))
                box.addLine(to: CGPoint(x: 17.5, y: 19.5))
                box.addQuadCurve(to: CGPoint(x: 19.5, y: 17.5), control: CGPoint(x: 19.5, y: 19.5))
                box.addLine(to: CGPoint(x: 19.5, y: 12))
                c.stroke(box, with: .color(color), style: stroke)
                var pen = Path()
                pen.move(to: CGPoint(x: 17.6, y: 3.9))
                pen.addLine(to: CGPoint(x: 20.1, y: 6.4))
                pen.addLine(to: CGPoint(x: 11.6, y: 14.9))
                pen.addLine(to: CGPoint(x: 8.8, y: 15.2))
                pen.addLine(to: CGPoint(x: 9.1, y: 12.4))
                pen.closeSubpath()
                c.stroke(pen, with: .color(color), style: stroke)
            case "share":
                var a = Path()
                a.move(to: CGPoint(x: 12, y: 14.5))
                a.addLine(to: CGPoint(x: 12, y: 4.2))
                a.move(to: CGPoint(x: 8.5, y: 7.7))
                a.addLine(to: CGPoint(x: 12, y: 4.2))
                a.addLine(to: CGPoint(x: 15.5, y: 7.7))
                c.stroke(a, with: .color(color), style: stroke)
                var t = Path()
                t.move(to: CGPoint(x: 5.5, y: 11.5))
                t.addLine(to: CGPoint(x: 5.5, y: 17.5))
                t.addQuadCurve(to: CGPoint(x: 7.5, y: 19.5), control: CGPoint(x: 5.5, y: 19.5))
                t.addLine(to: CGPoint(x: 16.5, y: 19.5))
                t.addQuadCurve(to: CGPoint(x: 18.5, y: 17.5), control: CGPoint(x: 18.5, y: 19.5))
                t.addLine(to: CGPoint(x: 18.5, y: 11.5))
                c.stroke(t, with: .color(color), style: stroke)
            case "moon":
                var m = Path()
                m.move(to: CGPoint(x: 20.0, y: 14.5))
                m.addCurve(to: CGPoint(x: 9.5, y: 4.0), control1: CGPoint(x: 17.0, y: 17.8), control2: CGPoint(x: 6.2, y: 7.0))
                m.addCurve(to: CGPoint(x: 20.0, y: 14.5), control1: CGPoint(x: 9.5, y: 17.5), control2: CGPoint(x: 16.8, y: 19.8))
                m.closeSubpath()
                c.stroke(m, with: .color(color), style: stroke)
            case "disconnect":
                var l1 = Path()
                l1.move(to: CGPoint(x: 10, y: 13))
                l1.addLine(to: CGPoint(x: 14, y: 11))
                l1.move(to: CGPoint(x: 6, y: 18))
                l1.addLine(to: CGPoint(x: 3.5, y: 20.5))
                l1.move(to: CGPoint(x: 18, y: 6))
                l1.addLine(to: CGPoint(x: 20.5, y: 3.5))
                l1.move(to: CGPoint(x: 8.5, y: 15.5))
                l1.addLine(to: CGPoint(x: 6, y: 18))
                c.stroke(l1, with: .color(color), style: stroke)
                var l2 = Path()
                l2.move(to: CGPoint(x: 5, y: 9))
                l2.addLine(to: CGPoint(x: 9, y: 5))
                l2.move(to: CGPoint(x: 15, y: 19))
                l2.addLine(to: CGPoint(x: 19, y: 15))
                c.stroke(l2, with: .color(color), style: stroke)
            case "retry":
                var r = Path()
                r.addArc(center: CGPoint(x: 12, y: 12), radius: 7.5, startAngle: .degrees(-50), endAngle: .degrees(230), clockwise: false)
                c.stroke(r, with: .color(color), style: stroke)
                var a = Path()
                a.move(to: CGPoint(x: 17.5, y: 3.5))
                a.addLine(to: CGPoint(x: 18.6, y: 7.8))
                a.addLine(to: CGPoint(x: 14.4, y: 6.9))
                c.stroke(a, with: .color(color), style: stroke)
            default:
                c.stroke(Path(ellipseIn: CGRect(x: 5, y: 5, width: 14, height: 14)), with: .color(color), style: stroke)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - HoyiSwitch Studio branch (52x32 capsule, #111113 on / #D4D4D0 off)
struct StudioSwitch: View {
    let isOn: Bool
    var disabled: Bool = false
    var action: () -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(trackColor)
                    .frame(width: 52, height: 32)
                Circle()
                    .fill(thumbColor)
                    .frame(width: 26, height: 26)
                    .padding(3)
            }
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .frame(minWidth: 52, minHeight: 44)
        .accessibilityAddTraits(.isButton)
    }

    private var trackColor: Color {
        if isOn { return scheme == .dark ? .white : Color(hex: 0x111113) }
        return scheme == .dark ? Color(hex: 0x28282C) : Color(hex: 0xD4D4D0)
    }

    private var thumbColor: Color {
        if isOn { return scheme == .dark ? .black : .white }
        return .white
    }
}

// MARK: - StudioDotMatrixView (5x7 dot matrix, exact glyphs & pitch)
struct StudioDotMatrixView: View {
    var text: String
    var pitch: CGFloat = 4.5
    var color: Color = .black
    var alignStart: Bool = false

    private static let glyphs: [Character: [String]] = [
        "0": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
        "3": ["01110", "10001", "00001", "00110", "00001", "10001", "01110"],
        "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
        "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        "9": ["01110", "10001", "10001", "01111", "00001", "10001", "01110"],
        "D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
        "+": ["00000", "00100", "00100", "11111", "00100", "00100", "00000"],
        ".": ["00", "00", "00", "00", "00", "11", "11"],
        ":": ["00", "11", "11", "00", "11", "11", "00"],
        "-": ["0000", "0000", "0000", "1111", "0000", "0000", "0000"],
        "—": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
        " ": ["00", "00", "00", "00", "00", "00", "00"],
    ]

    private static let fallback = ["00000", "00000", "00000", "11111", "00000", "00000", "00000"]

    private func glyph(_ ch: Character) -> [String] {
        Self.glyphs[ch] ?? Self.fallback
    }

    private func measureDotsWidth(_ s: String, pitch p: CGFloat) -> CGFloat {
        if s.isEmpty { return p * 5 }
        let gap = p * 1.0
        var w: CGFloat = 0
        let chars = Array(s)
        for (i, ch) in chars.enumerated() {
            let cols = CGFloat(glyph(ch)[0].count)
            w += cols * p
            if i < chars.count - 1 { w += gap }
        }
        return w
    }

    var body: some View {
        let naturalW = measureDotsWidth(text, pitch: pitch) + pitch * 0.4
        let naturalH = 7 * pitch + pitch * 0.35
        Canvas { ctx, size in
            guard !text.isEmpty else { return }
            let availW = max(1, size.width)
            let availH = max(1, size.height)
            let baseP = pitch
            let natural = max(1, measureDotsWidth(text, pitch: baseP))
            let scale = min(1.0, min(availW / natural, availH / (7 * baseP)))
            let p = baseP * scale
            let rLit = p * 0.43
            let rDim = p * 0.31
            let gap = p * 1.0
            let totalW = measureDotsWidth(text, pitch: p)
            var x: CGFloat = alignStart ? 0 : max(0, (availW - totalW) / 2)
            let y0 = max(0, (availH - 7 * p) / 2)
            let ink = color
            let dim = color.opacity(30.0 / 255.0)
            for ch in text {
                let g = glyph(ch)
                let cols = g[0].count
                for row in 0..<7 {
                    let bits = Array(g[row])
                    for col in 0..<cols where col < bits.count {
                        let cx = x + CGFloat(col) * p + p * 0.5
                        let cy = y0 + CGFloat(row) * p + p * 0.5
                        let r = bits[col] == "1" ? rLit : rDim
                        let rect = CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r)
                        ctx.fill(Path(ellipseIn: rect), with: .color(bits[col] == "1" ? ink : dim))
                    }
                }
                x += CGFloat(cols) * p + gap
            }
        }
        .frame(width: max(12, naturalW), height: naturalH)
        .accessibilityLabel(text)
    }
}

// MARK: - StudioStageStepperView (7-row liquid dot pillars, pitch 3.6)
enum StudioStagePhase {
    case idle
    case running
    case completed
}

struct StudioStageStepperView: View {
    var total: Int
    var activeIndex: Int
    var phase: StudioStagePhase
    var progress: Double = 0
    var scheme: ColorScheme = .light
    var maxWidthFraction: CGFloat = 0.56
    var containerWidth: CGFloat? = nil

    private var stageCount: Int { min(max(total, 1), 20) }

    private var colsPerPillar: Int {
        switch stageCount {
        case 1: return 14
        case 2: return 9
        case 3: return 7
        case 4: return 6
        case 5: return 5
        case 6, 7: return 4
        case 8...10: return 3
        default: return 2
        }
    }

    private var gapUnits: CGFloat {
        switch stageCount {
        case 1, 2: return 2.4
        case 3: return 2.0
        case 4, 5: return 1.6
        case 6, 7: return 1.4
        case 8...10: return 1.2
        case 11...14: return 1.1
        default: return 0.9
        }
    }

    struct PillarDot {
        let cx: CGFloat
        let cy: CGFloat
        let radius: CGFloat
        let alpha: Double
    }

    private func computeDots(canvasW: CGFloat, canvasH: CGFloat, shimmer: CGFloat, dark: Bool) -> [PillarDot] {
        let p0: CGFloat = 3.6
        let cols = max(1, colsPerPillar)
        let sw0 = CGFloat(cols) * p0
        let sg0 = gapUnits * p0
        let totalW = CGFloat(stageCount) * sw0 + CGFloat(stageCount - 1) * sg0
        let availW = max(1, canvasW)
        let scale = min(1.0, availW / max(1, totalW))
        let p = p0 * scale
        let sw = CGFloat(cols) * p
        let sg = gapUnits * p
        let y0 = max(0, (canvasH - 7 * p) / 2)
        let dimAlpha: Double = 32.0 / 255.0
        let dimR = p * 0.31
        let litR = p * (dark ? 0.415 : 0.435)
        let rawFill: CGFloat = phase == .idle ? 0 : (phase == .completed ? 1 : CGFloat(min(max(progress, 0), 1)))
        let completedBefore = phase == .completed ? stageCount : (phase == .idle ? 0 : min(max(activeIndex, 0), stageCount))
        let activeFillRows = max(0.65, rawFill * 7)
        var out: [PillarDot] = []
        out.reserveCapacity(stageCount * 7 * cols)
        for s in 0..<max(0, stageCount) {
            let sx = CGFloat(s) * (sw + sg)
            let isCompleted = phase == .completed || (phase == .running && s < completedBefore)
            let isActive = phase == .running && s == activeIndex
            for row in 0..<7 {
                let cy = y0 + CGFloat(row) * p + p * 0.5
                let fromBottom = CGFloat(6 - row)
                for col in 0..<cols {
                    let cx = sx + CGFloat(col) * p + p * 0.5
                    var alpha = dimAlpha
                    var radius = dimR
                    if isCompleted {
                        alpha = dark ? 0.933 : 0.91
                        radius = litR
                    } else if isActive {
                        let rowFill = min(max(activeFillRows - fromBottom, 0), 1)
                        let colWave = 0.5 + 0.5 * CGFloat(sin(Double(shimmer) * 2 * Double.pi - Double(col) * 0.9 + Double(fromBottom) * 0.35))
                        let energy: CGFloat
                        if rowFill >= 1 {
                            energy = 1
                        } else if rowFill > 0 {
                            energy = min(max(rowFill * 0.72 + colWave * 0.35, 0.18), 1)
                        } else if fromBottom < activeFillRows + 1.0 {
                            energy = min(0.16 + colWave * 0.22, 1)
                        } else {
                            energy = 0
                        }
                        alpha = min(max(dimAlpha + (1 - dimAlpha) * Double(energy), dimAlpha), 1)
                        radius = dimR + (litR - dimR) * energy
                    }
                    out.append(PillarDot(cx: cx, cy: cy, radius: radius, alpha: alpha))
                }
            }
        }
        return out
    }

    var body: some View {
        let pitch: CGFloat = 3.6
        let cols = max(1, colsPerPillar)
        let totalCols = CGFloat(stageCount * cols) + CGFloat(max(0, stageCount - 1)) * gapUnits
        let naturalW = totalCols * pitch + pitch * 0.4
        let naturalH = 7 * pitch + pitch * 0.35
        let refW = containerWidth ?? UIScreen.main.bounds.width
        let cappedW = min(naturalW, refW * maxWidthFraction)
        let dark = scheme == .dark
        let dotColor = dark ? Color.white : Color.black

        TimelineView(.periodic(from: .now, by: 0.07)) { context in
            Canvas { ctx, size in
                let shimmer = CGFloat(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4)) / 1.4
                let dots = computeDots(canvasW: size.width, canvasH: size.height, shimmer: shimmer, dark: dark)
                for d in dots {
                    let rect = CGRect(x: d.cx - d.radius, y: d.cy - d.radius, width: 2 * d.radius, height: 2 * d.radius)
                    ctx.fill(Path(ellipseIn: rect), with: .color(dotColor.opacity(d.alpha)))
                }
            }
        }
        .frame(width: max(10, cappedW), height: naturalH)
    }
}

// MARK: - StudioLiveTelemetryPanel
struct StudioLiveTelemetryPanel: View {
    var elapsedSeconds: Int?
    var pressureBar: Double
    var weightText: String
    var temperatureText: String
    var stageCount: Int
    var activeStageIndex: Int
    var stagePhase: StudioStagePhase
    var stageProgress: Double
    var containerWidth: CGFloat? = nil

    @Environment(\.colorScheme) private var scheme

    private var stageCaption: String {
        let n = min(max(stageCount, 1), 20)
        switch stagePhase {
        case .idle: return "萃取阶段 · 共 \(n) 段"
        case .running: return "第 \(min(max(activeStageIndex + 1, 1), n))/\(n) 段 · 进行中"
        case .completed: return "已完成 · \(n)/\(n) 段"
        }
    }

    var body: some View {
        let timeText: String = {
            guard let sec = elapsedSeconds else { return "00:00" }
            return String(format: "%02d:%02d", min(max(sec / 60, 0), 99), max(sec % 60, 0))
        }()
        let cleanTemp = temperatureText.replacingOccurrences(of: "°C", with: "").replacingOccurrences(of: "℃", with: "").trimmingCharacters(in: .whitespaces)
        let tempStr = cleanTemp.isEmpty ? "—" : cleanTemp
        let weightStr = weightText.isEmpty ? "—" : weightText

        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 0) {
                metricCell("机器计时", timeText)
                metricCell("压力 bar", String(format: "%.1f", pressureBar)).padding(.leading, 6)
                metricCell("秤读数 g", weightStr).padding(.leading, 6)
                metricCell("温度 °C", tempStr).padding(.leading, 6)
            }
            Rectangle()
                .fill(Theme.studioBorder(scheme))
                .frame(height: 1)
                .padding(.top, 7)
                .padding(.bottom, 7)
            HStack(spacing: 8) {
                Text(stageCaption)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(stagePhase == .running ? Theme.studioInk(scheme) : Theme.studioMuted(scheme))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                StudioStageStepperView(
                    total: stageCount, activeIndex: activeStageIndex,
                    phase: stagePhase, progress: stageProgress, scheme: scheme,
                    maxWidthFraction: containerWidth != nil ? 1.0 : 0.56,
                    containerWidth: containerWidth.map { max(80, $0 - 24) }
                )
            }
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        .studioCardStyle(scheme: scheme, radius: 16)
    }

    private func metricCell(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 10)).foregroundColor(Theme.studioMuted(scheme)).lineLimit(1)
            StudioDotMatrixView(text: value, pitch: 2.7, color: Theme.studioInk(scheme), alignStart: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - StudioBoilerPanel (StudioVisualComponents.kt lines 1120-1301)
struct StudioBoilerPanel: View {
    let heading: String
    let tempC: Double?
    let targetC: Int
    let pressureBar: Double?
    let boilerOn: Bool
    let enabled: Bool
    let onToggle: (Bool) -> Void
    let onStep: (Int) -> Void
    var compact: Bool = false

    @Environment(\.colorScheme) private var scheme

    private var tempString: String {
        guard let t = tempC, machineTempValid else { return "—" }
        return String(format: "%.1f", t)
    }

    private var machineTempValid: Bool {
        guard let t = tempC else { return false }
        return t > 1.0 && t < 200
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(heading)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(Theme.studioMuted(scheme))
                Spacer()
                StudioSwitch(isOn: boilerOn, disabled: !enabled) { onToggle(!boilerOn) }
            }

            HStack(alignment: .bottom, spacing: 6) {
                StudioDotMatrixView(text: tempString, pitch: compact ? 3.9 : 5.0, color: Theme.studioInk(scheme), alignStart: true)
                if tempString != "—" {
                    Text("°C")
                        .font(.system(size: compact ? 12 : 14, weight: .regular))
                        .foregroundColor(Theme.studioMuted(scheme))
                }
                Spacer(minLength: 0)
            }
            .padding(.top, compact ? 4 : 12)
            .padding(.bottom, compact ? 4 : 12)

            HStack {
                Text("压力")
                    .font(.system(size: compact ? 12 : 13, weight: .regular))
                    .foregroundColor(Theme.studioMuted(scheme))
                Spacer()
                Text(pressureBar != nil && enabled ? String(format: "%.1f bar", pressureBar ?? 0) : "—")
                    .font(.system(size: compact ? 13 : 14, weight: .bold).monospacedDigit())
                    .foregroundColor(Theme.studioInk(scheme))
            }
            .padding(.bottom, compact ? 6 : 12)

            HStack(spacing: 0) {
                Button { onStep(-1) } label: {
                    Text("−").font(.system(size: 18, weight: .regular))
                        .foregroundColor(Theme.studioInk(scheme))
                        .frame(width: compact ? 38 : 48, height: compact ? 40 : 48)
                        .background(Theme.studioCard(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: compact ? 8 : 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: compact ? 8 : 9, style: .continuous).stroke(scheme == .light ? Theme.studioBorder(scheme) : Color.clear, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(!enabled)

                Text("目标 \(targetC) °C")
                    .font(.system(size: compact ? 12 : 15, weight: .medium))
                    .foregroundColor(Theme.studioInk(scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.horizontal, 2)
                    .frame(maxWidth: .infinity)

                Button { onStep(1) } label: {
                    Text("+").font(.system(size: 18, weight: .regular))
                        .foregroundColor(Theme.studioInk(scheme))
                        .frame(width: compact ? 38 : 48, height: compact ? 40 : 48)
                        .background(Theme.studioCard(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: compact ? 8 : 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: compact ? 8 : 9, style: .continuous).stroke(scheme == .light ? Theme.studioBorder(scheme) : Color.clear, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
            }
            .padding(compact ? 3 : 4)
            .background(Theme.studioPage(scheme))
            .clipShape(RoundedRectangle(cornerRadius: compact ? 10 : 12, style: .continuous))
        }
        .padding(EdgeInsets(top: compact ? 8 : 12, leading: compact ? 12 : 14, bottom: compact ? 8 : 12, trailing: compact ? 12 : 14))
        .studioCardStyle(scheme: scheme, radius: compact ? 14 : 18)
    }
}

// MARK: - MorandiCoverBadgeView
struct MorandiCoverBadgeView: View {
    var color: Color
    var tag: String
    var count: String
    var cornerRadius: CGFloat = 12
    var size: CGFloat = 50

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(color)
            Text(tag)
                .font(.system(size: min(max(size * 0.165, 8.5), 12), weight: .bold))
                .foregroundColor(Color(hex: 0x101214, alpha: 0.72))
                .padding(6)
            VStack {
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    Text(count)
                        .font(.system(size: max(size * 0.66, 14), weight: .bold))
                        .foregroundColor(Color(hex: 0x101214, alpha: Double(0x38) / 255.0))
                        .padding(.trailing, 4)
                        .padding(.bottom, 2)
                }
            }
        }
        .frame(width: size, height: size)
        .clipped()
    }
}

// MARK: - MorandiRecipeHeroView
struct MorandiRecipeHeroView: View {
    var color: Color
    var eyebrow: String
    var title: String
    var summary: String
    var stageCount: Int

    var body: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(color)

            Text("STAGES")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(Color(hex: 0x101214, alpha: 0x3A / 255.0))
                .padding(.top, 10)
                .padding(.trailing, 16)

            VStack {
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    Text("\(max(stageCount, 1))")
                        .font(.system(size: 72, weight: .bold))
                        .foregroundColor(Color(hex: 0x101214, alpha: 0x26 / 255.0))
                        .padding(.trailing, 16)
                        .padding(.bottom, 4)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(eyebrow)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(hex: 0x101214, alpha: 0xB8 / 255.0))
                Text(title)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(Color(hex: 0x101214, alpha: 0xE8 / 255.0))
                    .lineLimit(3)
                Text(summary)
                    .font(.system(size: 14))
                    .foregroundColor(Color(hex: 0x101214, alpha: 0xC8 / 255.0))
                    .lineLimit(3)
            }
            .padding(EdgeInsets(top: 14, leading: 18, bottom: 14, trailing: 92))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - StudioSpecStripView
struct StudioSpecStripView: View {
    var items: [(String, String)]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, pair in
                VStack(spacing: 2) {
                    Text(pair.0)
                        .font(.system(size: 10))
                        .foregroundColor(Theme.studioMuted(scheme))
                        .lineLimit(1)
                    Text(pair.1)
                        .font(.system(size: 14, weight: .bold).monospacedDigit())
                        .foregroundColor(Theme.studioInk(scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(EdgeInsets(top: 12, leading: 8, bottom: 12, trailing: 8))
        .studioCardStyle(scheme: scheme, radius: 14)
    }
}

// MARK: - StudioStageBarGraphView
struct StudioStageBarItem: Identifiable {
    var id: Int
    var topLabel: String
    var fraction: Double
    var waterLabel: String
    var footLabel: String
}

struct StudioStageBarGraphView: View {
    let stages: [StudioStageBarItem]
    @State private var highlighted: Int? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let compact = true
        let barArea: CGFloat = 128
        let scrollable = stages.count > 4
        let activeIdx = highlighted ?? (stages.count > 1 ? 1 : 0)
        let dark = scheme == .dark
        let barIdle = dark ? Color(hex: 0x35373E) : Color(hex: 0xC9C9C4)
        let barActive = dark ? Color.white : Color(hex: 0x111113)

        let content = HStack(alignment: .bottom, spacing: 0) {
            ForEach(stages) { st in
                VStack(spacing: 0) {
                    Text(st.topLabel)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Theme.studioInk(scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    ZStack(alignment: .bottom) {
                        HStack {
                            Rectangle().fill(dark ? Color.white.opacity(0x16 / 255.0) : Color.black.opacity(0x16 / 255.0)).frame(width: 1)
                            Spacer(minLength: 0)
                            Rectangle().fill(dark ? Color.white.opacity(0x16 / 255.0) : Color.black.opacity(0x16 / 255.0)).frame(width: 1)
                        }
                        .padding(.top, 8)
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(st.id == activeIdx ? barActive : barIdle)
                            .frame(height: (barArea * min(max(st.fraction, 0.24), 0.94)).rounded())
                            .padding(.horizontal, trackSidePad(count: stages.count, scrollable: scrollable))
                    }
                    .frame(height: barArea + 8)
                    .padding(.top, 4)
                    .padding(.horizontal, 4)
                    Text(st.waterLabel)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Theme.studioInk(scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.top, 6)
                    Text(st.footLabel)
                        .font(.system(size: 12))
                        .foregroundColor(Theme.studioMuted(scheme))
                        .lineLimit(1)
                }
                .frame(minWidth: scrollable ? 64 : 0, maxWidth: scrollable ? nil : .infinity)
                .contentShape(Rectangle())
                .onTapGesture { highlighted = st.id }
            }
        }

        Group {
            if scrollable {
                ScrollView(.horizontal, showsIndicators: false) { content }
            } else {
                content
            }
        }
    }

    private func trackSidePad(count: Int, scrollable: Bool) -> CGFloat {
        if scrollable { return 14 }
        if count <= 2 { return 32 }
        if count == 3 { return 20 }
        return 12
    }
}

// MARK: - CurveEditorSegments Studio branch (capsule pill segmented control)
struct StudioCapsuleSegments<Option: Hashable>: View {
    let firstTitle: String
    let secondTitle: String
    let options: (Option, Option)
    @Binding var selection: Option

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Theme.studioPage(scheme))
            GeometryReader { geo in
                Capsule()
                    .fill(Theme.studioPrimary(scheme))
                    .frame(width: max(0, geo.size.width / 2 - 2), height: max(0, geo.size.height - 16))
                    .offset(x: selection == options.1 ? geo.size.width / 2 + 1 : 1, y: 8)
                    .animation(.easeOut(duration: 0.17), value: selection)
            }
            HStack(spacing: 0) {
                optionButton(firstTitle, value: options.0)
                optionButton(secondTitle, value: options.1)
            }
        }
        .frame(height: 44)
    }

    private func optionButton(_ title: String, value: Option) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.17)) { selection = value }
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(selection == value ? Theme.studioOnPrimary(scheme) : Theme.studioMuted(scheme))
                .frame(maxWidth: .infinity)
                .frame(height: 34)
        }
        .buttonStyle(.plain)
    }
}


// MARK: - TaskLayoutPolicy.kt STUDIO navigation/two-pane policy
enum StudioLayoutPolicy {
    static func useRail(size: CGSize) -> Bool {
        size.width > size.height && size.width >= 600
    }
    static func railWidth(size: CGSize) -> CGFloat { 108 }
    static func isPhoneLandscapeHeight(size: CGSize) -> Bool {
        size.width > size.height && size.height <= 520
    }
    static func compactLandscapeExtraction(size: CGSize) -> Bool {
        size.width > size.height && size.height <= 500
    }
}
