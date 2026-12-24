/* SPDX-License-Identifier: LGPL-2.1-or-later
 *
 * État des bundles et opérations d'ajout et de retrait (ADR-0021).
 * Le programme n'a aucun droit : il lit l'état dans des fichiers et demande à systemd
 * de démarrer les unités ccbdos-bundle-{enable,disable}@<bundle>.service. */

#pragma once

#include <gio/gio.h>
#include <glib.h>

typedef struct {
    char *name;
    gboolean enabled; /* lien /var/lib/extensions/<name>.raw présent */
    gboolean merged;  /* fusionné dans /usr depuis le dernier boot */
    guint64 size;     /* octets une fois décompressé, 0 si inconnue */
} Bundle;

/* Liste triée des bundles proposés par l'image (tableau de Bundle*). */
GPtrArray *bundles_list(void);
void bundle_free(Bundle *bundle);

/* TRUE si un ajout ou un retrait attend un redémarrage. */
gboolean bundles_restart_needed(GPtrArray *bundles);

/* À appeler une fois : demande à systemd d'émettre le signal JobRemoved. */
gboolean bundles_subscribe(GDBusConnection *bus, GError **error);

void bundle_set_enabled_async(GDBusConnection *bus, const char *name, gboolean enable,
                              GAsyncReadyCallback callback, gpointer user_data);
gboolean bundle_set_enabled_finish(GAsyncResult *result, GError **error);
