#if os(Linux)
    import Foundation
    import Glibc
    import Gtk
    import LinuxShim

    /// The panel as a small undecorated window. GTK 4 has no API to place a window; on X11 the shim moves it with
    /// Xlib, on Wayland the compositor decides where it goes.
    @MainActor enum Popup {
        static var window: UnsafeMutableRawPointer?
        static var isVisible = false
        static var painted = false
        static var wasActive = false
        static var openedAt = Date.distantPast

        static func attach(_ w: Gtk.ApplicationWindow) {
            guard window == nil else { return }
            let ptr = UnsafeMutableRawPointer(w.widgetPointer)
            window = ptr
            shim_style_popup(ptr)
            SelfTest.log("LINUX x11=\(shim_is_x11(ptr) == 1) GDK_BACKEND=\(ProcessInfo.processInfo.environment["GDK_BACKEND"] ?? "-") WAYLAND_DISPLAY=\(ProcessInfo.processInfo.environment["WAYLAND_DISPLAY"] ?? "-")")
            // SwiftCrossUI uses is-active for scene phase; keep its handler and add close-on-focus-loss.
            // swift-cross-ui 0.11.0's Gtk wrapper reads the notify signal's GParamSpec* argument as a gboolean, so
            // the value it passes is always true; read the property instead.
            let previous = w.notifyIsActive
            w.notifyIsActive = { [unowned w] _ in
                let active = w.isActive
                previous?(active)
                MainActor.assumeIsolated {
                    SelfTest.log("IS_ACTIVE \(active)")
                    if active { wasActive = true } else if wasActive && isVisible { hide(reason: "focus lost") }
                }
            }
            shim_on_next_paint(ptr, { _ in
                MainActor.assumeIsolated {
                    Popup.painted = true
                    SelfTest.log("FIRST_FRAME since_process_start_ms=\(SelfTest.sinceProcessStartMs())")
                }
            }, nil)
            isVisible = true  // SwiftCrossUI presents the window right after this.
            if SelfTest.dir == nil {
                // A tray app starts hidden; without the tray (on another branch) just keep it open.
                Task { @MainActor in place() }
            } else {
                SelfTest.start()
            }
        }

        /// The StatusNotifierItem's Activate(x, y) gives the click position on X11; Wayland hosts usually send 0, 0.
        /// The spike anchors to the top-right corner, where GNOME and KDE put the tray by default.
        static func place() {
            guard let window else { return }
            var sw: Int32 = 0, sh: Int32 = 0
            shim_monitor_size(window, &sw, &sh)
            let x = Int32(max(0, Int(sw) - 400 - 12)), y: Int32 = 36
            let moved = shim_move(window, x, y)
            SelfTest.log("PLACE screen=\(sw)x\(sh) at=\(x),\(y) moved=\(moved == 1)")
        }

        static func openFromTray() async {
            guard let window else { return }
            if !isVisible { shim_set_visible(window, 1) }
            shim_present(window)
            isVisible = true
            openedAt = Date()
            // Moving needs the window mapped; give the window manager a moment to map it.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 100_000_000)
                place()
            }
        }

        static func hide(reason: String) {
            guard let window else { return }
            shim_set_visible(window, 0)
            isVisible = false
            wasActive = false
            SelfTest.log("HIDE reason=\(reason)")
        }

        /// Another app takes focus, as clicking outside the panel would.
        static func clickElsewhere() { _ = shim_decoy_window() }

        /// The tray code's D-Bus connection is an fd; a GLib source wakes the GTK loop when it's readable. Here a
        /// background thread writes to one end of a socket pair and the callback must run on the main thread.
        static func selfChecks() {
            var fds: [Int32] = [0, 0]
            guard socketpair(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0, &fds) == 0 else { return }
            _ = shim_watch_fd(fds[0], { fd, _ in
                var b: UInt8 = 0
                _ = read(fd, &b, 1)
                SelfTest.log("FD_SOURCE fired main_thread=\(Thread.isMainThread)")
            }, nil)
            let w = fds[1]
            Thread.detachNewThread {
                Thread.sleep(forTimeInterval: 0.3)
                var b: UInt8 = 1
                _ = write(w, &b, 1)
            }
        }
    }
#endif
