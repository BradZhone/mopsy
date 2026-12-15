// GTK 4 with its X11 backend, for DesktopShim only. Swift never imports this module: SwiftCrossUI's own Gtk module
// already owns GTK's headers, and two modules declaring the same C types would clash.
#include <gtk/gtk.h>
#include <glib-unix.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/x11/gdkx.h>
#endif
