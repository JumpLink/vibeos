/* dictate-agent-page: see dictate-agent-page.h. */
#include "dictate-agent-page.h"

#include <glib/gi18n.h>
#include <spongy-gtk.h>

#define AGENT         "dev-agent"

typedef struct {
  GtkWidget *window, *page, *holder;
  VibeosPageStack *pages;
  GSettings *settings;
  DictateAgentShowCard show_card;
  gpointer data;
  GVariant *agents;             /* devd's profiles (aa{sv}), once it has said */
  gboolean agents_failed;
  GCancellable *cancellable;
} Page;

static void show (Page *p);

static void
tell (Page *p, const char *title, const char *message)
{
  VibeosDialog *dialog = vibeos_dialog_new (title);

  vibeos_dialog_set_message (dialog, message);
  vibeos_dialog_add_button (dialog, _("OK"), VIBEOS_RESPONSE_OK);
  vibeos_dialog_present (dialog, p->window);
}

/* ---------------- the rows ---------------- */

static GtkWidget *
add_row (GtkWidget *cards, const char *title, const char *summary, const char *value)
{
  GtkWidget *row = vibeos_list_row_new (title, summary);

  vibeos_list_row_set_value (VIBEOS_LIST_ROW (row), value);
  vibeos_card_list_append (VIBEOS_CARD_LIST (cards), row);
  return row;
}

static void
add_note (GtkWidget *cards, const char *title, const char *summary)
{
  vibeos_list_row_set_activatable (VIBEOS_LIST_ROW (add_row (cards, title, summary, NULL)), FALSE);
}

/* ---------------- the coding agents ---------------- */

static gboolean
flag (GVariant *profile, const char *name, gboolean otherwise)
{
  gboolean value = otherwise;

  g_variant_lookup (profile, name, "b", &value);
  return value;
}

static void
on_agent_row (VibeosListRow *row, Page *p)
{
  GVariant *profile = g_object_get_data (G_OBJECT (row), "dictate-profile");
  g_autoptr (GError) error = NULL;
  g_autoptr (DictateAction) action = NULL;
  const char *id = "", *name = "";

  g_variant_lookup (profile, "id", "&s", &id);
  g_variant_lookup (profile, "name", "&s", &name);
  g_settings_set_string (p->settings, AGENT, id);
  if (flag (profile, "installed", FALSE)
      && (flag (profile, "signed-in", TRUE) || !flag (profile, "can-sign-in", FALSE)))
    return;
  action = dictate_dev_agent_card (profile, &error);
  if (!action)
    {
      g_message ("models: %s: %s", id, error->message);
      tell (p, name, _("It cannot be set up from here."));
      return;
    }
  /* (this page goes as the card comes: nothing of it is used after) */
  p->show_card (action, p->data);
}

static void
agent_rows (Page *p, GtkWidget *cards)
{
  g_autofree char *chosen = g_settings_get_string (p->settings, AGENT);

  vibeos_card_list_add_group (VIBEOS_CARD_LIST (cards), _("Who writes your apps"));
  if (p->agents_failed)
    add_note (cards, _("The developer tools did not answer"), _("Go back and open this page again"));
  else if (!p->agents)
    add_note (cards, _("Asking the developer tools…"), NULL);
  else
    for (gsize i = 0; i < g_variant_n_children (p->agents); i++)
      {
        g_autoptr (GVariant) profile = g_variant_get_child_value (p->agents, i);
        const char *id = "", *name = "", *provider = "", *state;
        gboolean installed = flag (profile, "installed", FALSE);
        gboolean ready = installed && (flag (profile, "signed-in", TRUE) || !flag (profile, "can-sign-in", FALSE));
        g_autofree char *summary = NULL;
        GtkWidget *row;

        g_variant_lookup (profile, "id", "&s", &id);
        g_variant_lookup (profile, "name", "&s", &name);
        g_variant_lookup (profile, "provider", "&s", &provider);
        state = ready ? _("Ready") : installed ? _("Tap to sign in") : _("Tap to install");
        summary = *provider ? g_strdup_printf ("%s · %s", provider, state) : g_strdup (state);
        row = add_row (cards, name, summary,
                       !g_strcmp0 (chosen, id) ? C_("the coding agent Vibe uses", "In use") : NULL);
        g_object_set_data_full (G_OBJECT (row), "dictate-profile", g_variant_ref (profile),
                                (GDestroyNotify) g_variant_unref);
        g_signal_connect (row, "clicked", G_CALLBACK (on_agent_row), p);
      }
}

static void
on_agents (GObject *source, GAsyncResult *result, gpointer data)
{
  g_autoptr (GError) error = NULL;
  g_autoptr (GVariant) reply = g_dbus_connection_call_finish (G_DBUS_CONNECTION (source), result, &error);
  Page *p = data;

  if (g_error_matches (error, G_IO_ERROR, G_IO_ERROR_CANCELLED))
    return;
  p->agents_failed = reply == NULL;
  g_clear_pointer (&p->agents, g_variant_unref);
  if (reply)
    p->agents = g_variant_get_child_value (reply, 0);
  else
    g_message ("models: the coding agents: %s", error->message);
  show (p);
}

static void
fetch_agents (Page *p)
{
  g_autoptr (GDBusConnection) bus = NULL;

  if (!(bus = g_bus_get_sync (G_BUS_TYPE_SESSION, NULL, NULL)))
    {
      p->agents_failed = TRUE;
      show (p);
      return;
    }
  g_dbus_connection_call (bus, "vibeos.Devd", "/vibeos/Devd", "vibeos.Devd1.Sessions", "ListProfiles", NULL,
                          G_VARIANT_TYPE ("(aa{sv})"), G_DBUS_CALL_FLAGS_NONE, 8000, p->cancellable, on_agents, p);
}

/* ---------------- the page ---------------- */

static void
show (Page *p)
{
  GtkWidget *cards = vibeos_card_list_new (), *old;

  agent_rows (p, cards);
  vibeos_card_list_set_margins (VIBEOS_CARD_LIST (cards), 8, 24);
  while ((old = gtk_widget_get_first_child (p->holder)))
    gtk_box_remove (GTK_BOX (p->holder), old);
  gtk_box_append (GTK_BOX (p->holder), cards);
}

static void
on_setting (GSettings *settings, const char *key, Page *p)
{
  if (!g_strcmp0 (key, AGENT))
    show (p);
}

static void
on_back (VibeosTopBar *bar, Page *p)
{
  vibeos_page_stack_pop (p->pages);
}

static void
page_free (gpointer data)
{
  Page *p = data;

  g_signal_handlers_disconnect_by_data (p->settings, p);
  g_cancellable_cancel (p->cancellable);
  g_clear_object (&p->cancellable);
  g_clear_pointer (&p->agents, g_variant_unref);
  g_object_unref (p->settings);
  g_free (p);
}

GtkWidget *
dictate_agent_page_new (GtkWidget *window, VibeosPageStack *pages, GSettings *settings, DictateAgentShowCard show_card,
                        gpointer data)
{
  Page *p = g_new0 (Page, 1);
  GtkWidget *bar = vibeos_top_bar_new (_("Coding agent")), *scroll = spongy_scroll_view_new ();

  p->window = window;
  p->pages = pages;
  p->settings = g_object_ref (settings);
  p->show_card = show_card;
  p->data = data;
  p->cancellable = g_cancellable_new ();
  p->page = gtk_box_new (GTK_ORIENTATION_VERTICAL, 0);
  p->holder = gtk_box_new (GTK_ORIENTATION_VERTICAL, 0);
  gtk_widget_add_css_class (p->page, "dictate-settings");
  vibeos_top_bar_set_compact (VIBEOS_TOP_BAR (bar), TRUE);
  vibeos_top_bar_set_back (VIBEOS_TOP_BAR (bar), TRUE);
  g_signal_connect (bar, "back", G_CALLBACK (on_back), p);
  gtk_box_append (GTK_BOX (p->page), bar);
  spongy_scroll_view_set_child (SPONGY_SCROLL_VIEW (scroll), vibeos_clamp_new (p->holder, VIBEOS_CLAMP_SETTINGS));
  gtk_widget_set_vexpand (scroll, TRUE);
  gtk_box_append (GTK_BOX (p->page), scroll);
  g_signal_connect (settings, "changed", G_CALLBACK (on_setting), p);
  g_object_set_data_full (G_OBJECT (p->page), "dictate-agent", p, page_free);
  show (p);
  fetch_agents (p);
  return p->page;
}
