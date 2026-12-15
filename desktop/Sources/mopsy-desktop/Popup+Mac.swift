#if os(macOS)
import AppKit
import MopsyPanel

/// The Mac has the menu bar app; here the window is only for working on the views. Esc and focus loss don't close it.
@MainActor enum Popup {
    private(set) static var painted = true
    static func attach(_ window: NSWindow, _ o: DesktopPanel.Options, model: PanelModel) {
        if let dir = o.selfTest { SelfTest.start(dir, model: model) }
    }
    static func close(_ why: String) {
        Log.line("CLOSE \(why)")
        DesktopPanel.release()
        exit(0)
    }
    static func loseFocus() { close("focus lost (simulated)") }
}
#endif
