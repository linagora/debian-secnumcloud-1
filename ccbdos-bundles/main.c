/* SPDX-License-Identifier: LGPL-2.1-or-later */

#include <adwaita.h>

#include "bundles.h"

typedef struct {
    AdwToastOverlay *toasts;
    AdwBanner *banner;
    GtkListBox *list;
    GtkSpinner *spinner;
    GDBusConnection *bus;
    char *done_message;
} App;

static void refresh(App *app);

static void app_free(App *app)
{
    g_clear_object(&app->bus);
    g_free(app->done_message);
    g_free(app);
}

static void show_toast(App *app, const char *message)
{
    adw_toast_overlay_add_toast(app->toasts, adw_toast_new(message));
}

static void show_error(App *app, GError *error)
{
    g_dbus_error_strip_remote_error(error);
    show_toast(app, error->message);
}

static void set_busy(App *app, gboolean busy)
{
    gtk_widget_set_sensitive(GTK_WIDGET(app->list), !busy);
    gtk_widget_set_visible(GTK_WIDGET(app->spinner), busy);
    gtk_spinner_set_spinning(app->spinner, busy);
}

static void on_done(GObject *source, GAsyncResult *result, gpointer user_data)
{
    App *app = user_data;
    g_autoptr(GError) error = NULL;

    set_busy(app, FALSE);
    if (bundle_set_enabled_finish(result, &error))
        show_toast(app, app->done_message);
    else
        show_error(app, error);
    refresh(app);
}

static void on_toggle(GtkButton *button, App *app)
{
    const char *name = g_object_get_data(G_OBJECT(button), "bundle");
    gboolean enable = GPOINTER_TO_INT(g_object_get_data(G_OBJECT(button), "enable"));

    g_free(app->done_message);
    if (enable)
        app->done_message = g_strdup_printf("%s added. Restart to apply.", name);
    else
        app->done_message = g_strdup_printf("%s removed. Restart to apply.", name);

    set_busy(app, TRUE);
    bundle_set_enabled_async(app->bus, name, enable, on_done, app);
}

static const char *state_label(const Bundle *bundle)
{
    if (bundle->enabled && bundle->merged)
        return "Active";
    if (bundle->enabled)
        return "Added, active after restart";
    if (bundle->merged)
        return "Removed, inactive after restart";
    return "Not installed";
}

static GtkWidget *make_row(App *app, const Bundle *bundle)
{
    GtkWidget *row = adw_action_row_new();
    GtkWidget *button = gtk_button_new_with_label(bundle->enabled ? "Remove" : "Add");

    adw_preferences_row_set_title(ADW_PREFERENCES_ROW(row), bundle->name);
    if (bundle->size) {
        g_autofree char *size = g_format_size_full(bundle->size, G_FORMAT_SIZE_IEC_UNITS);
        g_autofree char *subtitle = g_strdup_printf("%s (%s)", state_label(bundle), size);
        adw_action_row_set_subtitle(ADW_ACTION_ROW(row), subtitle);
    } else {
        adw_action_row_set_subtitle(ADW_ACTION_ROW(row), state_label(bundle));
    }

    gtk_widget_set_valign(button, GTK_ALIGN_CENTER);
    g_object_set_data_full(G_OBJECT(button), "bundle", g_strdup(bundle->name), g_free);
    g_object_set_data(G_OBJECT(button), "enable", GINT_TO_POINTER(!bundle->enabled));
    g_signal_connect(button, "clicked", G_CALLBACK(on_toggle), app);
    adw_action_row_add_suffix(ADW_ACTION_ROW(row), button);
    return row;
}

static void refresh(App *app)
{
    g_autoptr(GPtrArray) bundles = bundles_list();

    gtk_list_box_remove_all(app->list);
    for (guint i = 0; i < bundles->len; i++)
        gtk_list_box_append(app->list, make_row(app, g_ptr_array_index(bundles, i)));
    adw_banner_set_revealed(app->banner, bundles_restart_needed(bundles));
}

static void on_restart_done(GObject *source, GAsyncResult *result, gpointer user_data)
{
    App *app = user_data;
    g_autoptr(GError) error = NULL;
    g_autoptr(GVariant) reply =
        g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);

    if (!reply)
        show_error(app, error);
}

static void on_restart(AdwBanner *banner, App *app)
{
    /* logind applique sa propre règle polkit au redémarrage */
    g_dbus_connection_call(app->bus, "org.freedesktop.login1", "/org/freedesktop/login1",
                           "org.freedesktop.login1.Manager", "Reboot", g_variant_new("(b)", TRUE),
                           NULL, G_DBUS_CALL_FLAGS_ALLOW_INTERACTIVE_AUTHORIZATION, G_MAXINT, NULL,
                           on_restart_done, app);
}

static void on_activate(GApplication *gapp, gpointer user_data)
{
    GtkWindow *existing = gtk_application_get_active_window(GTK_APPLICATION(gapp));
    g_autoptr(GError) error = NULL;

    if (existing) {
        gtk_window_present(existing);
        return;
    }

    App *app = g_new0(App, 1);
    app->bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &error);
    if (!app->bus) {
        g_printerr("ccbdos-bundles: no system bus: %s\n", error->message);
        app_free(app);
        return;
    }
    if (!bundles_subscribe(app->bus, &error))
        g_warning("systemd subscription failed: %s", error->message);

    GtkWidget *window = adw_application_window_new(GTK_APPLICATION(gapp));
    gtk_window_set_title(GTK_WINDOW(window), "Bundles");
    gtk_window_set_default_size(GTK_WINDOW(window), 480, 560);
    g_object_set_data_full(G_OBJECT(window), "app", app, (GDestroyNotify)app_free);

    GtkWidget *header = adw_header_bar_new();
    app->spinner = GTK_SPINNER(gtk_spinner_new());
    gtk_widget_set_visible(GTK_WIDGET(app->spinner), FALSE);
    adw_header_bar_pack_end(ADW_HEADER_BAR(header), GTK_WIDGET(app->spinner));

    app->banner = ADW_BANNER(adw_banner_new("Restart to apply the changes"));
    adw_banner_set_button_label(app->banner, "Restart");
    g_signal_connect(app->banner, "button-clicked", G_CALLBACK(on_restart), app);

    app->list = GTK_LIST_BOX(gtk_list_box_new());
    gtk_list_box_set_selection_mode(app->list, GTK_SELECTION_NONE);
    gtk_widget_add_css_class(GTK_WIDGET(app->list), "boxed-list");
    GtkWidget *empty = adw_status_page_new();
    adw_status_page_set_title(ADW_STATUS_PAGE(empty), "No bundle available");
    gtk_list_box_set_placeholder(app->list, empty);

    GtkWidget *clamp = adw_clamp_new();
    adw_clamp_set_child(ADW_CLAMP(clamp), GTK_WIDGET(app->list));
    gtk_widget_set_valign(clamp, GTK_ALIGN_START);
    gtk_widget_set_margin_top(clamp, 24);
    gtk_widget_set_margin_bottom(clamp, 24);
    gtk_widget_set_margin_start(clamp, 12);
    gtk_widget_set_margin_end(clamp, 12);

    GtkWidget *scrolled = gtk_scrolled_window_new();
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(scrolled), clamp);
    gtk_widget_set_vexpand(scrolled, TRUE);

    app->toasts = ADW_TOAST_OVERLAY(adw_toast_overlay_new());
    adw_toast_overlay_set_child(app->toasts, scrolled);

    GtkWidget *toolbar = adw_toolbar_view_new();
    adw_toolbar_view_add_top_bar(ADW_TOOLBAR_VIEW(toolbar), header);
    adw_toolbar_view_add_top_bar(ADW_TOOLBAR_VIEW(toolbar), GTK_WIDGET(app->banner));
    adw_toolbar_view_set_content(ADW_TOOLBAR_VIEW(toolbar), GTK_WIDGET(app->toasts));
    adw_application_window_set_content(ADW_APPLICATION_WINDOW(window), toolbar);

    refresh(app);
    gtk_window_present(GTK_WINDOW(window));
}

int main(int argc, char **argv)
{
    g_autoptr(AdwApplication) application =
        adw_application_new("org.ccbdos.Bundles", G_APPLICATION_DEFAULT_FLAGS);

    g_signal_connect(application, "activate", G_CALLBACK(on_activate), NULL);
    return g_application_run(G_APPLICATION(application), argc, argv);
}
