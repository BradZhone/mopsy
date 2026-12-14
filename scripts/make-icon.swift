// Renders the Mopsy app icon: a grid of process cells on a dark tile, with one diagonal lane swept clean up to a
// glowing mint blade. The cell just ahead of the blade is amber: the next leftover it will clear.
// Small sizes use a 4×4 grid and a thicker blade, without glow, so the shape survives at 16 px.
//
// Usage: swift scripts/make-icon.swift <output.icns>       app icon
//        swift scripts/make-icon.swift <output.png> 1024    one PNG (docs, social images)
import AppKit

let args = CommandLine.arguments
let out = URL(fileURLWithPath: args.count > 1 ? args[1] : "Resources/AppIcon.icns")

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: r, green: g, blue: b, alpha: a)
}

/// Brand colors, also used by the docs and the social preview.
let tileTop = color(0.14, 0.17, 0.24), tileBottom = color(0.06, 0.08, 0.12)
let cellColor = color(0.63, 0.70, 0.85)
let mint = color(0.25, 0.92, 0.74)
let amber = color(1.00, 0.68, 0.30)

extension NSBezierPath {
    var cgPathCompat: CGPath {
        let path = CGMutablePath()
        var pts = [NSPoint](repeating: .zero, count: 3)
        for i in 0..<elementCount {
            switch element(at: i, associatedPoints: &pts) {
            case .moveTo: path.move(to: pts[0])
            case .lineTo: path.addLine(to: pts[0])
            case .curveTo, .cubicCurveTo: path.addCurve(to: pts[2], control1: pts[0], control2: pts[1])
            case .quadraticCurveTo: path.addQuadCurve(to: pts[1], control: pts[0])
            case .closePath: path.closeSubpath()
            @unknown default: break
            }
        }
        return path
    }
}

func render(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    ctx.imageInterpolation = .high
    let s = CGFloat(px)
    let small = px <= 32

    // macOS icon grid: the tile is 824/1024 of the canvas, corner radius about 22.5% of the tile.
    let inset = s * 0.0977
    let tile = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let w = tile.width
    let shape = NSBezierPath(roundedRect: tile, xRadius: w * 0.225, yRadius: w * 0.225)
    let drop = NSShadow()
    drop.shadowColor = NSColor.black.withAlphaComponent(0.30)
    drop.shadowOffset = NSSize(width: 0, height: -s * 0.012)
    drop.shadowBlurRadius = s * 0.03
    NSGraphicsContext.current?.saveGraphicsState()
    drop.set()
    NSGradient(starting: tileTop, ending: tileBottom)!.draw(in: shape, angle: -90)
    NSGraphicsContext.current?.restoreGraphicsState()
    // A faint inner edge, so the dark tile doesn't sink into a dark Dock.
    if !small {
        let edge = NSBezierPath(roundedRect: tile.insetBy(dx: w * 0.004, dy: w * 0.004), xRadius: w * 0.221, yRadius: w * 0.221)
        edge.lineWidth = w * 0.006
        color(1, 1, 1, 0.10).setStroke()
        edge.stroke()
    }

    // The grid: n×n process cells. The lane runs along the diagonal from the bottom-left corner.
    let n = small ? 4 : 5
    let span = w * (small ? 0.74 : 0.70)
    let cell = span / CGFloat(n), dot = cell * (small ? 0.66 : 0.58)
    let origin = NSPoint(x: tile.midX - span / 2 + cell / 2, y: tile.midY - span / 2 + cell / 2)
    let blade = n - 2  // cells (k, k) for k <= blade are swept; (n-1, n-1) is the next leftover
    func center(_ i: Int, _ j: Int) -> NSPoint { NSPoint(x: origin.x + CGFloat(i) * cell, y: origin.y + CGFloat(j) * cell) }
    for i in 0..<n {
        for j in 0..<n {
            if i == j && i <= blade { continue }
            let c = center(i, j)
            let r = NSRect(x: c.x - dot / 2, y: c.y - dot / 2, width: dot, height: dot)
            (i == n - 1 && j == n - 1 ? amber : cellColor).setFill()
            NSBezierPath(roundedRect: r, xRadius: dot * 0.28, yRadius: dot * 0.28).fill()
        }
    }

    // The swept lane: a mint trail fading back toward the corner it started from.
    let a = NSPoint(x: origin.x - cell * 0.35, y: origin.y - cell * 0.35), b = center(blade, blade)
    let trail = NSBezierPath()
    trail.move(to: a)
    trail.line(to: b)
    NSGraphicsContext.current?.saveGraphicsState()
    let cg = ctx.cgContext
    cg.addPath(trail.cgPathCompat)
    cg.setLineWidth(dot * 0.80)
    cg.setLineCap(.round)
    cg.replacePathWithStrokedPath()
    cg.clip()
    NSGradient(colors: [mint.withAlphaComponent(0), mint.withAlphaComponent(small ? 0.55 : 0.50)])!
        .draw(in: NSRect(x: a.x - cell, y: a.y - cell, width: b.x - a.x + 2 * cell, height: b.y - a.y + 2 * cell), angle: 45)
    NSGraphicsContext.current?.restoreGraphicsState()

    // The blade: a bright bar across the lane at its front.
    let half = cell * 0.56
    let bar = NSBezierPath()
    bar.move(to: NSPoint(x: b.x - half, y: b.y + half))
    bar.line(to: NSPoint(x: b.x + half, y: b.y - half))
    bar.lineWidth = cell * (small ? 0.30 : 0.21)
    bar.lineCapStyle = .round
    let glow = NSShadow()
    glow.shadowColor = mint
    glow.shadowBlurRadius = small ? 0 : cell * 0.45
    NSGraphicsContext.current?.saveGraphicsState()
    glow.set()
    mint.setStroke()
    bar.stroke()
    NSGraphicsContext.current?.restoreGraphicsState()
    if !small {
        // A pale core makes the blade read as light, not paint.
        let core = bar.copy() as! NSBezierPath
        core.lineWidth = cell * 0.07
        color(0.88, 1.0, 0.96, 0.9).setStroke()
        core.stroke()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func png(_ rep: NSBitmapImageRep) -> Data { rep.representation(using: .png, properties: [:])! }

if out.pathExtension == "png" {
    try png(render(args.count > 2 ? Int(args[2]) ?? 1024 : 1024)).write(to: out)
    exit(0)
}

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("Mopsy-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try png(render(base)).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try png(render(base * 2)).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try iconutil.run()
iconutil.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
exit(iconutil.terminationStatus)
