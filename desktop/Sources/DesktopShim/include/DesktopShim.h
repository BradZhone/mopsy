// The GTK 4 / X11 calls mopsy-desktop needs that SwiftCrossUI doesn't make. Pointers are untyped so Swift never
// imports GTK's headers a second time (SwiftCrossUI's Gtk module owns them). Linux only; empty elsewhere.
#pragma once

/// 1 when the window's surface is on X11, 0 on Wayland (or not realized yet).
int mopsy_is_x11(void *gtk_window);
/// The popup's look: no title bar, not resizable; on X11 also a utility window kept above the others and left out of
/// the taskbar and pager. Call before the window is first shown.
void mopsy_style_popup(void *gtk_window);
/// Moves a mapped window to screen pixels. X11 only (Wayland clients can't place their own windows): 0 elsewhere.
int mopsy_move(void *gtk_window, int x, int y);
/// The window's size in screen pixels (its size in GTK's units times the monitor's scale).
void mopsy_window_size(void *gtk_window, int width, int height, int *out_w, int *out_h);
/// Monitor `index`'s geometry in screen pixels; 0 when there is no such monitor.
int mopsy_monitor(int index, int *x, int *y, int *w, int *h);
/// Calls cb(ctx) on the GTK main loop the next time the window paints a frame.
void mopsy_on_next_paint(void *gtk_window, void (*cb)(void *ctx), void *ctx);
/// Calls cb(ctx) on the GTK main loop when the process gets `signum` (SIGTERM, SIGINT).
void mopsy_on_signal(int signum, void (*cb)(void *ctx), void *ctx);
/// A plain window that takes the focus, as clicking another app would. For the self-test.
void *mopsy_decoy_window(void);
