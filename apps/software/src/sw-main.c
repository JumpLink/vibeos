/* vibeos-software: Software, VibeOS's app store.
 *
 * The catalog is the store at vibeos.top (API v1, sw-api.h); installing, updating and uninstalling are App
 * Installer's, through its D-Bus interface vibeos.Installer1 (sw-installer.h): Software never sees a password, polkit
 * asks for it in the shell. What is installed comes from dpkg's status file, read by Software itself.
 *
 * The environment, for tests and pictures:
 *
 *   VIBEOS_STORE_URL              the store (default https://vibeos.top): a local copy of the server for anything that
 *                                 writes (an account, reviews)
 *   VIBEOS_SOFTWARE_TOKEN_FILE    keep the account's token in this file (0600) instead of the login keyring
 *   VIBEOS_SOFTWARE_DPKG_STATUS   read the installed packages from this file instead of /var/lib/dpkg/status
 *   VIBEOS_SOFTWARE_PAGE          steps to walk once the window shows, ';' between them ("tab:apps;app:org.gnome.
 *                                 Maps"; sw-window.c has the list)
 *   VIBEOS_INSTALLER_DEMO         App Installer's canned states (its inst-demo.h), when it runs with it
 *   G_MESSAGES_DEBUG              vibeos-software-frames: how smoothly each run of frames went (sw-window.c);
 *                                 vibeos-page-stack: every frame of a page's transition (libvibeos)
 *
 * Closing the window while a job runs hides it: Software stays until App Installer reports the job's end, so that
 * the result is still told (and recorded) and the account's device list stays right.
 *
 * `vibeos-software --check-updates` opens no window: it asks the store for updates once and suggests the new ones in
 * a notification (sw-check.h), for the user timer vibeos-software-updates.timer. The notification's action, the app
 * action "show-updates", opens Software on Mine. The app action "show-system-update" (Settings > System > System
 * updates) opens it on the System update's page (sw-system.c). The app action "show-app" ((ss): an app's id in the
 * store, and what to search for instead while the store has no app of that id, "" for nothing) opens it on that app's
 * page, or on that search's results; "search" (s) on a search's results. Vibe's settings use them for the Vibe
 * developer tools; installing is still the user's tap there. */
#include "sw-account.h"
#include "sw-api.h"
#include "sw-check.h"
#include "sw-device.h"
#include "sw-installer.h"
#include "sw-pages.h"
#include "sw-updates.h"
#include "sw-window.h"

#include <glib/gi18n.h>
#include <locale.h>
#include <string.h>
#include <vibeos.h>

#define SW_APP_ID "vibeos.Software"

static GSettings *settings;
static gboolean held;

/* the store's lists: VibeOS's own apps only, or all of them */
static void
apply_source (void)
{
  sw_api_set_source (sw_api_get_default (),
                     settings && g_settings_get_boolean (settings, "vibeos-only") ? "vibeos" : NULL);
}

static void
on_setting_changed (GSettings *s, const char *key, gpointer data)
{
  if (!g_strcmp0 (key, "vibeos-only"))
    apply_source ();
  else if (!g_strcmp0 (key, "update-mode"))
    /* a mode that allows more now: look at once */
    sw_updates_check (sw_updates_get_default (), FALSE);
}

/* the hidden window's jobs are done: it goes, and Software with it */
static void
on_jobs_changed (SwInstaller *installer, const char *package, GApplication *app)
{
  GtkWindow *window;

  if (!held || sw_installer_get_jobs (installer)->len)
    return;
  held = FALSE;
  window = gtk_application_get_active_window (GTK_APPLICATION (app));
  if (window && !gtk_widget_get_visible (GTK_WIDGET (window)))
    gtk_window_destroy (window);
  g_application_release (app);
}

static gboolean
on_close_request (GtkWindow *window, GApplication *app)
{
  if (!sw_installer_get_jobs (sw_installer_get_default ())->len || held)
    return FALSE;
  held = TRUE;
  g_application_hold (app);
  gtk_widget_set_visible (GTK_WIDGET (window), FALSE);
  return TRUE;
}

static void
on_startup (GApplication *app, gpointer data)
{
  GSettingsSchema *schema;

  /* the text follows Font size and Bold text; the stylesheet in sp and dp, over libvibeos's */
  vibeos_init_full (VIBEOS_INIT_SCALED_TEXT);
  vibeos_css_load_resource ("/vibeos/Software/software.css", GTK_STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
  schema = g_settings_schema_source_lookup (g_settings_schema_source_get_default (), SW_APP_ID, TRUE);
  if (schema)
    {
      settings = g_settings_new (SW_APP_ID);
      g_signal_connect (settings, "changed", G_CALLBACK (on_setting_changed), NULL);
      g_settings_schema_unref (schema);
    }
  else
    g_warning ("the settings schema %s is not installed: the defaults stand", SW_APP_ID);
  apply_source ();
  sw_device_load (NULL, NULL);
  sw_installer_get_default ();
  sw_updates_get_default ();
  sw_account_load (sw_account_get_default ());
  g_signal_connect_object (sw_installer_get_default (), "changed", G_CALLBACK (on_jobs_changed), app, 0);
}

static void
on_activate (GApplication *app, gpointer data)
{
  GtkWindow *window = gtk_application_get_active_window (GTK_APPLICATION (app));
  const char *steps = g_getenv ("VIBEOS_SOFTWARE_PAGE");

  if (!window)
    {
      window = GTK_WINDOW (sw_window_new (GTK_APPLICATION (app)));
      g_signal_connect (window, "close-request", G_CALLBACK (on_close_request), app);
      if (steps && *steps)
        sw_window_run_steps (GTK_WIDGET (window), steps);
    }
  /* a window hidden while its jobs finished: shown again, as it was */
  if (held)
    {
      held = FALSE;
      g_application_release (app);
    }
  gtk_window_present (window);
}

/* the update notification's action: the window, on Mine */
static void
on_show_updates (GSimpleAction *action, GVariant *parameter, gpointer data)
{
  GApplication *app = data;
  GtkWindow *window;

  on_activate (app, NULL);
  window = gtk_application_get_active_window (GTK_APPLICATION (app));
  if (window)
    sw_window_show_tab (GTK_WIDGET (window), SW_TAB_MINE);
  /* Mine may be in front already (no new map): what the notification told is on it now, or it asks again */
  sw_updates_mark_seen (sw_updates_get_default ());
}

/* Settings' System updates: the window, on Mine, with the System update's page over it */
static void
on_show_system_update (GSimpleAction *action, GVariant *parameter, gpointer data)
{
  GApplication *app = data;
  GtkWindow *window;

  on_activate (app, NULL);
  window = gtk_application_get_active_window (GTK_APPLICATION (app));
  if (!window)
    return;
  sw_window_show_tab (GTK_WIDGET (window), SW_TAB_MINE);
  sw_window_push (GTK_WIDGET (window), sw_system_page_new ());
}

/* another app's way in: the window, with an app's page ("show-app") or a search's results ("search") over it */
static GtkWidget *
shown_window (GApplication *app)
{
  on_activate (app, NULL);
  return GTK_WIDGET (gtk_application_get_active_window (GTK_APPLICATION (app)));
}

typedef struct {
  GtkWidget *window;            /* weak */
  char *id, *instead;
} Lookup;

static void
on_looked_up (SwApiResult *result, const SwApiError *error, gpointer data)
{
  Lookup *lookup = data;

  /* no app of that id in the store (its listing not live yet): the search instead of a page saying it has gone; any
   * other error is the page's to show, with its retry */
  if (lookup->window && error && error->status == 404)
    sw_window_push (lookup->window, sw_search_results_new (lookup->instead, NULL));
  else if (lookup->window)
    sw_window_open_app (lookup->window, lookup->id, NULL);
  g_clear_weak_pointer (&lookup->window);
  g_free (lookup->id);
  g_free (lookup->instead);
  g_free (lookup);
}

static void
on_show_app (GSimpleAction *action, GVariant *parameter, gpointer data)
{
  GtkWidget *window = shown_window (data);
  g_autofree char *escaped = NULL, *path = NULL;
  const char *id, *instead;
  Lookup *lookup;

  g_variant_get (parameter, "(&s&s)", &id, &instead);
  if (!window || !*id || strlen (id) > 200 || strlen (instead) > 200)
    return;
  if (!*instead)
    {
      sw_window_open_app (window, id, NULL);
      return;
    }
  /* the store asked first (the page then has it from the cache) */
  lookup = g_new0 (Lookup, 1);
  g_set_weak_pointer (&lookup->window, window);
  lookup->id = g_strdup (id);
  lookup->instead = g_strdup (instead);
  escaped = sw_api_escape (id);
  path = g_strdup_printf ("/apps/%s", escaped);
  sw_api_get (sw_api_get_default (), path, SW_API_CACHED, NULL, on_looked_up, lookup);
}

static void
on_search (GSimpleAction *action, GVariant *parameter, gpointer data)
{
  GtkWidget *window = shown_window (data);
  const char *what = g_variant_get_string (parameter, NULL);

  if (window && *what && strlen (what) <= 200)
    sw_window_push (window, sw_search_results_new (what, NULL));
}

int
main (int argc, char **argv)
{
  g_autoptr (GtkApplication) app = NULL;
  g_autoptr (GSimpleAction) show_updates = NULL, show_system = NULL, show_app = NULL, search = NULL;
  int status;

  setlocale (LC_ALL, "");
  bindtextdomain (GETTEXT_PACKAGE, LOCALEDIR);
  bind_textdomain_codeset (GETTEXT_PACKAGE, "UTF-8");
  textdomain (GETTEXT_PACKAGE);
  /* the check without a window: no display, no GTK */
  for (int i = 1; i < argc; i++)
    if (!strcmp (argv[i], "--check-updates"))
      return sw_check_run ();
  app = gtk_application_new (SW_APP_ID, G_APPLICATION_DEFAULT_FLAGS);
  g_signal_connect (app, "startup", G_CALLBACK (on_startup), NULL);
  g_signal_connect (app, "activate", G_CALLBACK (on_activate), NULL);
  show_updates = g_simple_action_new (SW_CHECK_ACTION, NULL);
  g_signal_connect (show_updates, "activate", G_CALLBACK (on_show_updates), app);
  g_action_map_add_action (G_ACTION_MAP (app), G_ACTION (show_updates));
  show_system = g_simple_action_new ("show-system-update", NULL);
  g_signal_connect (show_system, "activate", G_CALLBACK (on_show_system_update), app);
  g_action_map_add_action (G_ACTION_MAP (app), G_ACTION (show_system));
  show_app = g_simple_action_new ("show-app", G_VARIANT_TYPE ("(ss)"));
  g_signal_connect (show_app, "activate", G_CALLBACK (on_show_app), app);
  g_action_map_add_action (G_ACTION_MAP (app), G_ACTION (show_app));
  search = g_simple_action_new ("search", G_VARIANT_TYPE_STRING);
  g_signal_connect (search, "activate", G_CALLBACK (on_search), app);
  g_action_map_add_action (G_ACTION_MAP (app), G_ACTION (search));
  status = g_application_run (G_APPLICATION (app), argc, argv);
  g_clear_object (&settings);
  return status;
}
