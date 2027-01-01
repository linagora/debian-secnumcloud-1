/* SPDX-License-Identifier: LGPL-2.1-or-later */

#include "bundles.h"

#include <string.h>

#define SYSUPDATE_DIR "/usr/lib/sysupdate.d"
#define EXTENSIONS_DIR "/var/lib/extensions"
#define RELEASE_DIR "/usr/lib/extension-release.d"

#define SIZES_DIR "/usr/lib/ccbdos/bundle-sizes"
#define RESERVE_FILE "/usr/lib/ccbdos/var-reserve"

#define SYSTEMD_NAME "org.freedesktop.systemd1"
#define SYSTEMD_PATH "/org/freedesktop/systemd1"
#define SYSTEMD_MANAGER "org.freedesktop.systemd1.Manager"

/* Même jeu de caractères que la règle polkit : [a-z0-9][a-z0-9-]* */
static gboolean valid_name(const char *name)
{
    if (!g_ascii_islower(name[0]) && !g_ascii_isdigit(name[0]))
        return FALSE;
    for (const char *p = name; *p; p++)
        if (!g_ascii_islower(*p) && !g_ascii_isdigit(*p) && *p != '-')
            return FALSE;
    return TRUE;
}

void bundle_free(Bundle *bundle)
{
    if (!bundle)
        return;
    g_free(bundle->name);
    g_free(bundle);
}

static gint compare_bundles(gconstpointer a, gconstpointer b)
{
    const Bundle *x = *(Bundle *const *)a;
    const Bundle *y = *(Bundle *const *)b;

    return g_strcmp0(x->name, y->name);
}

/* Le lien que systemd-sysupdate crée pour un bundle ajouté */
static gboolean bundle_link_exists(const char *name)
{
    g_autofree char *link = g_strdup_printf(EXTENSIONS_DIR "/%s.raw", name);

    return g_file_test(link, G_FILE_TEST_IS_SYMLINK);
}

/* Nombre d'octets écrit dans un fichier de l'image, 0 s'il manque */
static guint64 read_bytes(const char *path)
{
    g_autofree char *content = NULL;

    if (!g_file_get_contents(path, &content, NULL, NULL))
        return 0;
    return g_ascii_strtoull(content, NULL, 10);
}

static guint64 bundle_size(const char *name)
{
    g_autofree char *path = g_strdup_printf(SIZES_DIR "/%s", name);

    return read_bytes(path);
}

/* Même calcul que check-var-space, pour le message seulement : c'est l'unité qui refuse */
static GError *no_space_error(const char *name)
{
    g_autoptr(GFile) var = g_file_new_for_path("/var");
    g_autoptr(GFileInfo) info =
        g_file_query_filesystem_info(var, G_FILE_ATTRIBUTE_FILESYSTEM_FREE, NULL, NULL);
    guint64 available =
        info ? g_file_info_get_attribute_uint64(info, G_FILE_ATTRIBUTE_FILESYSTEM_FREE) : 0;
    g_autofree char *needed = g_format_size_full(bundle_size(name) + read_bytes(RESERVE_FILE),
                                                 G_FORMAT_SIZE_IEC_UNITS);
    g_autofree char *free_space = g_format_size_full(available, G_FORMAT_SIZE_IEC_UNITS);

    return g_error_new(G_IO_ERROR, G_IO_ERROR_NO_SPACE,
                       "%s not added: /var needs %s free, has %s", name, needed, free_space);
}

GPtrArray *bundles_list(void)
{
    GPtrArray *list = g_ptr_array_new_with_free_func((GDestroyNotify)bundle_free);
    g_autoptr(GDir) dir = g_dir_open(SYSUPDATE_DIR, 0, NULL);
    const char *file;

    if (!dir)
        return list;

    /* finalize-sysupdate écrit <bundle>.feature pour chaque bundle de l'image */
    while ((file = g_dir_read_name(dir))) {
        if (!g_str_has_suffix(file, ".feature"))
            continue;

        g_autofree char *name = g_strndup(file, strlen(file) - strlen(".feature"));
        if (!valid_name(name))
            continue;

        g_autofree char *release = g_strdup_printf(RELEASE_DIR "/extension-release.%s", name);

        Bundle *bundle = g_new0(Bundle, 1);
        bundle->name = g_steal_pointer(&name);
        bundle->enabled = bundle_link_exists(bundle->name);
        bundle->merged = g_file_test(release, G_FILE_TEST_EXISTS);
        bundle->size = bundle_size(bundle->name);
        g_ptr_array_add(list, bundle);
    }

    g_ptr_array_sort(list, compare_bundles);
    return list;
}

gboolean bundles_restart_needed(GPtrArray *bundles)
{
    for (guint i = 0; i < bundles->len; i++) {
        const Bundle *bundle = g_ptr_array_index(bundles, i);
        if (bundle->enabled != bundle->merged)
            return TRUE;
    }
    return FALSE;
}

gboolean bundles_subscribe(GDBusConnection *bus, GError **error)
{
    g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
        bus, SYSTEMD_NAME, SYSTEMD_PATH, SYSTEMD_MANAGER, "Subscribe", NULL, NULL,
        G_DBUS_CALL_FLAGS_NONE, -1, NULL, error);

    return reply != NULL;
}

/* Une opération = le démarrage d'une unité, suivi jusqu'au signal JobRemoved. */
typedef struct {
    GDBusConnection *bus;
    char *unit;
    char *name;
    gboolean enable;
    guint subscription;
} Operation;

static void operation_unsubscribe(Operation *op)
{
    if (op->subscription) {
        g_dbus_connection_signal_unsubscribe(op->bus, op->subscription);
        op->subscription = 0;
    }
}

static void operation_free(Operation *op)
{
    operation_unsubscribe(op);
    g_object_unref(op->bus);
    g_free(op->unit);
    g_free(op->name);
    g_free(op);
}

static void on_job_removed(GDBusConnection *bus, const char *sender, const char *path,
                           const char *interface, const char *signal, GVariant *parameters,
                           gpointer user_data)
{
    GTask *task = user_data;
    Operation *op = g_task_get_task_data(task);
    guint32 id;
    const char *job, *unit, *result;

    g_variant_get(parameters, "(u&o&s&s)", &id, &job, &unit, &result);
    if (g_strcmp0(unit, op->unit) != 0 || g_task_get_completed(task))
        return;

    operation_unsubscribe(op);
    if (g_strcmp0(result, "done") != 0)
        g_task_return_new_error(task, G_IO_ERROR, G_IO_ERROR_FAILED,
                                "%s ended with result \"%s\" (see journalctl -u %s)", unit,
                                result, unit);
    else if (op->enable && !bundle_link_exists(op->name))
        /* Un refus d'ExecCondition= (place libre de /var) donne aussi "done" : l'unité est
         * passée, pas en échec. L'absence du lien le distingue d'un ajout réussi. */
        g_task_return_error(task, no_space_error(op->name));
    else
        g_task_return_boolean(task, TRUE);
}

static void on_start_unit(GObject *source, GAsyncResult *result, gpointer user_data)
{
    GTask *task = user_data;
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);

    if (reply) {
        /* Le travail continue : la tâche se termine au signal JobRemoved. */
        g_variant_unref(reply);
    } else if (!g_task_get_completed(task)) {
        operation_unsubscribe(g_task_get_task_data(task));
        g_task_return_error(task, error);
    } else {
        g_error_free(error);
    }
    g_object_unref(task);
}

void bundle_set_enabled_async(GDBusConnection *bus, const char *name, gboolean enable,
                              GAsyncReadyCallback callback, gpointer user_data)
{
    Operation *op = g_new0(Operation, 1);
    GTask *task = g_task_new(NULL, NULL, callback, user_data);

    op->bus = g_object_ref(bus);
    op->name = g_strdup(name);
    op->enable = enable;
    op->unit = g_strdup_printf("ccbdos-bundle-%s@%s.service", enable ? "enable" : "disable", name);
    g_task_set_task_data(task, op, (GDestroyNotify)operation_free);

    /* Abonné avant StartUnit : le signal ne peut pas être manqué. Le signal garde une
     * référence sur la tâche, l'appel D-Bus garde celle de g_task_new(). */
    op->subscription = g_dbus_connection_signal_subscribe(
        bus, SYSTEMD_NAME, SYSTEMD_MANAGER, "JobRemoved", SYSTEMD_PATH, NULL,
        G_DBUS_SIGNAL_FLAGS_NONE, on_job_removed, g_object_ref(task), g_object_unref);

    /* ALLOW_INTERACTIVE_AUTHORIZATION : polkit peut demander le mot de passe à l'utilisateur.
     * Le délai est infini, la réponse attend la saisie. */
    g_dbus_connection_call(bus, SYSTEMD_NAME, SYSTEMD_PATH, SYSTEMD_MANAGER, "StartUnit",
                           g_variant_new("(ss)", op->unit, "replace"), G_VARIANT_TYPE("(o)"),
                           G_DBUS_CALL_FLAGS_ALLOW_INTERACTIVE_AUTHORIZATION, G_MAXINT, NULL,
                           on_start_unit, task);
}

gboolean bundle_set_enabled_finish(GAsyncResult *result, GError **error)
{
    return g_task_propagate_boolean(G_TASK(result), error);
}
