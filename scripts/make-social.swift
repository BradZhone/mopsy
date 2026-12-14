// Renders the 1280×640 social preview (GitHub "Social preview", link cards on X and elsewhere).
//
//   swift scripts/make-icon.swift /tmp/mopsy-icon.png 1024
//   swift scripts/make-social.swift /tmp/mopsy-icon.png docs/images/social-preview.png [zh]
//
// Text only and the made-up icon: nothing from a real machine.
import AppKit

let args = CommandLine.arguments
guard args.count >= 3, let icon = NSImage(contentsOfFile: args[1]) else {
    FileHandle.standardError.write("usage: make-social.swift ICON.png OUT.png [zh]\n".data(using: .utf8)!)
    exit(2)
}
let zh = args.count > 3 && args[3] == "zh"
let size = NSSize(width: 1280, height: 640)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: r, green: g, blue: b, alpha: a)
}
let ink = color(0.06, 0.08, 0.12), text = color(0.93, 0.95, 1.0), mint = color(0.25, 0.92, 0.74)
NSGradient(starting: color(0.12, 0.15, 0.22), ending: ink)!.draw(in: NSRect(origin: .zero, size: size), angle: -90)

icon.draw(in: NSRect(x: 70, y: 110, width: 420, height: 420), from: .zero, operation: .sourceOver, fraction: 1)

/// Text in a box whose bottom edge is at `y`; AppKit fills a box from its top, so the height is the line block's.
func draw(_ text: String, _ font: NSFont, _ c: NSColor, at y: CGFloat, height: CGFloat) {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byWordWrapping
    (text as NSString).draw(in: NSRect(x: 540, y: y, width: 720, height: height),
                            withAttributes: [.font: font, .foregroundColor: c, .paragraphStyle: style])
}
draw("Mopsy", .systemFont(ofSize: 112, weight: .heavy), text, at: 340, height: 140)
draw(zh ? "看清 Mac 为什么卡，\n把 AI agent 留下的残留进程扫干净。"
        : "Find out why your Mac is slow.\nSweep up what AI agents leave running.",
     .systemFont(ofSize: zh ? 40 : 34, weight: .semibold), text.withAlphaComponent(0.78), at: 215, height: 110)
draw(zh ? "免费开源 · macOS 菜单栏 + 命令行 · MIT" : "Free & open source · macOS menu bar + CLI · MIT",
     .systemFont(ofSize: 26, weight: .medium), mint, at: 150, height: 40)

NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("wrote \(args[2])")
