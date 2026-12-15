// Linux-only helpers for the spike: the GTK 4 / X11 calls SwiftCrossUI doesn't expose. Pointers are untyped so the
// Swift side never imports GTK's headers a second time (SwiftCrossUI's Gtk module already owns them).
#pragma once

/// 1 when the window's surface is on X11, 0 on Wayland (or not realized yet).
int shim_is_x11(void *gtk_window);
/// Undecorated, kept above other windows, out of the taskbar and pager. Call before the window is first shown.
void shim_style_popup(void *gtk_window);
/// Moves a mapped window to screen coordinates. X11 only: Wayland clients can't place their own toplevels.
int shim_move(void *gtk_window, int x, int y);
void shim_set_visible(void *gtk_window, int visible);
void shim_present(void *gtk_window);
/// Size of the screen the window is on (the first monitor if not yet mapped).
void shim_monitor_size(void *gtk_window, int *w, int *h);
/// Calls cb(ctx) on the GTK main loop the next time the window paints a frame.
void shim_on_next_paint(void *gtk_window, void (*cb)(void *ctx), void *ctx);
/// A GLib main-loop source for an fd (a D-Bus socket, say): cb(fd, ctx) runs on the GTK thread when it's readable.
unsigned shim_watch_fd(int fd, void (*cb)(int fd, void *ctx), void *ctx);
/// A plain GTK window to take focus away from the panel, as a click on another app would.
void *shim_decoy_window(void);
