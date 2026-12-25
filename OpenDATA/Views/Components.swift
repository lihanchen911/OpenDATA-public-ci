import SwiftUI
import OpenDATACore
import UIKit

struct MetricBox: View {
    var title: String
    var value: String
    var unit: String = ""
    var color: Color = .primary
    var compact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(compact ? .caption2 : .caption).foregroundStyle(.secondary)
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: compact ? 22 : 29, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
                if !unit.isEmpty { Text(unit).font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.primary.opacity(0.035))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct StatusBadge: View {
    var text: String
    var ok: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(ok ? Color.green : Color.orange).frame(width: 7, height: 7)
            Text(text).font(.caption.weight(.medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background((ok ? Color.green : Color.orange).opacity(0.12))
        .clipShape(Capsule())
    }
}

struct LegendChip: View {
    var text: String
    var color: Color
    var active: Bool = true

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color.opacity(active ? 1 : 0.35)).frame(width: 8, height: 8)
            Text(text).font(.caption2).foregroundStyle(active ? .primary : .secondary)
        }
        .padding(.horizontal, 7).padding(.vertical, 4)
        .background(Color.primary.opacity(0.04))
        .clipShape(Capsule())
    }
}

struct CurveChartView: View {
    var profile: BrewProfile? = nil
    var samples: [BrewSample] = []
    var showTargets: Bool = true
    var showPressure = true
    var showFlow = true
    var showWeight = true
    var showTemp = false
    var compact = false
    var height: CGFloat = 235

    var body: some View {
        Canvas { ctx, size in
            let padL: CGFloat = compact ? 6 : 32
            let padR: CGFloat = compact ? 6 : (showWeight ? 36 : 10)
            let padT: CGFloat = compact ? 6 : 12
            let padB: CGFloat = compact ? 6 : 24
            let plotW = max(1, size.width - padL - padR)
            let plotH = max(1, size.height - padT - padB)

            let targetDuration = profile?.plannedWallDuration ?? 0
            let lastSampleTime = samples.last?.time ?? 0
            let xMax = max(targetDuration, lastSampleTime, compact ? 20 : 20) * 1.06
            let targetPMax = profile?.stages.map { $0.pressure }.max() ?? 12
            let samplePMax = samples.map { $0.pressure }.max() ?? 0
            let yMax = max(12, max(targetPMax, samplePMax) * 1.15)

            let targetW = profile?.finishKind == .weight ? profile?.finishValue ?? 40 : 45
            let sampleW = samples.map { $0.weight }.max() ?? 0
            let weightMax = max(45, max(targetW * 1.35, sampleW * 1.2))

            func point(_ t: Double, _ v: Double, _ scaleMax: Double) -> CGPoint {
                CGPoint(x: padL + CGFloat(min(max(t / xMax, 0), 1)) * plotW,
                        y: padT + plotH - CGFloat(min(max(v / scaleMax, 0), 1)) * plotH)
            }

            // 网格
            for i in 0...4 {
                let y = padT + plotH * CGFloat(i) / 4
                var grid = Path()
                grid.move(to: CGPoint(x: padL, y: y))
                grid.addLine(to: CGPoint(x: size.width - padR, y: y))
                ctx.stroke(grid, with: .color(.primary.opacity(0.08)), lineWidth: 0.7)
            }

            if !compact {
                for i in 0...4 {
                    let val = yMax * Double(4 - i) / 4
                    ctx.draw(Text(String(format: "%.0f", val)).font(.system(size: 9)).foregroundColor(.secondary),
                             at: CGPoint(x: 13, y: padT + plotH * CGFloat(i) / 4))
                    let seconds = Int((xMax * Double(i) / 4).rounded())
                    ctx.draw(Text("\(seconds)s").font(.system(size: 9)).foregroundColor(.secondary),
                             at: CGPoint(x: padL + plotW * CGFloat(i) / 4, y: size.height - 8))
                }
            }

            // 目标阶梯曲线（含浸泡等待归零窗口）
            if showTargets, let p = profile {
                if showPressure { ctx.stroke(stepTargetPath(p: p, axis: 0, xMax: xMax, scaleMax: yMax, point: point), with: .color(Theme.pressureBlue.opacity(0.55)), style: StrokeStyle(lineWidth: compact ? 2.2 : 2.4, dash: [4, 3])) }
                if showFlow { ctx.stroke(stepTargetPath(p: p, axis: 1, xMax: xMax, scaleMax: yMax, point: point), with: .color(Theme.flowTeal.opacity(0.6)), style: StrokeStyle(lineWidth: compact ? 1.8 : 2, dash: [2, 3])) }
                if p.finishKind == .weight && showWeight {
                    // 目标液重参考虚线
                    var ref = Path()
                    ref.move(to: point(0, p.finishValue, weightMax))
                    ref.addLine(to: point(xMax, p.finishValue, weightMax))
                    ctx.stroke(ref, with: .color(Theme.weightGreen.opacity(0.25)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                }
            }

            guard !samples.isEmpty else { return }
            if showPressure {
                let path = polyline(samples.map { point($0.time, $0.pressure, yMax) })
                ctx.stroke(path, with: .color(Theme.pressureBlue), lineWidth: compact ? 2.3 : 2.6)
            }
            if showFlow {
                let path = polyline(samples.map { point($0.time, $0.flow, yMax) })
                ctx.stroke(path, with: .color(Theme.flowTeal), style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
            }
            if showWeight {
                let path = polyline(samples.map { point($0.time, $0.weight, weightMax) })
                ctx.stroke(path, with: .color(Theme.weightGreen), lineWidth: compact ? 2.2 : 2.5)
            }
            if showTemp {
                let path = polyline(samples.map { point($0.time, ($0.temp - 80) / 20 * yMax, yMax) })
                ctx.stroke(path, with: .color(Theme.tempAmber.opacity(0.85)), style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
            }
        }
        .frame(height: height)
        .background(Color.primary.opacity(0.02))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func polyline(_ pts: [CGPoint]) -> Path {
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: first)
        for p in pts.dropFirst() { path.addLine(to: p) }
        return path
    }

    private func stepTargetPath(p: BrewProfile, axis: Int, xMax: Double, scaleMax: Double,
                                point: (Double, Double, Double) -> CGPoint) -> Path {
        var path = Path()
        var cursor = 0.0
        var prevY = 0.0
        path.move(to: point(0, 0, scaleMax))
        for (i, s) in p.stages.enumerated() {
            let val = axis == 0 ? (s.priority == .pressure ? s.pressure : 0) : (s.priority == .flow ? s.flow : 0)
            path.addLine(to: point(cursor, prevY, scaleMax))
            path.addLine(to: point(cursor, val, scaleMax))
            prevY = val
            cursor += Double(s.duration)
            path.addLine(to: point(cursor, val, scaleMax))
            let isLast = i == p.stages.count - 1
            let wait = isLast ? 0 : s.waitAfter
            if wait > 0 {
                path.addLine(to: point(cursor, 0, scaleMax))
                cursor += Double(wait)
                path.addLine(to: point(cursor, 0, scaleMax))
            }
            prevY = isLast || wait > 0 ? 0 : val
        }
        return path
    }
}

private struct SheetURL: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareButtonView: View {
    var title: String
    var url: URL
    var icon: String = "square.and.arrow.up"
    var prominent: Bool = false
    @State private var shareItem: SheetURL?

    var body: some View {
        Button {
            shareItem = SheetURL(url: url)
        } label: {
            if prominent {
                Label(title, systemImage: icon).frame(maxWidth: .infinity).padding(.vertical, 10)
            } else {
                Label(title, systemImage: icon)
            }
        }
        .modifier(ShareButtonStyleModifier(prominent: prominent))
        .sheet(item: $shareItem) { item in
            ActivityShareView(items: [item.url])
                .presentationDetents([.medium, .large])
        }
    }
}

private struct ShareButtonStyleModifier: ViewModifier {
    var prominent: Bool
    func body(content: Content) -> some View {
        if prominent {
            content.buttonStyle(.bordered)
        } else {
            content.buttonStyle(.borderless)
        }
    }
}

struct ActivityShareView: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
