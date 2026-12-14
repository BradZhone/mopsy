import AppKit
import MopsyCore

/// Images drawn into the menu bar item. Shared with `--snapshot` so the icon can be checked offscreen.
enum MenuBarIcon {
    /// A thin vertical pressure gauge, then two rows: "M memory%" with the pending badge on top, and
    /// "S swap C cpu" below. About 60pt with everything on, which fits beside the notch.
    /// `large`: a single line at normal menu bar size, for when memory is the only number shown.
    static func compact(fraction: Double, level: PressureLevel, top: String?, bottom: [(String, String)], badge: Int,
                              large: Bool = false) -> NSImage {
        let letter = NSFont.systemFont(ofSize: 8.5, weight: .bold)
        let letterColor = NSColor.labelColor.withAlphaComponent(0.6)
        let value = NSFont.monospacedDigitSystemFont(ofSize: large ? 12 : 9.5, weight: .medium)
        let topLine = NSMutableAttributedString()
        // In two-row mode every number gets its letter; alone, the gauge next to it already says "memory".
        if let top, !bottom.isEmpty {
            topLine.append(NSAttributedString(string: "M", attributes: [.font: letter, .foregroundColor: letterColor]))
        }
        topLine.append(NSAttributedString(string: top ?? "", attributes: [.font: value, .foregroundColor: NSColor.labelColor]))
        if badge > 0 {
            topLine.append(NSAttributedString(string: (top == nil ? "" : " ") + "⚠\(badge)", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: large ? 12 : 9.5, weight: .bold), .foregroundColor: NSColor.systemOrange]))
        }
        let bottomLine = NSMutableAttributedString()
        for (i, p) in bottom.enumerated() {
            if i > 0 { bottomLine.append(NSAttributedString(string: " ", attributes: [.font: value])) }
            bottomLine.append(NSAttributedString(string: p.0, attributes: [.font: letter, .foregroundColor: letterColor]))
            bottomLine.append(NSAttributedString(string: p.1, attributes: [.font: value, .foregroundColor: NSColor.labelColor]))
        }
        let textW = ceil(max(topLine.size().width, bottomLine.size().width))
        let gaugeW: CGFloat = 5, gap: CGFloat = 3
        let color: NSColor = level == .critical ? .systemRed : level == .warning ? .systemYellow : .systemGreen
        let img = NSImage(size: NSSize(width: gaugeW + gap + textW, height: 22), flipped: false) { _ in
            let frame = NSRect(x: 0.5, y: 2.5, width: gaugeW - 1, height: 17)
            NSColor.labelColor.withAlphaComponent(0.85).setStroke()
            let outline = NSBezierPath(roundedRect: frame, xRadius: 1.5, yRadius: 1.5)
            outline.lineWidth = 1
            outline.stroke()
            color.setFill()
            NSBezierPath(rect: NSRect(x: frame.minX + 1, y: frame.minY + 1, width: frame.width - 2,
                                      height: max(1, (frame.height - 2) * CGFloat(fraction)))).fill()
            if bottomLine.length == 0 {
                topLine.draw(at: NSPoint(x: gaugeW + gap, y: (22 - topLine.size().height) / 2))
            } else {
                topLine.draw(at: NSPoint(x: gaugeW + gap, y: 10.5))
                bottomLine.draw(at: NSPoint(x: gaugeW + gap, y: -0.5))
            }
            return true
        }
        img.isTemplate = false
        return img
    }

    static func bar(fraction: Double, level: PressureLevel, width: CGFloat = 22) -> NSImage {
        let color: NSColor = level == .critical ? .systemRed : level == .warning ? .systemYellow : .systemGreen
        let img = NSImage(size: NSSize(width: width, height: 12), flipped: false) { rect in
            let frame = NSRect(x: 0.5, y: 1.5, width: rect.width - 1, height: rect.height - 3)
            let outline = NSBezierPath(roundedRect: frame, xRadius: 2.5, yRadius: 2.5)
            NSColor.labelColor.withAlphaComponent(0.85).setStroke()
            outline.lineWidth = 1
            outline.stroke()
            let fill = NSRect(x: frame.minX + 1.5, y: frame.minY + 1.5,
                              width: max(1, (frame.width - 3) * CGFloat(fraction)), height: frame.height - 3)
            color.setFill()
            NSBezierPath(roundedRect: fill, xRadius: 1.2, yRadius: 1.2).fill()
            return true
        }
        img.isTemplate = false
        return img
    }
}
