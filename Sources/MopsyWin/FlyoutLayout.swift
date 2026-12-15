import Foundation

/// The flyout's type ramp, in DIPs: Windows 11's (Segoe UI Variable), a step smaller to fit a flyout.
public enum TextStyle: Int, CaseIterable {
    case title, body, bodyStrong, caption, section, button, pill

    public var size: Double {
        switch self {
        case .title: return 16
        case .body, .bodyStrong: return 13
        case .caption, .pill: return 11.5
        case .section: return 12
        case .button: return 12.5
        }
    }

    public var semibold: Bool { [.title, .bodyStrong, .section, .pill].contains(self) }
}

public enum TextAlign: Int { case leading = 0, center = 1, trailing = 2 }

/// Where everything in the flyout goes, and which button is under a point. No drawing: the Windows code paints
/// these elements with Direct2D, and tests check them directly.
///
/// The header (memory and diagnosis) and footer (status line and buttons) stay put; the body between them scrolls.
/// Header and footer elements are in window coordinates, body elements in content coordinates (unscrolled, from
/// the body's top).
public struct FlyoutLayout: Equatable {
    public enum Element: Equatable {
        case fill(LayoutRect, radius: Double, Ink)
        case text(LayoutRect, String, TextStyle, Ink, TextAlign)
        case button(FlyoutButton, LayoutRect)
    }

    /// Text width in DIPs for one line in a style; DirectWrite on Windows, an estimate in tests.
    public typealias Measure = (String, TextStyle) -> Double

    public static let width = 400.0
    static let pad = 16.0, buttonHeight = 26.0, gap = 6.0

    public var width: Double
    public var height: Double
    public var headerHeight: Double
    public var footerHeight: Double
    public var contentHeight: Double
    public var header: [Element] = []
    public var body: [Element] = []
    public var footer: [Element] = []

    public var bodyHeight: Double { height - headerHeight - footerHeight }
    public var maxScroll: Double { max(0, contentHeight - bodyHeight) }
    public func clamp(_ scroll: Double) -> Double { min(max(0, scroll), maxScroll) }

    // MARK: Hit testing

    /// The enabled button under `p` (window coordinates) with the body scrolled by `scroll`. A body button scrolled
    /// partly under the header or footer only counts where it shows.
    public func hit(_ p: LayoutPoint, scroll: Double) -> FlyoutButton? {
        let inBody = p.y >= headerHeight && p.y < height - footerHeight
        return placed(scroll: scroll).reversed().first { $0.button.enabled && $0.rect.contains(p) && (!$0.inBody || inBody) }?.button
    }

    func placed(scroll: Double) -> [(button: FlyoutButton, rect: LayoutRect, inBody: Bool)] {
        func pick(_ e: [Element], _ dy: Double, _ inBody: Bool) -> [(button: FlyoutButton, rect: LayoutRect, inBody: Bool)] {
            e.compactMap { if case .button(let b, let r) = $0 { return (b, r.offset(dy: dy), inBody) }; return nil }
        }
        return pick(header, 0, false) + pick(body, headerHeight - scroll, true) + pick(footer, 0, false)
    }

    /// Every button with its rectangle in window coordinates, in drawing (and Tab) order.
    public func buttons(scroll: Double) -> [(FlyoutButton, LayoutRect)] { placed(scroll: scroll).map { ($0.button, $0.rect) } }

    public func button(_ key: String, scroll: Double) -> (FlyoutButton, LayoutRect)? {
        buttons(scroll: scroll).first { $0.0.key == key }
    }

    /// Tab order: the body's buttons from the top, then the footer's.
    public var focusOrder: [String] { buttons(scroll: 0).filter(\.0.enabled).map(\.0.key) }

    /// The focus after Tab (`forward`) or Shift-Tab from `current`.
    public func nextFocus(after current: String?, forward: Bool) -> String? {
        let order = focusOrder
        guard !order.isEmpty else { return nil }
        guard let current, let i = order.firstIndex(of: current) else { return forward ? order.first : order.last }
        return order[(i + (forward ? 1 : order.count - 1)) % order.count]
    }

    /// The scroll that brings the body button `key` into view, or `scroll` if it is already visible (or fixed).
    public func scroll(toShow key: String, from scroll: Double) -> Double {
        guard let r = body.lazy.compactMap({ e -> LayoutRect? in if case .button(let b, let r) = e, b.key == key { return r }; return nil }).first
        else { return scroll }
        if r.y < scroll { return clamp(r.y - 8) }
        if r.maxY > scroll + bodyHeight { return clamp(r.maxY - bodyHeight + 8) }
        return scroll
    }

    /// The thin scrollbar at the right edge, when the body doesn't fit.
    public func scrollbar(scroll: Double) -> (track: LayoutRect, thumb: LayoutRect)? {
        guard maxScroll > 0 else { return nil }
        let track = LayoutRect(width - 7, headerHeight + 4, 3, bodyHeight - 8)
        let h = max(24, track.h * bodyHeight / contentHeight)
        return (track, LayoutRect(track.x, track.y + (track.h - h) * clamp(scroll) / maxScroll, track.w, h))
    }

    /// The scroll for dragging the thumb by `dy` DIPs from where it was at `from`.
    public func scroll(draggingThumbBy dy: Double, from: Double) -> Double {
        guard let bar = scrollbar(scroll: from), bar.track.h > bar.thumb.h else { return from }
        return clamp(from + dy * maxScroll / (bar.track.h - bar.thumb.h))
    }

    // MARK: Building

    /// Lays out `c` at `width`, at most `maxHeight` tall (the body scrolls beyond that).
    public static func make(_ c: FlyoutContent, width: Double = FlyoutLayout.width, maxHeight: Double, measure: Measure) -> FlyoutLayout {
        let pad = Self.pad, inner = width - 2 * pad

        // Header
        var header: [Element] = []
        var y = 14.0
        let pillW = measure(c.pill, .pill) + 18
        header.append(.text(LayoutRect(pad, y, inner - pillW - 8, 24), c.title, .title, .text, .leading))
        header.append(.fill(LayoutRect(width - pad - pillW, y + 2, pillW, 20), radius: 10, .track))
        header.append(.text(LayoutRect(width - pad - pillW, y + 2, pillW, 20), c.pill, .pill, c.pillInk, .center))
        y += 34
        let labelW = 74.0, valueW = 118.0
        for bar in c.bars {
            header.append(.text(LayoutRect(pad, y, labelW, 18), bar.label, .caption, .secondary, .leading))
            header.append(.text(LayoutRect(width - pad - valueW, y, valueW, 18), bar.value, .caption, .text, .trailing))
            if let f = bar.fraction {
                let track = LayoutRect(pad + labelW, y + 6.5, inner - labelW - valueW - 8, 5)
                header.append(.fill(track, radius: 2.5, .track))
                let fw = track.w * min(1, max(0, f))
                if fw > 0.5 { header.append(.fill(LayoutRect(track.x, track.y, max(fw, 5), track.h), radius: 2.5, bar.ink)) }
            }
            y += 21
        }
        header.append(.text(LayoutRect(pad, y + 3, inner, 18), c.diagnosis, .caption, c.diagnosisInk, .leading))
        y += 30
        let headerHeight = y
        header.append(.fill(LayoutRect(0, headerHeight - 1, width, 1), radius: 0, .divider))

        // Body
        var body: [Element] = []
        y = 10
        for (i, s) in c.sections.enumerated() {
            if i > 0 { body.append(.fill(LayoutRect(pad, y, inner, 1), radius: 0, .divider)); y += 10 }
            var right = width - pad
            if let a = s.action {
                let w = buttonWidth(a, measure)
                body.append(.button(a, LayoutRect(right - w, y, w, buttonHeight)))
                right -= w + gap
            }
            right = place(s.questionButtons, rightEdge: right, y: y, into: &body, measure)
            let titleW = min(measure(s.title, .section) + 2, right - pad)
            body.append(.text(LayoutRect(pad, y, titleW, buttonHeight), s.title, .section, .secondary, .leading))
            let noteX = pad + titleW + 8
            if let q = s.question {
                body.append(.text(LayoutRect(noteX, y, max(0, right - noteX - 4), buttonHeight), q, .caption, .text, .trailing))
            } else if let note = s.note, right - noteX > 24 {
                body.append(.text(LayoutRect(noteX, y, right - noteX - 4, buttonHeight), note, .caption, .tertiary, .leading))
            }
            y += buttonHeight + 4
            if s.rows.isEmpty, let empty = s.empty {
                body.append(.text(LayoutRect(pad, y, inner, 20), empty, .body, .secondary, .leading))
                y += 24
            }
            for row in s.rows { y = place(row, y: y, width: width, into: &body, measure) + 4 }
            y += 6
        }
        let contentHeight = y + 4

        // Footer
        var footer: [Element] = [.fill(LayoutRect(0, 0, width, 1), radius: 0, .divider)]
        y = 8
        if let status = c.status {
            footer.append(.text(LayoutRect(pad, y, inner, 18), status, .caption, .secondary, .leading))
            y += 22
        }
        if let first = c.footer.first {
            let w = buttonWidth(first, measure)
            footer.append(.button(first, LayoutRect(pad, y, w, buttonHeight)))
            _ = place(Array(c.footer.dropFirst()), rightEdge: width - pad, y: y, into: &footer, measure)
        }
        let footerHeight = y + buttonHeight + 10

        let height = headerHeight + min(contentHeight, max(120, maxHeight - headerHeight - footerHeight)) + footerHeight
        footer = footer.map { e in
            switch e {
            case .fill(let r, let radius, let ink): return .fill(r.offset(dy: height - footerHeight), radius: radius, ink)
            case .text(let r, let t, let s, let ink, let a): return .text(r.offset(dy: height - footerHeight), t, s, ink, a)
            case .button(let b, let r): return .button(b, r.offset(dy: height - footerHeight))
            }
        }
        return FlyoutLayout(width: width, height: height, headerHeight: headerHeight, footerHeight: footerHeight,
                            contentHeight: contentHeight, header: header, body: body, footer: footer)
    }

    static func buttonWidth(_ b: FlyoutButton, _ measure: Measure) -> Double { max(52, (measure(b.label, .button) + 22).rounded()) }

    /// Buttons right-aligned, ending at `rightEdge`. Returns the x left of them (minus a gap).
    static func place(_ buttons: [FlyoutButton], rightEdge: Double, y: Double, into out: inout [Element], _ measure: Measure) -> Double {
        let widths = buttons.map { buttonWidth($0, measure) }
        var x = rightEdge - widths.reduce(0, +) - gap * Double(max(0, buttons.count - 1))
        let start = x
        for (b, w) in zip(buttons, widths) {
            out.append(.button(b, LayoutRect(x, y, w, buttonHeight)))
            x += w + gap
        }
        return buttons.isEmpty ? rightEdge : start - gap
    }

    /// One row: dot, title over subtitle, then value or confirm question, then buttons. Returns its bottom.
    static func place(_ row: FlyoutContent.Row, y: Double, width: Double, into out: inout [Element], _ measure: Measure) -> Double {
        let pad = Self.pad
        let h = row.subtitle == nil ? 28.0 : 38.0
        if let whole = row.whole { out.append(.button(whole, LayoutRect(pad - 6, y - 2, width - 2 * pad + 12, h + 4))) }
        var x = pad + (row.indent ? 16 : 0)
        if let dot = row.dot {
            out.append(.fill(LayoutRect(x, y + 10 - 3.5, 7, 7), radius: 3.5, dot))
            x += 13
        }
        var right = place(row.buttons, rightEdge: width - pad, y: y + (h - buttonHeight) / 2, into: &out, measure)
        if row.buttons.isEmpty { right = width - pad }
        if let q = row.question {
            let w = min(measure(q, .caption) + 4, (right - x) * 0.6)
            out.append(.text(LayoutRect(right - w, y, w, h), q, .caption, row.questionInk, .trailing))
            right -= w + 8
        } else if let v = row.value {
            let w = min(measure(v, .body) + 2, 120)
            out.append(.text(LayoutRect(right - w, y, w, 20), v, .body, .text, .trailing))
            right -= w + 8
        }
        let textW = max(0, right - x)
        out.append(.text(LayoutRect(x, y, textW, 20), row.title, row.whole == nil ? .body : .bodyStrong, .text, .leading))
        if let s = row.subtitle { out.append(.text(LayoutRect(x, y + 19, textW, 16), s, .caption, .secondary, .leading)) }
        return y + h
    }
}
