import Foundation
import MopsyCore

/// The tray icon, drawn in code so it shows usage on every host (KDE draws no text label): the memory-used percentage
/// in pixel digits on Mopsy's dark rounded tile, over a row of five "process cells", lit in the pressure colour
/// (mint, amber, red) in proportion to memory used. A light rim keeps the dark tile visible on dark panels.
public enum TrayIcon {
    public static let sizes = [22, 32, 48]

    struct RGB { var r, g, b: Double }
    static let tileTop = RGB(r: 0.14, g: 0.17, b: 0.24), tileBottom = RGB(r: 0.06, g: 0.08, b: 0.12)
    static let digit = RGB(r: 0.95, g: 0.97, b: 1.0)
    static let cell = RGB(r: 0.63, g: 0.70, b: 0.85)
    static let rim = RGB(r: 1, g: 1, b: 1)

    /// The light tile, for a light Windows taskbar: dark digits, a dark rim, and deeper pressure colours that read on it.
    static let lightTileTop = RGB(r: 0.99, g: 0.99, b: 1.0), lightTileBottom = RGB(r: 0.88, g: 0.90, b: 0.94)
    static let lightDigit = RGB(r: 0.09, g: 0.11, b: 0.16)
    static let lightCell = RGB(r: 0.30, g: 0.35, b: 0.45)
    static let lightRim = RGB(r: 0, g: 0, b: 0)

    static func accent(_ level: PressureLevel, light: Bool = false) -> RGB {
        switch level {
        case .critical: return light ? RGB(r: 0.84, g: 0.16, b: 0.13) : RGB(r: 1.00, g: 0.33, b: 0.30)
        case .warning: return light ? RGB(r: 0.85, g: 0.48, b: 0.0) : RGB(r: 1.00, g: 0.68, b: 0.30)
        default: return light ? RGB(r: 0.0, g: 0.60, b: 0.43) : RGB(r: 0.25, g: 0.92, b: 0.74)
        }
    }

    /// 3×5 digits, one string per row, `#` lit.
    static let font: [Character: [[Bool]]] = [
        "0": ["###", "#.#", "#.#", "#.#", "###"], "1": [".#.", "##.", ".#.", ".#.", "###"],
        "2": ["###", "..#", "###", "#..", "###"], "3": ["###", "..#", ".##", "..#", "###"],
        "4": ["#.#", "#.#", "###", "..#", "..#"], "5": ["###", "#..", "###", "..#", "###"],
        "6": ["###", "#..", "###", "#.#", "###"], "7": ["###", "..#", ".#.", ".#.", ".#."],
        "8": ["###", "#.#", "###", "#.#", "###"], "9": ["###", "#.#", "###", "..#", "###"],
    ].mapValues { $0.map { $0.map { $0 == "#" } } }

    /// What the icon shows for a fraction of memory used: whole percent, at most 99 so it stays two digits.
    public static func percent(_ fraction: Double) -> Int { min(99, max(0, Int((fraction * 100).rounded()))) }

    /// `size`×`size` pixels, ARGB32 in network byte order (A, R, G, B per pixel, rows top to bottom), not premultiplied.
    /// `light`: the light tile (Windows, when the taskbar is light).
    public static func pixels(size: Int, percent: Int, level: PressureLevel, light: Bool = false) -> [UInt8] {
        let s = Double(size)
        let inset = (s * 0.04).rounded(), w = s - 2 * inset, radius = w * 0.24
        let rimWidth = max(1, (s * 0.045).rounded())
        // Digits on whole pixels, so they stay crisp: 3k wide, k apart, 5k tall.
        let k = Double(max(1, (size - 2) / 10))
        let glyphs = String(format: "%02d", min(99, max(0, percent))).map { font[$0]! }
        let textW = Double(glyphs.count * 4 - 1) * k
        let tx = ((s - textW) / 2).rounded(.down), ty = (s * 0.14).rounded()
        let cells = 5, lit = Int((Double(min(100, max(0, percent))) / 100 * Double(cells)).rounded(.up))
        let pad = (s * 0.16).rounded(), gap = max(1, (s * 0.04).rounded())
        let gh = max(3, (s * 0.14).rounded()), gy = s - (s * 0.12).rounded() - gh
        let cw = (s - 2 * pad - Double(cells - 1) * gap) / Double(cells)
        let accent = accent(level, light: light)
        let top = light ? lightTileTop : tileTop, bottom = light ? lightTileBottom : tileBottom
        let digit = light ? lightDigit : digit, cell = light ? lightCell : cell, rim = light ? lightRim : rim

        func color(_ x: Double, _ y: Double) -> RGB? {
            guard inRoundedRect(x, y, inset, inset, w, w, radius) else { return nil }
            var c = mix(top, bottom, (y - inset) / w)
            if !inRoundedRect(x, y, inset + rimWidth, inset + rimWidth, w - 2 * rimWidth, w - 2 * rimWidth, max(0, radius - rimWidth)) {
                c = mix(c, rim, 0.28)
            }
            if y >= ty, y < ty + 5 * k, x >= tx, x < tx + textW {
                let col = Int((x - tx) / k), row = Int((y - ty) / k)
                if col % 4 < 3, glyphs[col / 4][row][col % 4] { c = digit }
            }
            if y >= gy, y < gy + gh {
                for i in 0..<cells {
                    let cx = pad + Double(i) * (cw + gap)
                    if inRoundedRect(x, y, cx, gy, cw, gh, min(cw, gh) * 0.25) { c = i < lit ? accent : mix(c, cell, 0.30) }
                }
            }
            return c
        }

        let samples = 4
        var out = [UInt8](repeating: 0, count: size * size * 4)
        for py in 0..<size {
            for px in 0..<size {
                var a = 0.0, r = 0.0, g = 0.0, b = 0.0
                for sy in 0..<samples {
                    for sx in 0..<samples {
                        guard let c = color(Double(px) + (Double(sx) + 0.5) / Double(samples), Double(py) + (Double(sy) + 0.5) / Double(samples)) else { continue }
                        a += 1; r += c.r; g += c.g; b += c.b
                    }
                }
                guard a > 0 else { continue }
                let i = (py * size + px) * 4
                out[i] = UInt8((a / Double(samples * samples) * 255).rounded())
                out[i + 1] = UInt8(min(255, (r / a * 255).rounded()))
                out[i + 2] = UInt8(min(255, (g / a * 255).rounded()))
                out[i + 3] = UInt8(min(255, (b / a * 255).rounded()))
            }
        }
        return out
    }

    /// The icon at every size, as SNI's `a(iiay)`.
    public static func pixmaps(percent: Int, level: PressureLevel) -> [(size: Int, argb: [UInt8])] {
        sizes.map { ($0, pixels(size: $0, percent: percent, level: level)) }
    }

    static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
        RGB(r: a.r + (b.r - a.r) * t, g: a.g + (b.g - a.g) * t, b: a.b + (b.b - a.b) * t)
    }

    static func inRoundedRect(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ w: Double, _ h: Double, _ r: Double) -> Bool {
        guard x >= rx, x <= rx + w, y >= ry, y <= ry + h else { return false }
        let cx = min(max(x, rx + r), rx + w - r), cy = min(max(y, ry + r), ry + h - r)
        return (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r
    }
}
