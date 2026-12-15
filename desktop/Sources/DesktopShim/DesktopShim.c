#ifdef __linux__
#include "DesktopShim.h"
#include <gtk/gtk.h>
#include <glib-unix.h>
#include <gdk/x11/gdkx.h>
#include <X11/Xlib.h>
#include <X11/Xatom.h>

static GdkSurface *surface_of(void *w) { return gtk_native_get_surface(GTK_NATIVE(w)); }

int mopsy_is_x11(void *w) {
    GdkSurface *s = surface_of(w);
    return s && GDK_IS_X11_SURFACE(s);
}

static void set_atoms(Display *d, Window xid, const char *prop, const char **names, int n) {
    Atom atoms[4];
    for (int i = 0; i < n && i < 4; i++) atoms[i] = XInternAtom(d, names[i], False);
    XChangeProperty(d, xid, XInternAtom(d, prop, False), XA_ATOM, 32, PropModeReplace, (unsigned char *)atoms, n < 4 ? n : 4);
}

void mopsy_style_popup(void *w) {
    gtk_window_set_decorated(GTK_WINDOW(w), FALSE);
    gtk_window_set_resizable(GTK_WINDOW(w), FALSE);
    gtk_widget_realize(GTK_WIDGET(w));
    GdkSurface *s = surface_of(w);
    if (!s || !GDK_IS_X11_SURFACE(s)) return;
    Display *d = gdk_x11_display_get_xdisplay(gdk_surface_get_display(s));
    Window xid = gdk_x11_surface_get_xid(s);
    // Set before the window is mapped, so the window manager reads them when it first sees it.
    const char *type[] = {"_NET_WM_WINDOW_TYPE_UTILITY"};
    set_atoms(d, xid, "_NET_WM_WINDOW_TYPE", type, 1);
    const char *state[] = {"_NET_WM_STATE_ABOVE", "_NET_WM_STATE_SKIP_TASKBAR", "_NET_WM_STATE_SKIP_PAGER"};
    set_atoms(d, xid, "_NET_WM_STATE", state, 3);
    XFlush(d);
}

int mopsy_move(void *w, int x, int y) {
    GdkSurface *s = surface_of(w);
    if (!s || !GDK_IS_X11_SURFACE(s)) return 0;
    Display *d = gdk_x11_display_get_xdisplay(gdk_surface_get_display(s));
    XMoveWindow(d, gdk_x11_surface_get_xid(s), x, y);
    XFlush(d);
    return 1;
}

static int scale_of(void *w) {
    GdkSurface *s = surface_of(w);
    return s ? MAX(1, gdk_surface_get_scale_factor(s)) : 1;
}

void mopsy_window_size(void *w, int width, int height, int *out_w, int *out_h) {
    int scale = scale_of(w);
    *out_w = width * scale;
    *out_h = height * scale;
}

int mopsy_monitor(int index, int *x, int *y, int *w, int *h) {
    GdkDisplay *display = gdk_display_get_default();
    if (!display) return 0;
    GListModel *monitors = gdk_display_get_monitors(display);
    if (index < 0 || (guint)index >= g_list_model_get_n_items(monitors)) return 0;
    GdkMonitor *m = g_list_model_get_item(monitors, index);
    GdkRectangle r;
    gdk_monitor_get_geometry(m, &r);
    int scale = MAX(1, gdk_monitor_get_scale_factor(m));
    g_object_unref(m);
    // GTK reports monitors in its own units; X11 positions (and the tray's click) are in screen pixels.
    *x = r.x * scale; *y = r.y * scale; *w = r.width * scale; *h = r.height * scale;
    return 1;
}

typedef struct { void (*cb)(void *); void *ctx; gulong id; } PaintWait;

static void after_paint(GdkFrameClock *clock, gpointer data) {
    PaintWait *p = data;
    g_signal_handler_disconnect(clock, p->id);
    p->cb(p->ctx);
    g_free(p);
}

static void on_map(GtkWidget *widget, gpointer data) {
    PaintWait *p = data;
    g_signal_handlers_disconnect_by_func(widget, on_map, data);
    GdkFrameClock *clock = gdk_surface_get_frame_clock(surface_of(widget));
    p->id = g_signal_connect(clock, "after-paint", G_CALLBACK(after_paint), p);
}

void mopsy_on_next_paint(void *w, void (*cb)(void *), void *ctx) {
    PaintWait *p = g_new0(PaintWait, 1);
    p->cb = cb; p->ctx = ctx;
    if (gtk_widget_get_mapped(GTK_WIDGET(w))) on_map(GTK_WIDGET(w), p);
    else g_signal_connect(w, "map", G_CALLBACK(on_map), p);
}

typedef struct { void (*cb)(void *); void *ctx; } SignalWait;

static gboolean on_signal(gpointer data) {
    SignalWait *s = data;
    s->cb(s->ctx);
    return G_SOURCE_CONTINUE;
}

void mopsy_on_signal(int signum, void (*cb)(void *), void *ctx) {
    SignalWait *s = g_new0(SignalWait, 1);
    s->cb = cb; s->ctx = ctx;
    g_unix_signal_add(signum, on_signal, s);
}

void *mopsy_decoy_window(void) {
    GtkWidget *w = gtk_window_new();
    gtk_window_set_title(GTK_WINDOW(w), "another app");
    gtk_window_set_default_size(GTK_WINDOW(w), 320, 160);
    gtk_window_set_child(GTK_WINDOW(w), gtk_label_new("Another app took the focus"));
    gtk_window_present(GTK_WINDOW(w));
    return w;
}
#endif
