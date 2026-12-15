import Foundation

public enum TaskbarEdge: Equatable {
    case left, top, right, bottom

    /// `ABM_GETTASKBARPOS`'s `uEdge`.
    public init?(appBarEdge: UInt32) {
        switch appBarEdge {
        case 0: self = .left
        case 1: self = .top
        case 2: self = .right
        case 3: self = .bottom
        default: return nil
        }
    }
}

/// Where the flyout opens: against the taskbar, next to the icon, inside the monitor's work area (the screen
/// minus the taskbar), as Windows' own flyouts do. All in physical pixels.
public enum FlyoutPlacement {
    /// Which edge the taskbar is on, from where the work area stops short of the monitor; `fallback` (the shell's
    /// answer) when the taskbar takes none of this monitor (auto-hide, or it is on another monitor).
    public static func edge(monitor: ScreenRect, work: ScreenRect, fallback: TaskbarEdge?) -> TaskbarEdge {
        if work.bottom < monitor.bottom { return .bottom }
        if work.top > monitor.top { return .top }
        if work.left > monitor.left { return .left }
        if work.right < monitor.right { return .right }
        return fallback ?? .bottom
    }

    /// The anchor to place against: the icon's rectangle; or, when the shell has none (the icon is in the overflow
    /// and Windows 10 gives no rectangle for it), the cursor if it is on this monitor; or the taskbar's corner where
    /// the notification area is.
    public static func anchor(icon: ScreenRect?, cursor: (x: Int32, y: Int32)?, monitor: ScreenRect, edge: TaskbarEdge) -> ScreenRect {
        if let icon, !icon.isEmpty { return icon }
        if let c = cursor, monitor.contains(x: c.x, y: c.y) { return ScreenRect(left: c.x, top: c.y, right: c.x + 1, bottom: c.y + 1) }
        switch edge {
        case .bottom, .right: return ScreenRect(left: monitor.right - 1, top: monitor.bottom - 1, right: monitor.right, bottom: monitor.bottom)
        case .top: return ScreenRect(left: monitor.right - 1, top: monitor.top, right: monitor.right, bottom: monitor.top + 1)
        case .left: return ScreenRect(left: monitor.left, top: monitor.bottom - 1, right: monitor.left + 1, bottom: monitor.bottom)
        }
    }

    /// A `width`×`height` flyout for `anchor`: flush against the taskbar edge with `gap` to spare, centred on the
    /// anchor along it and kept inside the work area. Too tall or wide for the work area: shrunk to fit.
    public static func place(width: Int32, height: Int32, anchor: ScreenRect, work: ScreenRect, edge: TaskbarEdge, gap: Int32) -> ScreenRect {
        let w = min(width, max(1, work.width - 2 * gap)), h = min(height, max(1, work.height - 2 * gap))
        func clamp(_ v: Int32, _ lo: Int32, _ hi: Int32) -> Int32 { max(lo, min(v, hi)) }
        let cx = (anchor.left + anchor.right) / 2, cy = (anchor.top + anchor.bottom) / 2
        let x = clamp(cx - w / 2, work.left + gap, work.right - w - gap)
        let y = clamp(cy - h / 2, work.top + gap, work.bottom - h - gap)
        let origin: (Int32, Int32)
        switch edge {
        case .bottom: origin = (x, work.bottom - h - gap)
        case .top: origin = (x, work.top + gap)
        case .left: origin = (work.left + gap, y)
        case .right: origin = (work.right - w - gap, y)
        }
        return ScreenRect(left: origin.0, top: origin.1, right: origin.0 + w, bottom: origin.1 + h)
    }
}
