// Adapted from OpenHOYI (https://github.com/boolean93/openhoyi), GPL-2.0.
// Vector path data taken verbatim from OpenHOYI mobile/src/main/res/drawable/*.xml.
import SwiftUI

struct OHIconPart {
    let pathData: String
    let isFill: Bool
    let hasStroke: Bool
    let strokeWidth: Double
    let viewportWidth: Double
    let viewportHeight: Double
}

enum OHSets {
    static let icons: [String: [OHIconPart]] = [
        "nav_home": [
            
        ],
        "nav_curves": [
            
        ],
        "nav_history": [
            
        ],
        "nav_beans": [
            
        ],
        "nav_scale": [
            
        ],
        "nav_settings": [
            
        ],
        "settings_category_ai": [
            
        ],
        "settings_category_appearance": [
            
        ],
        "settings_category_machine": [
            
        ],
        "settings_category_device": [
            
        ],
        "settings_category_maintenance": [
            
        ],
        "settings_category_brewing": [
            
        ],
        "ic_device_coffee_scale": [
            
        ],
        "ic_device_espresso_machine": [
            
        ],
        "ic_device_open_mcp": [
            
        ],
        "ic_more_vert": [
            
        ],
        "nav_extraction": [
            
        ]
    ]
}

struct OHVectorIcon: View {
    var name: String
    var color: Color = Color(hex: 0x1C2631)

    var body: some View {
        Canvas { ctx, size in
            let parts = OHSets.icons[name] ?? []
            for part in parts {
                let raw = OHPathParser.parse(part.pathData, viewportWidth: part.viewportWidth, viewportHeight: part.viewportHeight)
                let sx = size.width / part.viewportWidth
                let sy = size.height / part.viewportHeight
                let scaled = raw.applying(CGAffineTransform(scaleX: sx, y: sy))
                if part.isFill {
                    ctx.fill(scaled, with: .color(color))
                }
                if part.hasStroke {
                    let sw = max(0.8, part.strokeWidth * min(sx, sy))
                    ctx.stroke(scaled, with: .color(color), style: StrokeStyle(lineWidth: sw, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Minimal SVG / Android VectorDrawable pathData parser (M, L, H, V, C, S, Q, T, A, Z and relative forms).
enum OHPathParser {
    static func parse(_ s: String, viewportWidth: Double, viewportHeight: Double) -> Path {
        let tokens = tokenize(s)
        var i = 0
        var path = Path()
        var cmd: Character = "M"
        var cx = 0.0, cy = 0.0
        var sx = 0.0, sy = 0.0
        var lastCtrlX: Double? = nil, lastCtrlY: Double? = nil

        func num() -> Double? {
            guard i < tokens.count, let v = Double(tokens[i]) else { return nil }
            i += 1
            return v
        }
        func isLetter(_ t: String) -> Bool { t.count == 1 && t.first!.isLetter }

        while i < tokens.count {
            if isLetter(tokens[i]) {
                cmd = tokens[i].first!
                i += 1
            }
            let rel = cmd.isLowercase
            let C = cmd.uppercased().first ?? "M"
            switch C {
            case "M":
                guard let x = num(), let y = num() else { i = tokens.count; break }
                let nx = rel ? cx + x : x, ny = rel ? cy + y : y
                cx = nx; cy = ny; sx = nx; sy = ny
                path.move(to: CGPoint(x: nx, y: ny))
                lastCtrlX = nil; lastCtrlY = nil
                // subsequent coordinate pairs after M are treated as L
                cmd = rel ? "l" : "L"
            case "L":
                guard let x = num(), let y = num() else { i = tokens.count; break }
                cx = rel ? cx + x : x; cy = rel ? cy + y : y
                path.addLine(to: CGPoint(x: cx, y: cy))
                lastCtrlX = nil; lastCtrlY = nil
            case "H":
                guard let x = num() else { i = tokens.count; break }
                cx = rel ? cx + x : x
                path.addLine(to: CGPoint(x: cx, y: cy))
                lastCtrlX = nil; lastCtrlY = nil
            case "V":
                guard let y = num() else { i = tokens.count; break }
                cy = rel ? cy + y : y
                path.addLine(to: CGPoint(x: cx, y: cy))
                lastCtrlX = nil; lastCtrlY = nil
            case "C":
                guard let x1 = num(), let y1 = num(), let x2 = num(), let y2 = num(), let x = num(), let y = num() else { i = tokens.count; break }
                if rel { path.addCurve(to: CGPoint(x: cx + x, y: cy + y), control1: CGPoint(x: cx + x1, y: cy + y1), control2: CGPoint(x: cx + x2, y: cy + y2)); lastCtrlX = cx + x2; lastCtrlY = cy + y2; cx += x; cy += y }
                else { path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2)); lastCtrlX = x2; lastCtrlY = y2; cx = x; cy = y }
            case "S":
                guard let x2 = num(), let y2 = num(), let x = num(), let y = num() else { i = tokens.count; break }
                let c1x = lastCtrlX.map { 2 * cx - $0 } ?? cx
                let c1y = lastCtrlY.map { 2 * cy - $0 } ?? cy
                let nx = rel ? cx + x : x, ny = rel ? cy + y : y
                let c2x = rel ? cx + x2 : x2, c2y = rel ? cy + y2 : y2
                path.addCurve(to: CGPoint(x: nx, y: ny), control1: CGPoint(x: c1x, y: c1y), control2: CGPoint(x: c2x, y: c2y))
                cx = nx; cy = ny; lastCtrlX = c2x; lastCtrlY = c2y
            case "Q":
                guard let x1 = num(), let y1 = num(), let x = num(), let y = num() else { i = tokens.count; break }
                let qx = rel ? cx + x1 : x1, qy = rel ? cy + y1 : y1
                let nx = rel ? cx + x : x, ny = rel ? cy + y : y
                path.addQuadCurve(to: CGPoint(x: nx, y: ny), control: CGPoint(x: qx, y: qy))
                lastCtrlX = qx; lastCtrlY = qy; cx = nx; cy = ny
            case "T":
                guard let x = num(), let y = num() else { i = tokens.count; break }
                let qx = lastCtrlX.map { 2 * cx - $0 } ?? cx
                let qy = lastCtrlY.map { 2 * cy - $0 } ?? cy
                let nx = rel ? cx + x : x, ny = rel ? cy + y : y
                path.addQuadCurve(to: CGPoint(x: nx, y: ny), control: CGPoint(x: qx, y: qy))
                lastCtrlX = qx; lastCtrlY = qy; cx = nx; cy = ny
            case "A":
                guard let rx = num(), let ry = num(), let rot = num(), let large = num(), let sweep = num(), let x = num(), let y = num() else { i = tokens.count; break }
                let nx = rel ? cx + x : x, ny = rel ? cy + y : y
                addArcToPath(&path, cx0: cx, cy0: cy, rx: abs(rx), ry: abs(ry), phiDeg: rot, largeArc: large != 0, sweep: sweep != 0, x1: nx, y1: ny)
                cx = nx; cy = ny; lastCtrlX = nil; lastCtrlY = nil
            case "Z":
                path.closeSubpath()
                cx = sx; cy = sy; lastCtrlX = nil; lastCtrlY = nil
            default:
                // Unknown command: advance one token to avoid infinite loop
                if !isLetter(tokens[i]) { i += 1 }
            }
        }
        return path
    }

    private static func tokenize(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var prevSign = false
        for ch in s {
            if ch.isLetter {
                if !cur.isEmpty { out.append(cur); cur = "" }
                if ch != "e" && ch != "E" { out.append(String(ch)) } else { cur.append(ch) }
                prevSign = false
            } else if ch == "," || ch.isWhitespace {
                if !cur.isEmpty { out.append(cur); cur = "" }
                prevSign = false
            } else if ch == "-" || ch == "+" {
                if !cur.isEmpty && !prevSign && !cur.hasSuffix("e") && !cur.hasSuffix("E") {
                    out.append(cur); cur = String(ch)
                } else { cur.append(ch) }
                prevSign = true
            } else if ch == "." {
                if cur.contains(".") && !cur.contains("e") { out.append(cur); cur = "." }
                else { cur.append(".") }
                prevSign = false
            } else {
                cur.append(ch)
                prevSign = false
            }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    /// Endpoint-to-center arc conversion (SVG spec F.6.5) split into <=90° cubic beziers.
    private static func addArcToPath(_ path: inout Path, cx0: Double, cy0: Double, rx: Double, ry: Double,
                                     phiDeg: Double, largeArc: Bool, sweep: Bool, x1: Double, y1: Double) {
        if rx < 1e-6 || ry < 1e-6 || (abs(cx0 - x1) < 1e-9 && abs(cy0 - y1) < 1e-9) {
            if abs(cx0 - x1) >= 1e-9 || abs(cy0 - y1) >= 1e-9 { path.addLine(to: CGPoint(x: x1, y: y1)) }
            return
        }
        let phi = phiDeg * .pi / 180
        let cosP = cos(phi), sinP = sin(phi)
        let dx = (cx0 - x1) / 2, dy = (cy0 - y1) / 2
        let x1p = cosP * dx + sinP * dy
        let y1p = -sinP * dx + cosP * dy
        var rxx = rx, ryy = ry
        let lambda = (x1p * x1p) / (rxx * rxx) + (y1p * y1p) / (ryy * ryy)
        if lambda > 1 { let s = sqrt(lambda); rxx *= s; ryy *= s }
        let num = rxx * rxx * ryy * ryy - rxx * rxx * y1p * y1p - ryy * ryy * x1p * x1p
        let den = rxx * rxx * y1p * y1p + ryy * ryy * x1p * x1p
        var coef = den > 1e-12 ? sqrt(max(0, num / den)) : 0
        if largeArc == sweep { coef = -coef }
        let cxp = coef * (rxx * y1p / ryy)
        let cyp = coef * (-ryy * x1p / rxx)
        let ccx = cosP * cxp - sinP * cyp + (cx0 + x1) / 2
        let ccy = sinP * cxp + cosP * cyp + (cy0 + y1) / 2

        func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
            let dot = ux * vx + uy * vy
            let l = sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))
            var a = acos(max(-1, min(1, l > 0 ? dot / l : 1)))
            if ux * vy - uy * vx < 0 { a = -a }
            return a
        }
        let theta1 = angle(1, 0, (x1p - cxp) / rxx, (y1p - cyp) / ryy)
        var delta = angle((x1p - cxp) / rxx, (y1p - cyp) / ryy, (-x1p - cxp) / rxx, (-y1p - cyp) / ryy)
        if !sweep && delta > 0 { delta -= 2 * .pi }
        if sweep && delta < 0 { delta += 2 * .pi }
        let segs = Int(ceil(abs(delta) / (.pi / 2)))
        let dTheta = delta / Double(max(1, segs))
        var t = theta1
        for _ in 0..<segs {
            let cosT = cos(t), sinT = sin(t)
            let xStart = rxx * cosT, yStart = ryy * sinT
            let alpha = 4.0 / 3.0 * tan(dTheta / 4.0)
            let cp1x = xStart - alpha * rxx * sinT, cp1y = yStart + alpha * ryy * cosT
            let cosT2 = cos(t + dTheta), sinT2 = sin(t + dTheta)
            let xEnd = rxx * cosT2, yEnd = ryy * sinT2
            let cp2x = xEnd + alpha * rxx * sinT2, cp2y = yEnd - alpha * ryy * cosT2
            func map(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: cosP * x - sinP * y + ccx, y: sinP * x + cosP * y + ccy)
            }
            path.addCurve(to: map(xEnd, yEnd), control1: map(cp1x, cp1y), control2: map(cp2x, cp2y))
            t += dTheta
        }
    }
}
