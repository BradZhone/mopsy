// A bare GTK 4 window with a label, to tell GTK's own memory from the panel's under the same X server.
//   cc ci/gtk-baseline.c $(pkg-config --cflags --libs gtk4) -o gtk-baseline && ./gtk-baseline
#include <gtk/gtk.h>
#include <stdio.h>

static gboolean report(gpointer app) {
    FILE *f = fopen("/proc/self/status", "r");
    char line[256];
    while (f && fgets(line, sizeof line, f)) if (g_str_has_prefix(line, "VmRSS")) printf("gtk-baseline %s", line);
    if (f) fclose(f);
    fflush(stdout);
    g_application_quit(G_APPLICATION(app));
    return G_SOURCE_REMOVE;
}

static void activate(GtkApplication *app, gpointer data) {
    GtkWidget *w = gtk_application_window_new(app);
    gtk_window_set_default_size(GTK_WINDOW(w), 400, 600);
    gtk_window_set_child(GTK_WINDOW(w), gtk_label_new("baseline"));
    gtk_window_present(GTK_WINDOW(w));
    g_timeout_add_seconds(4, report, app);
}

int main(int argc, char **argv) {
    GtkApplication *app = gtk_application_new("dev.mopsy.gtkbaseline", G_APPLICATION_DEFAULT_FLAGS);
    g_signal_connect(app, "activate", G_CALLBACK(activate), NULL);
    return g_application_run(G_APPLICATION(app), argc, argv);
}
