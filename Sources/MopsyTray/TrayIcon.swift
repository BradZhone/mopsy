import Foundation
import MopsyCore

/// The tray icon, drawn in code: Mopsy's logo reduced to a 4×4 grid (3×3 at 22 px) of process cells on a dark rounded tile, with the
/// diagonal lane swept clear by a bar in the pressure colour. A light rim keeps the dark tile visible on dark panels.
public enum TrayIcon {
    public static let sizes = [22, 32, 48]

    struct RGB { var r, g, b: Double }
    static let tileTop = RGB(r: 0.14, g: 0.17, b: 0.24), tileBottom = RGB(r: 0.06, g: 0.08, b: 0.12)
    static let cell = RGB(r: 0.63, g: 0.70, b: 0.85)
    static let rim = RGB(r: 1, g: 1, b: 1)

    static func accent(_ level: PressureLevel) -> RGB {
        switch level {
        case .critical: return RGB(r: 1.00, g: 0.33, b: 0.30)
        case .warning: return RGB(r: 1.00, g: 0.68, b: 0.30)
        default: return RGB(r: 0.25, g: 0.92, b: 0.74)
        }
    }

    /// `size`×`size` pixels, ARGB32 in network byte order (A, R, G, B per pixel, rows top to bottom), not premultiplied.
    public static func pixels(size: Int, level: PressureLevel) -> [UInt8] {
        let n = size <= 24 ? 3 : 4, samples = 4
        let s = Double(size)
        // Tile, nearly the full square: tray icons are small, and hosts add their own padding.
        let inset = max(0.5, s * 0.04), w = s - 2 * inset, radius = w * 0.24
        let rimWidth = max(1, s * 0.045)
        let span = w * 0.74, pitch = span / Double(n), dot = pitch * 0.66
        let ox = inset + w / 2 - span / 2 + pitch / 2, oy = inset + w / 2 + span / 2 - pitch / 2
        // Cell (i, j): column i from the left, row j from the bottom, as in the logo.
        func center(_ i: Int, _ j: Int) -> (Double, Double) { (ox + Double(i) * pitch, oy - Double(j) * pitch) }
        let blade = n - 2
        let (bx, by) = center(blade, blade)
        let a = (ox - pitch * 0.35, oy + pitch * 0.35)
        let accent = accent(level)

        var out = [UInt8](repeating: 0, count: size * size * 4)
        for py in 0..<size {
            for px in 0..<size {
                var acc = (a: 0.0, r: 0.0, g: 0.0, b: 0.0)
                for sy in 0..<samples {
                    for sx in 0..<samples {
                        let x = Double(px) + (Double(sx) + 0.5) / Double(samples), y = Double(py) + (Double(sy) + 0.5) / Double(samples)
                        guard let c = color(x, y) else { continue }
                        acc.a += c.1; acc.r += c.0.r * c.1; acc.g += c.0.g * c.1; acc.b += c.0.b * c.1
                    }
                }
                let i = (py * size + px) * 4, total = Double(samples * samples)
                guard acc.a > 0 else { continue }
                out[i] = UInt8((acc.a / total * 255).rounded())
                out[i + 1] = UInt8(min(255, (acc.r / acc.a * 255).rounded()))
                out[i + 2] = UInt8(min(255, (acc.g / acc.a * 255).rounded()))
                out[i + 3] = UInt8(min(255, (acc.b / acc.a * 255).rounded()))
            }
        }
        return out

        /// The colour and opacity at a point, painting back to front; nil outside the tile.
        func color(_ x: Double, _ y: Double) -> (RGB, Double)? {
            guard inRoundedRect(x, y, inset, inset, w, w, radius) else { return nil }
            let t = (y - inset) / w
            var c = RGB(r: tileTop.r + (tileBottom.r - tileTop.r) * t, g: tileTop.g + (tileBottom.g - tileTop.g) * t,
                        b: tileTop.b + (tileBottom.b - tileTop.b) * t)
            if !inRoundedRect(x, y, inset + rimWidth, inset + rimWidth, w - 2 * rimWidth, w - 2 * rimWidth, max(0, radius - rimWidth)) {
                c = mix(c, rim, 0.28)
            }
            for i in 0..<n {
                for j in 0..<n where !(i == j && i <= blade) {
                    let (cx, cy) = center(i, j)
                    if inRoundedRect(x, y, cx - dot / 2, cy - dot / 2, dot, dot, dot * 0.28) {
                        c = i == n - 1 && j == n - 1 ? accent : cell
                    }
                }
            }
            // The swept lane, then the bright bar at its front.
            if distanceToSegment(x, y, a, (bx, by)) <= dot * 0.40 { c = mix(c, accent, 0.65) }
            let half = pitch * 0.56
            if distanceToSegment(x, y, (bx - half, by - half), (bx + half, by + half)) <= pitch * 0.17 { c = accent }
            return (c, 1)
        }
    }

    /// The icon at every size, as SNI's `a(iiay)`.
    public static func pixmaps(level: PressureLevel) -> [(size: Int, argb: [UInt8])] {
        sizes.map { ($0, pixels(size: $0, level: level)) }
    }

    static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
        RGB(r: a.r + (b.r - a.r) * t, g: a.g + (b.g - a.g) * t, b: a.b + (b.b - a.b) * t)
    }

    static func inRoundedRect(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ w: Double, _ h: Double, _ r: Double) -> Bool {
        guard x >= rx, x <= rx + w, y >= ry, y <= ry + h else { return false }
        let cx = min(max(x, rx + r), rx + w - r), cy = min(max(y, ry + r), ry + h - r)
        return (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r
    }

    static func distanceToSegment(_ x: Double, _ y: Double, _ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let dx = b.0 - a.0, dy = b.1 - a.1
        let t = max(0, min(1, ((x - a.0) * dx + (y - a.1) * dy) / (dx * dx + dy * dy)))
        let px = a.0 + t * dx - x, py = a.1 + t * dy - y
        return (px * px + py * py).squareRoot()
    }
}
