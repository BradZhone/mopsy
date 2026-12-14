// Renders a terminal session from stdin as a dark terminal window: a PNG, or an animated GIF that types each
// command and then prints its output, for README images and posts.
//
//   swift scripts/make-terminal-shot.swift OUT.png "mopsy sweep" < output.txt
//   swift scripts/make-terminal-shot.swift OUT.gif < session.txt
//
// The optional second argument is a command shown on the first prompt line. Lines in stdin that start with "$ " are
// further commands. Use --demo output only: published pictures must never show a real machine's processes or paths.
import AppKit
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write("usage: make-terminal-shot.swift OUT.png|OUT.gif [COMMAND] < text\n".data(using: .utf8)!)
    exit(2)
}
let out = URL(fileURLWithPath: args[1])
let body = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    .trimmingCharacters(in: .newlines)
let lines = (args.count > 2 ? ["$ " + args[2]] : []) + body.components(separatedBy: "\n")

let font = NSFont.monospacedSystemFont(ofSize: 15, weight: .regular)
let lineHeight: CGFloat = 22, pad: CGFloat = 26, titleBar: CGFloat = 34
let prompt = NSColor(calibratedRed: 0.55, green: 0.85, blue: 0.75, alpha: 1)
let text = NSColor(calibratedWhite: 0.90, alpha: 1)
let dim = NSColor(calibratedWhite: 0.60, alpha: 1)
let accent = NSColor(calibratedRed: 1.00, green: 0.72, blue: 0.35, alpha: 1)
func color(for line: String) -> NSColor {
    if line.hasPrefix("$ ") { return prompt }
    if line.hasPrefix("    ") { return dim }
    if line.contains("🧹") || line.hasPrefix("发现") || line.hasPrefix("Found") { return accent }
    return text
}

let widest = lines.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 400
let size = NSSize(width: max(720, widest + pad * 2), height: titleBar + pad * 1.4 + CGFloat(lines.count) * lineHeight)

/// One frame: the first `count` lines, the last of them cut to `chars` characters (for typing), and a cursor.
func frame(_ count: Int, chars: Int? = nil, cursor: Bool = false, scale: CGFloat) -> CGImage {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.13, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(origin: .zero, size: size), xRadius: 12, yRadius: 12).fill()
    // Title bar with the three window buttons.
    NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.19, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 0, y: size.height - titleBar, width: size.width, height: titleBar), xRadius: 12, yRadius: 12).fill()
    NSRect(x: 0, y: size.height - titleBar, width: size.width, height: 12).fill()
    for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
        c.setFill()
        NSBezierPath(ovalIn: NSRect(x: 18 + CGFloat(i) * 22, y: size.height - titleBar / 2 - 6, width: 12, height: 12)).fill()
    }
    var lastEnd = NSPoint(x: pad, y: 0)
    for (i, full) in lines.prefix(count).enumerated() {
        let line = (i == count - 1 && chars != nil) ? String(full.prefix(chars!)) : full
        let y = size.height - titleBar - pad * 0.8 - CGFloat(i + 1) * lineHeight + 4
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color(for: full)]
        (line as NSString).draw(at: NSPoint(x: pad, y: y), withAttributes: attrs)
        lastEnd = NSPoint(x: pad + (line as NSString).size(withAttributes: attrs).width, y: y)
    }
    if cursor {
        prompt.setFill()
        NSRect(x: lastEnd.x + 2, y: lastEnd.y - 2, width: 9, height: 18).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage!
}

if out.pathExtension.lowercased() != "gif" {
    let rep = NSBitmapImageRep(cgImage: frame(lines.count, scale: 2))
    try rep.representation(using: .png, properties: [:])!.write(to: out)
    print("wrote \(out.path)")
    exit(0)
}

// Animated: type each command a few characters at a time, then print its output line by line, then hold.
var frames: [(CGImage, Double)] = []
let scale: CGFloat = 1  // keeps the GIF small enough for a README (aim for under 2 MB)
for (i, line) in lines.enumerated() {
    if line.hasPrefix("$ ") {
        frames.append((frame(i + 1, chars: 2, cursor: true, scale: scale), 0.5))
        var n = 2
        while n < line.count {
            n = min(line.count, n + 2)
            frames.append((frame(i + 1, chars: n, cursor: true, scale: scale), 0.05))
        }
        frames.append((frame(i + 1, cursor: true, scale: scale), 0.45))
    } else {
        frames.append((frame(i + 1, scale: scale), line.isEmpty ? 0.05 : 0.09))
    }
}
frames.append((frame(lines.count, scale: scale), 3.0))

guard let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else { exit(1) }
CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
for (image, delay) in frames {
    CGImageDestinationAddImage(dest, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
}
guard CGImageDestinationFinalize(dest) else { exit(1) }
let bytes = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? Int) ?? 0
print("wrote \(out.path) (\(frames.count) frames, \(bytes / 1024) KB)")
