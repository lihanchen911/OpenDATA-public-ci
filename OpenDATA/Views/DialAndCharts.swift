// BoilerTemperatureDial geometry & drawing adapted 1:1 from OpenHOYI
// mobile/src/main/kotlin/io/openhoyi/mobile/BoilerTemperatureDial.kt (GPL-2.0).
import SwiftUI
import OpenDATACore

struct BoilerTemperatureDial: View {
    var heading: String
    var current: Double?
    var target: Double?
    var bottomLine: String
    var isOn: Bool
    var steam: Bool
    var accent: OHThemeKey
    var busy: Bool
    var onToggle: (Bool) -> Void
    var onStep: (Int) -> Void

    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { scheme == .dark }
    private var faceFill: Color { dark ? Color(hex: 0x152322) : Color(hex: 0xF5FAF7) }
    private var dialInk: Color { dark ? Color(hex: 0xDFF5EC) : Color(hex: 0x102F2C) }
    private var marksColor: Color { dark ? Color(hex: 0x839F98) : Color(hex: 0x90B1A6) }
    private var ruleColor: Color { dark ? Color(hex: 0x456360) : Color(hex: 0xC9DFD6) }
    private var stripFill: Color { dark ? Color(hex: 0x254440) : Color(hex: 0xE4F4ED) }
    private var trackColor: Color { dark ? Color(hex: 0x3B4B4C) : Color(hex: 0xE2E6E3) }
    private var arcColor: Color { accent.dialArc }
    private var switchTint: Color { accent.switchOn }

    /// OpenHOYI homeBoilerArcFraction with DIAL_FLOOR_C = 30°C.
    private var arcFraction: CGFloat {
        guard let c = current, let t = target, t > 30 else { return 0 }
        return CGFloat(max(0, min(1, (c - 30.0) / (t - 30.0))))
    }

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            ZStack {
                Canvas { ctx, _ in
                    drawStatic(ctx: ctx, d: d)
                }
                // Heading
                Text(heading)
                    .font(.system(size: max(10, d * 0.064), weight: .bold))
                    .foregroundStyle(dialInk)
                    .lineLimit(1)
                    .position(x: d * 0.425, y: d * 0.244)

                // Power switch
                OHCompactSwitch(isOn: isOn, onTint: switchTint, width: d * 0.135, height: d * 0.078) {
                    if !busy { onToggle(!isOn) }
                }
                .opacity(busy ? 0.5 : 1)
                .position(x: d * 0.742, y: d * 0.244)

                // Large temperature reading with smaller unit (OpenHOYI RelativeSizeSpan 0.53)
                temperatureText(d: d)
                    .position(x: d * 0.5, y: d * 0.427)

                // Target text inside mint strip between − and +
                Text(target.map { "目标 \(Int($0.rounded()))°C" } ?? "目标 —")
                    .font(.system(size: max(9, d * 0.062), weight: .medium))
                    .foregroundStyle(dialInk)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                    .frame(width: d * 0.35)
                    .position(x: d * 0.5, y: d * 0.645)

                // Decrease / Increase circular buttons
                stepButton(symbol: "−", delta: -1, d: d)
                    .position(x: d * 0.232, y: d * 0.645)
                stepButton(symbol: "+", delta: 1, d: d)
                    .position(x: d * 0.768, y: d * 0.645)

                // Bottom status / pressure line
                Text(bottomLine)
                    .font(.system(size: max(10, d * 0.068), weight: .medium))
                    .foregroundStyle(dialInk.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: d * 0.64)
                    .position(x: d * 0.5, y: d * 0.832)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    @ViewBuilder
    private func temperatureText(d: CGFloat) -> some View {
        if let c = current {
            let num = Text(String(format: "%.1f", c))
                .font(.system(size: max(20, d * 0.176), weight: .regular, design: .rounded))
                .foregroundStyle(dialInk)
            let unit = Text(" °C")
                .font(.system(size: max(11, d * 0.176 * 0.53), weight: .regular))
                .foregroundStyle(dialInk)
            HStack(alignment: .lastTextBaseline, spacing: 0) { num; unit }
        } else {
            Text("—")
                .font(.system(size: max(22, d * 0.18)))
                .foregroundStyle(dialInk)
        }
    }

    private func stepButton(symbol: String, delta: Int, d: CGFloat) -> some View {
        let diam = max(30, d * 0.215)
        return ZStack {
            Circle().fill(dark ? Color(hex: 0x2B4944) : Color.white)
                .shadow(color: .black.opacity(dark ? 0 : 0.08), radius: 3, x: 0, y: 1.5)
            Text(symbol)
                .font(.system(size: d * 0.115, weight: .medium))
                .foregroundStyle(dark ? Color(hex: 0xC9F2E5) : Color(hex: 0x104C3E))
        }
        .frame(width: diam, height: diam)
        .contentShape(Circle().inset(by: -5))
        .opacity(busy ? 0.45 : 1)
        .onTapGesture { if !busy { onStep(delta) } }
    }

    private func drawStatic(ctx: GraphicsContext, d: CGFloat) {
        // 1. Circle background with subtle vertical gradient
        let circleRect = CGRect(x: d * (0.5 - 0.494), y: d * (0.5 - 0.494), width: d * 0.988, height: d * 0.988)
        let grad = Gradient(colors: dark ? [Color(hex: 0x1B302E), faceFill] : [Color(hex: 0xFBFEFA), faceFill])
        ctx.fill(Path(ellipseIn: circleRect), with: .linearGradient(grad, startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: d)))
        ctx.stroke(Path(ellipseIn: circleRect), with: .color(ruleColor), lineWidth: 1)

        let center = CGPoint(x: d * 0.5, y: d * 0.5)
        let r = d * 0.459
        // 2. Arc track 148° sweep 244° (clockwise via screen y-down sin/cos)
        func arcPoint(_ angleDeg: CGFloat, radius: CGFloat) -> CGPoint {
            let a = angleDeg * .pi / 180
            return CGPoint(x: center.x + radius * cos(a), y: center.y + radius * sin(a))
        }
        var track = Path()
        let steps = 120
        for s in 0...steps {
            let ang = 148.0 + 244.0 * Double(s) / Double(steps)
            let p = arcPoint(CGFloat(ang), radius: r)
            if s == 0 { track.move(to: p) } else { track.addLine(to: p) }
        }
        ctx.stroke(track, with: .color(trackColor), style: StrokeStyle(lineWidth: d * 0.026, lineCap: .round))

        // 3. Active arc fraction
        let f = arcFraction
        if f > 0.002 {
            var active = Path()
            let n = max(2, Int(Double(steps) * Double(f)))
            for s in 0...n {
                let ang = 148.0 + 244.0 * Double(f) * Double(s) / Double(n)
                let p = arcPoint(CGFloat(ang), radius: r)
                if s == 0 { active.move(to: p) } else { active.addLine(to: p) }
            }
            ctx.stroke(active, with: .color(arcColor), style: StrokeStyle(lineWidth: d * 0.026, lineCap: .round))
        }

        // 4. 25 radial ticks: step -12..12, angle 270 + step*10
        var majorTicks = Path()
        var minorTicks = Path()
        for step in -12...12 {
            let ang = (270.0 + Double(step) * 10.0) * Double.pi / 180.0
            let major = step == 0 || abs(step) == 5 || abs(step) == 9
            let outer = d * 0.435
            let inner = outer - d * (major ? 0.024 : 0.015)
            let p1 = CGPoint(x: center.x + CGFloat(cos(ang)) * inner, y: center.y + CGFloat(sin(ang)) * inner)
            let p2 = CGPoint(x: center.x + CGFloat(cos(ang)) * outer, y: center.y + CGFloat(sin(ang)) * outer)
            if major { majorTicks.move(to: p1); majorTicks.addLine(to: p2) }
            else { minorTicks.move(to: p1); minorTicks.addLine(to: p2) }
        }
        ctx.stroke(minorTicks, with: .color(marksColor), lineWidth: d * 0.003)
        ctx.stroke(majorTicks, with: .color(dialInk), lineWidth: d * 0.005)

        // 5. Mint target strip
        let stripH = d * 0.142
        let stripRect = CGRect(x: d * 0.143, y: d * 0.65 - stripH / 2, width: d * 0.714, height: stripH)
        ctx.fill(Path(roundedRect: stripRect, cornerRadius: stripH / 2), with: .color(stripFill))

        // 6. Divider rules
        var rules = Path()
        rules.move(to: CGPoint(x: d * 0.202, y: d * 0.319)); rules.addLine(to: CGPoint(x: d * 0.798, y: d * 0.319))
        rules.move(to: CGPoint(x: d * 0.202, y: d * 0.762)); rules.addLine(to: CGPoint(x: d * 0.798, y: d * 0.762))
        rules.move(to: CGPoint(x: d * 0.615, y: d * 0.216)); rules.addLine(to: CGPoint(x: d * 0.615, y: d * 0.282))
        rules.move(to: CGPoint(x: d * 0.309, y: d * 0.61)); rules.addLine(to: CGPoint(x: d * 0.309, y: d * 0.69))
        rules.move(to: CGPoint(x: d * 0.691, y: d * 0.61)); rules.addLine(to: CGPoint(x: d * 0.691, y: d * 0.69))
        ctx.stroke(rules, with: .color(ruleColor), lineWidth: max(0.8, d * 0.003))

        // 7. Top-left brew cup / steam cloud icon (Kotlin canvas path verbatim)
        var iconCtx = ctx
        do {
            iconCtx.translateBy(x: d * 0.205, y: d * 0.203)
            iconCtx.scaleBy(x: d * 0.072 / 100.0, y: d * 0.064 / 100.0)
            var icon = Path()
            if steam {
                icon.move(to: CGPoint(x: 20, y: 53))
                icon.addCurve(to: CGPoint(x: 25, y: 25), control1: CGPoint(x: 1, y: 48), control2: CGPoint(x: 6, y: 26))
                icon.addCurve(to: CGPoint(x: 75, y: 25), control1: CGPoint(x: 28, y: -5), control2: CGPoint(x: 70, y: -3))
                icon.addCurve(to: CGPoint(x: 81, y: 53), control1: CGPoint(x: 94, y: 25), control2: CGPoint(x: 101, y: 48))
                icon.closeSubpath()
                iconCtx.stroke(icon, with: .color(dialInk), style: StrokeStyle(lineWidth: 8, lineJoin: .round))
                for x in [34.0, 50.0, 66.0] {
                    var w = Path()
                    w.move(to: CGPoint(x: x, y: 48))
                    w.addCurve(to: CGPoint(x: x - 2, y: 90), control1: CGPoint(x: x - 11, y: 62), control2: CGPoint(x: x + 7, y: 69))
                    iconCtx.stroke(w, with: .color(dialInk), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                }
            } else {
                icon.addRoundedRect(in: CGRect(x: 20, y: 12, width: 49, height: 54), cornerSize: CGSize(width: 9, height: 9))
                icon.move(to: CGPoint(x: 70, y: 22))
                icon.addCurve(to: CGPoint(x: 70, y: 55), control1: CGPoint(x: 100, y: 16), control2: CGPoint(x: 99, y: 57))
                icon.move(to: CGPoint(x: 11, y: 83)); icon.addLine(to: CGPoint(x: 87, y: 83))
                iconCtx.stroke(icon, with: .color(dialInk), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

// MARK: - Stage sparkline & target bar chart (OpenHOYI curve-library-v2 style)

/// Step target sparkline for curve cards (horizontal step levels with soak drops).
struct StageSparkline: View {
    var profile: BrewProfile
    var color: Color
    var useFlow: Bool = false
    var height: CGFloat = 34

    private func buildPath(w: CGFloat, h: CGFloat) -> Path {
        let stages = profile.stages
        let total = max(1.0, stages.reduce(0.0) { $0 + Double($1.duration + (stages.last?.id == $1.id ? 0 : $1.waitAfter)) })
        let vals = stages.map { useFlow ? $0.flow : ($0.priority == .pressure ? $0.pressure : $0.flow) }
        let maxV = max(vals.max() ?? 1, 1)
        var p = Path()
        var x = 0.0
        let baseline = h - 3
        p.move(to: CGPoint(x: 2, y: baseline))
        for (idx, st) in stages.enumerated() {
            let dur = Double(st.duration)
            let x2 = 2 + (w - 4) * CGFloat(x / total)
            let x3 = 2 + (w - 4) * CGFloat((x + dur) / total)
            let val = useFlow ? st.flow : (st.priority == .pressure ? st.pressure : st.flow)
            let y = baseline - (h - 8) * CGFloat(max(0, val) / maxV)
            p.addLine(to: CGPoint(x: x2, y: baseline))
            p.addLine(to: CGPoint(x: x2, y: y))
            p.addLine(to: CGPoint(x: x3, y: y))
            x += dur
            if idx < stages.count - 1 && st.waitAfter > 0 {
                x += Double(st.waitAfter)
                let xw = 2 + (w - 4) * CGFloat(x / total)
                p.addLine(to: CGPoint(x: xw, y: baseline))
            }
        }
        p.addLine(to: CGPoint(x: w - 2, y: baseline))
        return p
    }

    var body: some View {
        GeometryReader { geo in
            let path = buildPath(w: geo.size.width, h: min(geo.size.height, height))
            ZStack {
                path.fill(color.opacity(0.08))
                path.stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(height: height)
    }
}

/// Horizontal segment target chart matching OpenHOYI curve-library-v2 right panel.
struct StageTargetChart: View {
    @Environment(\.colorScheme) private var scheme
    var profile: BrewProfile
    var accent: Color? = nil
    var height: CGFloat = 190
    var showsFootnote: Bool = true
    @State private var flowMode: Bool = false

    init(profile: BrewProfile, accent: Color? = nil, height: CGFloat = 190, showsFootnote: Bool = true) {
        self.profile = profile
        self.accent = accent
        self.height = height
        self.showsFootnote = showsFootnote
    }

    var body: some View {
        let gridColor = scheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.10)
        let axisColor = Theme.studioMuted(scheme)
        let barColorBase = accent ?? Theme.studioPrimary(scheme)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(flowMode ? "流量 / ml/s" : "压力 / bar")
                    .font(.caption).foregroundStyle(axisColor)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Picker("", selection: $flowMode) {
                    Text("压力").tag(false)
                    Text("流量").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 124)
            }
            .frame(maxWidth: .infinity)

            Canvas { ctx, size in
                let leftPad: CGFloat = 30
                let bottomPad: CGFloat = 24
                let topPad: CGFloat = 20
                let plotW = max(0, size.width - leftPad - 8)
                let plotH = max(0, size.height - bottomPad - topPad)
                let stages = profile.stages
                guard !stages.isEmpty, size.width > 40, size.height > 40 else { return }

                let vals: [Double] = stages.map { s in
                    if flowMode { return s.priority == .flow ? s.flow : 0 }
                    return s.priority == .pressure ? s.pressure : 0
                }
                let rawMax = max(vals.max() ?? 0, flowMode ? 6 : 12)
                let yMax = max(0.1, ceil(rawMax / 3.0) * 3.0)

                // horizontal grid lines (subtle in both light & dark STUDIO)
                for g in 0...4 {
                    let v = yMax * Double(g) / 4.0
                    let y = topPad + plotH * (1 - CGFloat(g) / 4.0)
                    var grid = Path()
                    grid.move(to: CGPoint(x: leftPad, y: y))
                    grid.addLine(to: CGPoint(x: leftPad + plotW, y: y))
                    ctx.stroke(grid, with: .color(gridColor), lineWidth: 1)
                    let label = Text(g == 0 ? "0" : String(format: v.truncatingRemainder(dividingBy: 1) == 0 ? "%.0f" : "%.1f", v))
                        .font(.system(size: 10)).foregroundColor(axisColor)
                    ctx.draw(ctx.resolve(label), at: CGPoint(x: leftPad / 2, y: y))
                }

                let segW = plotW / CGFloat(stages.count)
                for (i, s) in stages.enumerated() {
                    let x1 = leftPad + segW * CGFloat(i) + 4
                    let x2 = leftPad + segW * CGFloat(i + 1) - 8
                    let v = vals[i]
                    let y = topPad + plotH * (1 - CGFloat(min(max(v, 0), yMax) / yMax))
                    var seg = Path()
                    seg.move(to: CGPoint(x: x1, y: y))
                    seg.addLine(to: CGPoint(x: x2, y: y))
                    let barColor: Color = flowMode ? (scheme == .dark ? Color(hex: 0x34C79A) : Theme.waterGreen) : barColorBase
                    ctx.stroke(seg, with: .color(barColor), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    let dotRect = CGRect(x: x2 - 4, y: y - 4, width: 8, height: 8)
                    ctx.fill(Path(ellipseIn: dotRect), with: .color(barColor))
                    let barLabel = Text(String(format: "%.1f%@", v, flowMode ? "ml/s" : " bar"))
                        .font(.system(size: 10.5, weight: .semibold)).foregroundColor(barColor)
                    ctx.draw(ctx.resolve(barLabel), at: CGPoint(x: (x1 + x2) / 2 + 4, y: y - 11))
                    let xLabel = Text("阶段 \(i + 1)")
                        .font(.system(size: 10)).foregroundColor(axisColor)
                    ctx.draw(ctx.resolve(xLabel), at: CGPoint(x: (leftPad + segW * CGFloat(i) + leftPad + segW * CGFloat(i + 1)) / 2, y: size.height - 9))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)

            if showsFootnote {
                Text("阶段目标示意，不代表实际时间走势。")
                    .font(.caption2).foregroundStyle(axisColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Live multi-series curve chart

struct CurveChartView: View {
    var profile: BrewProfile? = nil
    var samples: [BrewSample] = []
    var showTargets: Bool = true
    var showWeight: Bool = true
    var compact: Bool = false
    var height: CGFloat = 220
    var overlayProfile: BrewProfile? = nil
    var showFlow: Bool = false
    var showTemp: Bool = false

    private var effectiveProfile: BrewProfile? { overlayProfile ?? profile }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Canvas { ctx, _ in
                let leftPad: CGFloat = compact ? 2 : 26
                let rightPad: CGFloat = compact ? 2 : (showWeight && !samples.isEmpty ? 24 : 8)
                let topPad: CGFloat = compact ? 3 : 12
                let bottomPad: CGFloat = compact ? 2 : 20
                let pw = max(10, w - leftPad - rightPad)
                let ph = max(10, h - topPad - bottomPad)

                let maxTime: Double = {
                    let sampleMax = samples.last?.time ?? 0
                    let profMax = (showTargets ? (effectiveProfile?.totalDuration ?? 0) : 0)
                    return max(10, max(sampleMax, profMax) * 1.04)
                }()
                let maxWeight: Double = max(20, (samples.map { $0.weight }.max() ?? 36) * 1.2)
                let maxFlow: Double = max(6, samples.map { $0.flow }.max() ?? 6)
                let maxTemp: Double = max(100, samples.map { $0.temp }.max() ?? 95)

                func xOf(_ t: Double) -> CGFloat { leftPad + pw * CGFloat(min(1, max(0, t / maxTime))) }
                func yBar(_ v: Double) -> CGFloat { topPad + ph * (1 - CGFloat(min(1, max(0, v / 12.0)))) }

                if !compact {
                    // grid + pressure axis labels
                    for b in stride(from: 0.0, through: 12.0, by: 3.0) {
                        let y = yBar(b)
                        var g = Path(); g.move(to: CGPoint(x: leftPad, y: y)); g.addLine(to: CGPoint(x: leftPad + pw, y: y))
                        ctx.stroke(g, with: .color(Theme.chartGrid), lineWidth: 1)
                        ctx.draw(ctx.resolve(Text("\(Int(b))").font(.system(size: 9)).foregroundColor(Theme.chartAxis)),  at: CGPoint(x: leftPad - 13, y: y))
                    }
                    if showWeight {
                        for f in [0.0, 0.5, 1.0] {
                            let y = yBar(12 * f)
                            ctx.draw(ctx.resolve(Text("\(Int(maxWeight * f))").font(.system(size: 9)).foregroundColor(Theme.weightOrange)),
                                     at: CGPoint(x: leftPad + pw + 12, y: y))
                        }
                    }
                    for frac in [0.0, 0.5, 1.0] {
                        let tx = leftPad + pw * frac
                        ctx.draw(ctx.resolve(Text("\(Int(maxTime * frac))s").font(.system(size: 9)).foregroundColor(Theme.chartAxis)),  at: CGPoint(x: tx, y: h - 8))
                    }
                }

                // Target profile step line + future area
                if showTargets, let prof = effectiveProfile, !prof.stages.isEmpty {
                    var targetLine = Path()
                    var area = Path()
                    var t = 0.0
                    let firstY = yBar(prof.targetPoint(at: 0).pressure)
                    targetLine.move(to: CGPoint(x: xOf(0), y: firstY))
                    area.move(to: CGPoint(x: xOf(0), y: yBar(0)))
                    area.addLine(to: CGPoint(x: xOf(0), y: firstY))
                    let samplesCount = max(60, Int(prof.totalDuration * 3))
                    for k in 0...samplesCount {
                        let tt = prof.totalDuration * Double(k) / Double(samplesCount)
                        let tp = prof.targetPoint(at: tt)
                        let pt = CGPoint(x: xOf(tt), y: yBar(tp.pressure))
                        targetLine.addLine(to: pt)
                        area.addLine(to: pt)
                        t = tt
                    }
                    area.addLine(to: CGPoint(x: xOf(t), y: yBar(0)))
                    area.closeSubpath()
                    ctx.fill(area, with: .color(Theme.chartFutureArea))
                    ctx.stroke(targetLine, with: .color(Theme.flowTeal.opacity(0.85)), style: StrokeStyle(lineWidth: compact ? 1.5 : 2, lineCap: .round, lineJoin: .round))
                }

                guard !samples.isEmpty else { return }

                func seriesPath(_ valueFn: (BrewSample) -> CGFloat) -> Path {
                    var p = Path()
                    for (idx, s) in samples.enumerated() {
                        let pt = CGPoint(x: xOf(s.time), y: valueFn(s))
                        if idx == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                    return p
                }

                if showTemp {
                    let tp = seriesPath { s in topPad + ph * (1 - CGFloat((s.temp - 80) / (maxTemp - 80 > 0 ? maxTemp - 80 : 20))) }
                    ctx.stroke(tp, with: .color(Theme.tempRed), style: StrokeStyle(lineWidth: 1.6))
                }
                if showFlow {
                    let fp = seriesPath { s in topPad + ph * (1 - CGFloat(s.flow / maxFlow)) }
                    ctx.stroke(fp, with: .color(Theme.flowTeal), style: StrokeStyle(lineWidth: 1.8))
                }
                if showWeight {
                    let wp = seriesPath { s in topPad + ph * (1 - CGFloat(s.weight / maxWeight)) }
                    ctx.stroke(wp, with: .color(Theme.waterGreen), style: StrokeStyle(lineWidth: 2))
                }
                // Pressure main series last (on top)
                let pp = seriesPath { s in yBar(s.pressure) }
                ctx.stroke(pp, with: .color(Theme.pressureBlue), style: StrokeStyle(lineWidth: compact ? 2 : 2.4, lineCap: .round, lineJoin: .round))

                if !compact, let last = samples.last {
                    // Current time cursor line & label
                    var cursor = Path()
                    cursor.move(to: CGPoint(x: xOf(last.time), y: topPad))
                    cursor.addLine(to: CGPoint(x: xOf(last.time), y: topPad + ph))
                    ctx.stroke(cursor, with: .color(Theme.muted.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
        }
        .frame(height: compact ? height : max(90, height))
        .background(compact ? Color.clear : Theme.softCard.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: compact ? 8 : 12))
    }
}
