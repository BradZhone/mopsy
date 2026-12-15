#if os(macOS)
    import AppKit

    /// macOS has the real menu bar app; this only lets the shared views be built and looked at on a Mac.
    @MainActor enum Popup {
        static var isVisible = true
        static var painted = true
        static func attach(_ window: NSWindow) { SelfTest.start() }
        static func openFromTray() async {}
        static func clickElsewhere() {}
        static func selfChecks() {}
    }
#endif
