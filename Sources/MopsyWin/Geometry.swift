import Foundation

/// A rectangle in device-independent pixels (1/96 inch), as the flyout is laid out and drawn.
public struct LayoutRect: Equatable {
    public var x, y, w, h: Double
    public init(_ x: Double, _ y: Double, _ w: Double, _ h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }
    public var maxX: Double { x + w }
    public var maxY: Double { y + h }
    public func contains(_ p: LayoutPoint) -> Bool { p.x >= x && p.x < maxX && p.y >= y && p.y < maxY }
    public func offset(dy: Double) -> LayoutRect { LayoutRect(x, y + dy, w, h) }
}

public struct LayoutPoint: Equatable {
    public var x, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

/// A rectangle in physical screen pixels, as Win32 reports them (`RECT`).
public struct ScreenRect: Equatable {
    public var left, top, right, bottom: Int32
    public init(left: Int32, top: Int32, right: Int32, bottom: Int32) {
        self.left = left; self.top = top; self.right = right; self.bottom = bottom
    }
    public var width: Int32 { right - left }
    public var height: Int32 { bottom - top }
    public var isEmpty: Bool { right <= left || bottom <= top }
    public func contains(x: Int32, y: Int32) -> Bool { x >= left && x < right && y >= top && y < bottom }
}

/// An sRGB colour with straight alpha, 0...1.
public struct RGBA: Equatable {
    public var r, g, b, a: Double
    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }

    /// 0xRRGGBB, opaque.
    public init(hex: UInt32, alpha: Double = 1) {
        self.init(Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255, Double(hex & 0xFF) / 255, alpha)
    }

    /// A Win32 COLORREF (0x00BBGGRR).
    public init(colorref c: UInt32) { self.init(Double(c & 0xFF) / 255, Double(c >> 8 & 0xFF) / 255, Double(c >> 16 & 0xFF) / 255) }

    /// 0xAARRGGBB, for the Direct2D shim.
    public var argb: UInt32 {
        func byte(_ v: Double) -> UInt32 { UInt32((min(1, max(0, v)) * 255).rounded()) }
        return byte(a) << 24 | byte(r) << 16 | byte(g) << 8 | byte(b)
    }

    public func alpha(_ a: Double) -> RGBA { RGBA(r, g, b, a) }
    public func mixed(with o: RGBA, _ t: Double) -> RGBA { RGBA(r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t, a) }

    /// WCAG relative luminance.
    public var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }
}
