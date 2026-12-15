#ifdef __linux__
#include "LinuxShim.h"
#include <gtk/gtk.h>
#include <glib-unix.h>
#include <gdk/x11/gdkx.h>
#include <X11/Xlib.h>
#include <X11/Xatom.h>

static GdkSurface *surface_of(void *w) { return gtk_native_get_surface(GTK_NATIVE(w)); }

int shim_is_x11(void *w) {
    GdkSurface *s = surface_of(w);
    return s && GDK_IS_X11_SURFACE(s);
}

static void set_atoms(Display *d, Window xid, const char *prop, const char **names, int n, int append) {
    Atom atoms[8];
    for (int i = 0; i < n && i < 8; i++) atoms[i] = XInternAtom(d, names[i], False);
    XChangeProperty(d, xid, XInternAtom(d, prop, False), XA_ATOM, 32, append ? PropModeAppend : PropModeReplace,
                    (unsigned char *)atoms, n);
}

void shim_style_popup(void *w) {
    gtk_window_set_decorated(GTK_WINDOW(w), FALSE);
    gtk_window_set_resizable(GTK_WINDOW(w), FALSE);
    gtk_widget_realize(GTK_WIDGET(w));
    GdkSurface *s = surface_of(w);
    if (!s || !GDK_IS_X11_SURFACE(s)) return;
    Display *d = gdk_x11_display_get_xdisplay(gdk_surface_get_display(s));
    Window xid = gdk_x11_surface_get_xid(s);
    // Set before mapping, so the window manager reads them when it first sees the window.
    const char *type[] = {"_NET_WM_WINDOW_TYPE_UTILITY"};
    set_atoms(d, xid, "_NET_WM_WINDOW_TYPE", type, 1, 0);
    const char *state[] = {"_NET_WM_STATE_ABOVE", "_NET_WM_STATE_SKIP_TASKBAR", "_NET_WM_STATE_SKIP_PAGER"};
    set_atoms(d, xid, "_NET_WM_STATE", state, 3, 0);
    XFlush(d);
}

int shim_move(void *w, int x, int y) {
    GdkSurface *s = surface_of(w);
    if (!s || !GDK_IS_X11_SURFACE(s)) return 0;
    Display *d = gdk_x11_display_get_xdisplay(gdk_surface_get_display(s));
    XMoveWindow(d, gdk_x11_surface_get_xid(s), x, y);
    XFlush(d);
    return 1;
}

void shim_set_visible(void *w, int visible) { gtk_widget_set_visible(GTK_WIDGET(w), visible ? TRUE : FALSE); }
void shim_present(void *w) { gtk_window_present(GTK_WINDOW(w)); }

void shim_monitor_size(void *w, int *width, int *height) {
    GdkDisplay *display = gdk_display_get_default();
    GdkSurface *s = surface_of(w);
    GdkMonitor *m = s ? gdk_display_get_monitor_at_surface(display, s) : NULL;
    if (!m) m = g_list_model_get_item(gdk_display_get_monitors(display), 0);
    GdkRectangle r = {0, 0, 0, 0};
    if (m) gdk_monitor_get_geometry(m, &r);
    *width = r.width; *height = r.height;
}

typedef struct { void (*cb)(void *); void *ctx; gulong id; GdkFrameClock *clock; } PaintWait;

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

void shim_on_next_paint(void *w, void (*cb)(void *), void *ctx) {
    PaintWait *p = g_new0(PaintWait, 1);
    p->cb = cb; p->ctx = ctx;
    if (gtk_widget_get_mapped(GTK_WIDGET(w))) on_map(GTK_WIDGET(w), p);
    else g_signal_connect(w, "map", G_CALLBACK(on_map), p);
}

typedef struct { void (*cb)(int, void *); void *ctx; } FdWatch;

static gboolean fd_ready(gint fd, GIOCondition cond, gpointer data) {
    FdWatch *f = data;
    f->cb(fd, f->ctx);
    return G_SOURCE_CONTINUE;
}

unsigned shim_watch_fd(int fd, void (*cb)(int, void *), void *ctx) {
    FdWatch *f = g_new0(FdWatch, 1);
    f->cb = cb; f->ctx = ctx;
    return g_unix_fd_add(fd, G_IO_IN, fd_ready, f);
}

void *shim_decoy_window(void) {
    GtkWidget *w = gtk_window_new();
    gtk_window_set_title(GTK_WINDOW(w), "another app");
    gtk_window_set_default_size(GTK_WINDOW(w), 320, 200);
    gtk_window_set_child(GTK_WINDOW(w), gtk_label_new("Another app took focus"));
    gtk_window_present(GTK_WINDOW(w));
    return w;
}
#endif
