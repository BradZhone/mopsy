import Foundation

/// What a piece of the flyout is drawn in. The layout names roles; the palette, chosen from the Windows theme,
/// turns them into colours, so a theme change only repaints.
public enum Ink: Equatable {
    case text, secondary, tertiary
    case accent, onAccent, danger, onDanger
    case ok, warning, critical
    case track, divider
    case button, buttonHover, buttonPressed, rowHover, focus
}

public struct Palette: Equatable {
    public var background: RGBA
    var colors: [Ink: RGBA]
    public var highContrast = false

    public subscript(_ ink: Ink) -> RGBA { colors[ink] ?? RGBA(1, 0, 1) }

    /// Windows 11's flyout colours (the volume and network flyouts), with the user's accent colour lightened on dark
    /// and darkened on light, as Windows' accent buttons are.
    public static func standard(dark: Bool, accent base: RGBA) -> Palette {
        let fg = dark ? RGBA(1, 1, 1) : RGBA(0, 0, 0)
        let accent = dark ? base.mixed(with: RGBA(1, 1, 1), 0.45) : base.mixed(with: RGBA(0, 0, 0), 0.12)
        // Text on the accent: whichever of black or white contrasts more, as Windows does for accent buttons.
        let onAccent = accent.luminance > 0.36 ? RGBA(0, 0, 0) : RGBA(1, 1, 1)
        let danger = dark ? RGBA(hex: 0xFF99A4) : RGBA(hex: 0xC42B1C)
        return Palette(background: dark ? RGBA(hex: 0x2B2B2B) : RGBA(hex: 0xF3F3F3), colors: [
            .text: dark ? RGBA(1, 1, 1) : RGBA(hex: 0x1A1A1A),
            .secondary: dark ? RGBA(hex: 0xC8C8C8) : RGBA(hex: 0x5C5C5C),
            .tertiary: dark ? RGBA(hex: 0x8F8F8F) : RGBA(hex: 0x8A8A8A),
            .accent: accent, .onAccent: onAccent,
            .danger: danger, .onDanger: dark ? RGBA(0, 0, 0) : RGBA(1, 1, 1),
            .ok: dark ? RGBA(hex: 0x6CCB5F) : RGBA(hex: 0x0F7B0F),
            .warning: dark ? RGBA(hex: 0xFCE100) : RGBA(hex: 0x9D5D00),
            .critical: danger,
            .track: fg.alpha(dark ? 0.12 : 0.09),
            .divider: fg.alpha(dark ? 0.09 : 0.08),
            .button: dark ? RGBA(1, 1, 1, 0.07) : RGBA(1, 1, 1, 0.85),
            .buttonHover: dark ? RGBA(1, 1, 1, 0.11) : RGBA(hex: 0xF6F6F6),
            .buttonPressed: dark ? RGBA(1, 1, 1, 0.04) : RGBA(hex: 0xEDEDED),
            .rowHover: fg.alpha(dark ? 0.06 : 0.045),
            .focus: dark ? RGBA(1, 1, 1) : RGBA(0, 0, 0),
        ])
    }

    /// High contrast: only the system's colours, as Windows asks of every app in that mode.
    public static func highContrast(window: RGBA, text: RGBA, highlight: RGBA, highlightText: RGBA,
                                    button: RGBA, buttonText: RGBA, grayText: RGBA) -> Palette {
        Palette(background: window, highContrastColors: [
            .text: text, .secondary: text, .tertiary: grayText,
            .accent: highlight, .onAccent: highlightText, .danger: highlight, .onDanger: highlightText,
            .ok: text, .warning: text, .critical: text,
            .track: grayText, .divider: text,
            .button: button, .buttonHover: highlight, .buttonPressed: highlight, .rowHover: highlight, .focus: text,
        ])
    }

    init(background: RGBA, colors: [Ink: RGBA]) { self.background = background; self.colors = colors }
    init(background: RGBA, highContrastColors: [Ink: RGBA]) { self.init(background: background, colors: highContrastColors); highContrast = true }

    /// The text colour on a button of `style` in `state`.
    public func label(_ style: FlyoutButton.Style, hot: Bool) -> Ink {
        switch style {
        case .primary: return .onAccent
        case .danger: return .onDanger
        case .normal, .row: return hot && highContrast ? .onAccent : .text
        }
    }
}
