#if os(Linux)
import DesktopShim
import Foundation
import Glibc
import Gtk
import MopsyPanel

/// The window's behaviour on Linux: as a popup (`--popup`), no title bar, above other windows, out of the taskbar,
/// placed by the tray icon on X11, and closed when it loses focus. Esc closes it in either mode.
@MainActor enum Popup {
    private static var window: UnsafeMutableRawPointer?
    private static var options = DesktopPanel.Options()
    /// Focus loss only counts once the window has had the focus.
    private static var wasActive = false
    private(set) static var painted = false

    static func attach(_ w: Gtk.ApplicationWindow, _ o: DesktopPanel.Options, model: PanelModel) {
        guard window == nil else { return }
        let ptr = UnsafeMutableRawPointer(w.widgetPointer)
        window = ptr
        options = o
        if o.popup { mopsy_style_popup(ptr) }
        w.setEscapeKeyPressedHandler { MainActor.assumeIsolated { Popup.close("escape") } }
        // swift-cross-ui 0.11.0's Gtk wrapper reads the notify signal's GParamSpec* argument as a gboolean, so the
        // value it passes is always true: read the property. Its own handler (scene phase) still runs first.
        let previous = w.notifyIsActive
        w.notifyIsActive = { [unowned w] _ in
            let active = w.isActive
            previous?(active)
            MainActor.assumeIsolated { Popup.activeChanged(active) }
        }
        mopsy_on_signal(SIGTERM, { _ in exit(0) }, nil)
        mopsy_on_signal(SIGINT, { _ in exit(0) }, nil)
        mopsy_on_next_paint(ptr, { _ in
            MainActor.assumeIsolated {
                Popup.painted = true
                Log.line("FIRST_FRAME since_process_start_ms=\(Startup.sinceProcessStartMs()) x11=\(Popup.window.map { mopsy_is_x11($0) == 1 } ?? false)")
                Popup.place()
            }
        }, nil)
        // Before the window is mapped too, so window managers that honour it don't show it elsewhere first.
        place()
        if let dir = o.selfTest { SelfTest.start(dir, model: model) }
    }

    private static func activeChanged(_ active: Bool) {
        if active { wasActive = true; return }
        guard options.popup, wasActive else { return }
        close("focus lost")
    }

    /// By the tray icon, on the screen it was clicked on. X11 only: on Wayland the compositor places the window
    /// (GNOME centres it) and the tray host rarely knows where the click was anyway.
    static func place() {
        guard let window, options.popup, let at = options.at, mopsy_is_x11(window) == 1 else { return }
        var screens: [DesktopPanel.Rect] = []
        var x: Int32 = 0, y: Int32 = 0, w: Int32 = 0, h: Int32 = 0
        while mopsy_monitor(Int32(screens.count), &x, &y, &w, &h) == 1 {
            screens.append(DesktopPanel.Rect(x: Int(x), y: Int(y), width: Int(w), height: Int(h)))
        }
        guard let screen = DesktopPanel.screen(containing: at, in: screens) else { return }
        var pw: Int32 = 0, ph: Int32 = 0
        mopsy_window_size(window, Int32(PanelSize.width), Int32(PanelSize.height), &pw, &ph)
        let p = DesktopPanel.place(anchor: at, width: Int(pw), height: Int(ph), screen: screen)
        let moved = mopsy_move(window, Int32(p.x), Int32(p.y)) == 1
        Log.line("PLACE at=\(at.x),\(at.y) screen=\(screen.x),\(screen.y),\(screen.width)x\(screen.height) window=\(pw)x\(ph) -> \(p.x),\(p.y) moved=\(moved)")
    }

    /// Ends the process: nothing of the panel stays in memory between clicks.
    static func close(_ why: String) {
        Log.line("CLOSE \(why)")
        DesktopPanel.release()
        exit(0)
    }

    /// Another window takes the focus, as clicking another app would. For the self-test.
    static func loseFocus() { _ = mopsy_decoy_window() }
}
#endif
