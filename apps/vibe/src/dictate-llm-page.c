/* dictate-llm-page: see dictate-llm-page.h. */
#include "dictate-llm-page.h"
#include "dictate-access.h"
#include "dictate-provider.h"
#include "dictate-remote.h"

#include <glib/gi18n.h>
#include <spongy-gtk.h>
#include <string.h>

#define PROVIDER      "chat-provider"
#define AGENT         "dev-agent"
#define REMOVE_KEY    200
#define FIRST_CHOICE  100

typedef struct {
  GtkWidget *window, *page, *holder;
  VibeosPageStack *pages;
  GSettings *settings;
  DictateLlmShowCard show_card;
  gpointer data;
  GVariant *agents;             /* devd's profiles (aa{sv}), once it has said */
  gboolean agents_failed;
  gboolean asking;              /* an account's models are being asked for */
  GCancellable *cancellable;
} Page;

static void show (Page *p);

char *
dictate_llm_summary (GSettings *settings)
{
  g_autofree char *chosen = g_settings_get_string (settings, PROVIDER);
  const DictateProvider *provider = dictate_provider_by_id (chosen);

  if (!provider)
    return g_strdup (_("Vibe chats with VibeOS"));
  /* TRANSLATORS: %s is a model's maker: Claude, OpenAI */
  return g_strdup_printf (_("Vibe chats with %s, on your account"), provider->name);
}

/* the page, if it is still there: a dialog's answer comes to the window */
static Page *
page_of (GtkWidget *window)
{
  GtkWidget *page = g_object_get_data (G_OBJECT (window), "dictate-llm-page");

  return page ? g_object_get_data (G_OBJECT (page), "dictate-llm") : NULL;
}

static void
tell (Page *p, const char *title, const char *message)
{
  VibeosDialog *dialog = vibeos_dialog_new (title);

  vibeos_dialog_set_message (dialog, message);
  vibeos_dialog_add_button (dialog, _("OK"), VIBEOS_RESPONSE_OK);
  vibeos_dialog_present (dialog, p->window);
}

/* ---------------- the account's models ---------------- */

static void
on_model_row (VibeosPressable *row, VibeosDialog *dialog)
{
  vibeos_dialog_respond (dialog, FIRST_CHOICE + GPOINTER_TO_INT (g_object_get_data (G_OBJECT (row), "dictate-index")));
}

static void
on_model_chosen (VibeosDialog *dialog, int response, GtkWidget *window)
{
  const DictateProvider *provider = g_object_get_data (G_OBJECT (dialog), "dictate-provider");
  GStrv models = g_object_get_data (G_OBJECT (dialog), "dictate-models");
  g_autoptr (GError) error = NULL;
  Page *p = page_of (window);

  if (!p || response < FIRST_CHOICE || response - FIRST_CHOICE >= (int) g_strv_length (models))
    return;
  if (!dictate_provider_set_model (provider, models[response - FIRST_CHOICE], &error))
    {
      g_warning ("models: %s", error->message);
      return;
    }
  g_settings_set_string (p->settings, PROVIDER, provider->id);
  show (p);
}

static void
choose_model (Page *p, const DictateProvider *provider, GStrv models)
{
  g_autofree char *current = dictate_provider_model (provider);
  VibeosDialog *dialog = vibeos_dialog_new (_("Model"));
  GtkWidget *list = gtk_box_new (GTK_ORIENTATION_VERTICAL, 0);
  GtkWidget *scroll = gtk_scrolled_window_new ();

  for (guint i = 0; models[i]; i++)
    {
      GtkWidget *box = gtk_box_new (GTK_ORIENTATION_HORIZONTAL, 0);
      gboolean used = !g_strcmp0 (models[i], current);
      GtkWidget *mark = gtk_image_new_from_icon_name (used ? "dictate-radio-on-symbolic" : "dictate-radio-off-symbolic");
      GtkWidget *text = gtk_label_new (models[i]);
      GtkWidget *row;

      gtk_image_set_pixel_size (GTK_IMAGE (mark), 24);
      gtk_widget_add_css_class (mark, "dictate-radio");
      if (used)
        gtk_widget_add_css_class (mark, "dictate-radio-checked");
      gtk_box_append (GTK_BOX (box), mark);
      gtk_label_set_xalign (GTK_LABEL (text), 0);
      gtk_label_set_wrap (GTK_LABEL (text), TRUE);
      gtk_label_set_wrap_mode (GTK_LABEL (text), PANGO_WRAP_WORD_CHAR);
      gtk_widget_set_hexpand (text, TRUE);
      gtk_box_append (GTK_BOX (box), text);
      row = vibeos_pressable_new (box);
      gtk_widget_add_css_class (row, "dictate-dialog-item");
      vibeos_pressable_set_ripple (VIBEOS_PRESSABLE (row), VIBEOS_RIPPLE_BOUNDED, 0);
      g_object_set_data (G_OBJECT (row), "dictate-index", GINT_TO_POINTER (i));
      g_signal_connect (row, "clicked", G_CALLBACK (on_model_row), dialog);
      gtk_box_append (GTK_BOX (list), row);
    }
  gtk_widget_add_css_class (list, "dictate-dialog-list");
  gtk_scrolled_window_set_policy (GTK_SCROLLED_WINDOW (scroll), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC);
  gtk_scrolled_window_set_propagate_natural_height (GTK_SCROLLED_WINDOW (scroll), TRUE);
  gtk_scrolled_window_set_max_content_height (GTK_SCROLLED_WINDOW (scroll), 360);
  gtk_scrolled_window_set_child (GTK_SCROLLED_WINDOW (scroll), list);
  vibeos_dialog_set_content (dialog, scroll);
  vibeos_dialog_add_button (dialog, _("Cancel"), VIBEOS_RESPONSE_CANCEL);
  g_object_set_data (G_OBJECT (dialog), "dictate-provider", (gpointer) provider);
  g_object_set_data_full (G_OBJECT (dialog), "dictate-models", g_strdupv (models), (GDestroyNotify) g_strfreev);
  g_signal_connect (dialog, "response", G_CALLBACK (on_model_chosen), p->window);
  vibeos_dialog_present (dialog, p->window);
}

typedef struct {
  const DictateProvider *provider;
  gboolean new_key;             /* just typed in: a refused one is not kept, and an accepted one is used */
} Asked;

static void
ask_models_thread (GTask *task, gpointer source, gpointer data, GCancellable *cancellable)
{
  Asked *asked = data;
  GError *error = NULL;
  GStrv models = dictate_remote_list_models (asked->provider, cancellable, &error);

  if (models)
    g_task_return_pointer (task, models, (GDestroyNotify) g_strfreev);
  else
    g_task_return_error (task, error);
}

static void
on_models (GObject *source, GAsyncResult *result, gpointer data)
{
  Asked *asked = g_task_get_task_data (G_TASK (result));
  g_autoptr (GError) error = NULL;
  g_auto (GStrv) models = g_task_propagate_pointer (G_TASK (result), &error);
  g_autofree char *model = NULL;
  Page *p = data;

  /* the page has gone */
  if (g_cancellable_is_cancelled (g_task_get_cancellable (G_TASK (result))))
    return;
  p->asking = FALSE;
  if (!models)
    {
      /* (an error that is the user's to put right says what: dictate-brain.h) */
      if (asked->new_key && g_error_matches (error, DICTATE_BRAIN_ERROR, DICTATE_BRAIN_ERROR_USER))
        dictate_provider_set_key (asked->provider, NULL, NULL);
      tell (p, asked->provider->name, error->message);
      show (p);
      return;
    }
  model = dictate_provider_model (asked->provider);
  if (asked->new_key && model)
    g_settings_set_string (p->settings, PROVIDER, asked->provider->id);
  else
    choose_model (p, asked->provider, models);
  show (p);
}

static void
ask_models (Page *p, const DictateProvider *provider, gboolean new_key)
{
  g_autoptr (GTask) task = NULL;
  Asked *asked;

  if (p->asking)
    return;
  p->asking = TRUE;
  asked = g_new0 (Asked, 1);
  asked->provider = provider;
  asked->new_key = new_key;
  task = g_task_new (NULL, p->cancellable, on_models, p);
  g_task_set_task_data (task, asked, g_free);
  g_task_run_in_thread (task, ask_models_thread);
  show (p);
}

/* ---------------- the key ---------------- */

static void
on_key_response (VibeosDialog *dialog, int response, GtkWidget *window)
{
  const DictateProvider *provider = g_object_get_data (G_OBJECT (dialog), "dictate-provider");
  GtkEditable *entry = g_object_get_data (G_OBJECT (dialog), "dictate-entry");
  g_autoptr (GError) error = NULL;
  g_autofree char *key = g_strstrip (g_strdup (gtk_editable_get_text (entry)));
  g_autofree char *chosen = NULL;
  Page *p = page_of (window);

  if (!p)
    return;
  if (response == REMOVE_KEY)
    {
      dictate_provider_set_key (provider, NULL, NULL);
      chosen = g_settings_get_string (p->settings, PROVIDER);
      if (!g_strcmp0 (chosen, provider->id))
        g_settings_reset (p->settings, PROVIDER);
      show (p);
      return;
    }
  if (response != VIBEOS_RESPONSE_OK || !*key)
    return;
  if (!dictate_provider_set_key (provider, key, &error))
    {
      tell (p, provider->name, error->message);
      return;
    }
  memset (key, 0, strlen (key));
  gtk_editable_set_text (entry, "");
  ask_models (p, provider, TRUE);
}

/* the user's API key, and before it is given, what giving it means */
static void
key_dialog (Page *p, const DictateProvider *provider)
{
  /* TRANSLATORS: a dialog's title; %s is a model's maker: Claude, OpenAI */
  g_autofree char *title = g_strdup_printf (_("Your %s key"), provider->name);
  /* TRANSLATORS: the first %s is a company: Anthropic; the second a website: platform.claude.com */
  g_autofree char *message = g_strdup_printf (_("What you ask Vibe, and what Vibe reads on the phone to answer, will "
                                                "go to %s under your own account, which pays for it. Their terms "
                                                "apply.\n\nGet a key at %s."), provider->company, provider->keys_at);
  g_autofree char *had = dictate_provider_key (provider);
  VibeosDialog *dialog = vibeos_dialog_new (title);
  GtkWidget *entry = gtk_entry_new ();

  vibeos_dialog_set_message (dialog, message);
  gtk_entry_set_visibility (GTK_ENTRY (entry), FALSE);
  gtk_entry_set_input_purpose (GTK_ENTRY (entry), GTK_INPUT_PURPOSE_PASSWORD);
  gtk_entry_set_input_hints (GTK_ENTRY (entry), GTK_INPUT_HINT_NO_SPELLCHECK | GTK_INPUT_HINT_NO_EMOJI
                                                | GTK_INPUT_HINT_PRIVATE);
  gtk_entry_set_placeholder_text (GTK_ENTRY (entry), _("Paste the API key"));
  gtk_widget_add_css_class (entry, "vibeos-entry");
  gtk_accessible_update_property (GTK_ACCESSIBLE (entry), GTK_ACCESSIBLE_PROPERTY_LABEL, title, -1);
  vibeos_dialog_set_content (dialog, entry);
  if (had)
    vibeos_dialog_add_button (dialog, _("Remove"), REMOVE_KEY);
  vibeos_dialog_add_button (dialog, _("Cancel"), VIBEOS_RESPONSE_CANCEL);
  vibeos_dialog_add_button (dialog, _("Save"), VIBEOS_RESPONSE_OK);
  g_object_set_data (G_OBJECT (dialog), "dictate-provider", (gpointer) provider);
  g_object_set_data_full (G_OBJECT (dialog), "dictate-entry", g_object_ref (entry), g_object_unref);
  g_signal_connect (dialog, "response", G_CALLBACK (on_key_response), p->window);
  vibeos_dialog_present (dialog, p->window);
}

/* ---------------- the rows ---------------- */

static void
on_chat_row (VibeosListRow *row, Page *p)
{
  const DictateProvider *provider = g_object_get_data (G_OBJECT (row), "dictate-provider");
  g_autofree char *key = NULL;

  if (!provider)
    {
      g_settings_reset (p->settings, PROVIDER);
      return;
    }
  key = dictate_provider_key (provider);
  if (!key)
    key_dialog (p, provider);
  else if (!dictate_provider_ready (provider))
    ask_models (p, provider, FALSE);
  else
    g_settings_set_string (p->settings, PROVIDER, provider->id);
}

static void
on_key_row (VibeosListRow *row, Page *p)
{
  key_dialog (p, g_object_get_data (G_OBJECT (row), "dictate-provider"));
}

static void
on_models_row (VibeosListRow *row, Page *p)
{
  ask_models (p, g_object_get_data (G_OBJECT (row), "dictate-provider"), FALSE);
}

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

static void
chat_rows (Page *p, GtkWidget *cards)
{
  g_autofree char *chosen = g_settings_get_string (p->settings, PROVIDER);
  const DictateProvider *current = dictate_provider_by_id (chosen);
  guint n;
  const DictateProvider *providers = dictate_providers (&n);
  const char *in_use = C_("the model Vibe chats with", "In use");
  GtkWidget *row;

  vibeos_card_list_add_group (VIBEOS_CARD_LIST (cards), _("Vibe chats with"));
  row = add_row (cards, "VibeOS", _("VibeOS's own server, no account needed"), current ? NULL : in_use);
  g_signal_connect (row, "clicked", G_CALLBACK (on_chat_row), p);
  for (guint i = 0; i < n; i++)
    {
      g_autofree char *key = dictate_provider_key (&providers[i]);
      /* TRANSLATORS: %s is a company: Anthropic */
      g_autofree char *summary = key ? g_strdup (_("Your key is saved"))
                                     : g_strdup_printf (_("Your own %s API key"), providers[i].company);

      row = add_row (cards, providers[i].name, summary, current == &providers[i] ? in_use : NULL);
      g_object_set_data (G_OBJECT (row), "dictate-provider", (gpointer) &providers[i]);
      g_signal_connect (row, "clicked", G_CALLBACK (on_chat_row), p);
    }
  if (p->asking)
    add_note (cards, _("Checking the account…"), NULL);
  if (current)
    {
      g_autofree char *model = dictate_provider_model (current);
      /* TRANSLATORS: a heading; %s is a model's maker: Claude, OpenAI */
      g_autofree char *heading = g_strdup_printf (_("Your %s account"), current->name);

      vibeos_card_list_add_group (VIBEOS_CARD_LIST (cards), heading);
      row = add_row (cards, _("Model"), model ? model : _("None chosen"), NULL);
      g_object_set_data (G_OBJECT (row), "dictate-provider", (gpointer) current);
      g_signal_connect (row, "clicked", G_CALLBACK (on_models_row), p);
      row = add_row (cards, _("API key"), _("Change or remove it"), NULL);
      g_object_set_data (G_OBJECT (row), "dictate-provider", (gpointer) current);
      g_signal_connect (row, "clicked", G_CALLBACK (on_key_row), p);
    }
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

  vibeos_card_list_add_group (VIBEOS_CARD_LIST (cards), _("Coding agent for your apps"));
  if (!dictate_dev_tools_installed ())
    add_note (cards, _("Needs the Vibe developer tools"), _("Get them in Software, then turn on Vibe Dev mode"));
  else if (!dictate_dev_mode_on (p->settings))
    add_note (cards, _("Vibe Dev mode is off"), _("Turn it on in Settings to choose who writes your apps"));
  else if (p->agents_failed)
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

  if (!dictate_dev_mode_on (p->settings) || !(bus = g_bus_get_sync (G_BUS_TYPE_SESSION, NULL, NULL)))
    return;
  g_dbus_connection_call (bus, "vibeos.Devd", "/vibeos/Devd", "vibeos.Devd1.Sessions", "ListProfiles", NULL,
                          G_VARIANT_TYPE ("(aa{sv})"), G_DBUS_CALL_FLAGS_NONE, 8000, p->cancellable, on_agents, p);
}

/* ---------------- the page ---------------- */

static void
show (Page *p)
{
  GtkWidget *cards = vibeos_card_list_new (), *old;

  chat_rows (p, cards);
  agent_rows (p, cards);
  vibeos_card_list_set_margins (VIBEOS_CARD_LIST (cards), 8, 24);
  while ((old = gtk_widget_get_first_child (p->holder)))
    gtk_box_remove (GTK_BOX (p->holder), old);
  gtk_box_append (GTK_BOX (p->holder), cards);
}

static void
on_setting (GSettings *settings, const char *key, Page *p)
{
  if (!g_strcmp0 (key, PROVIDER) || !g_strcmp0 (key, AGENT))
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

  if (g_object_get_data (G_OBJECT (p->window), "dictate-llm-page") == p->page)
    g_object_set_data (G_OBJECT (p->window), "dictate-llm-page", NULL);
  g_signal_handlers_disconnect_by_data (p->settings, p);
  g_cancellable_cancel (p->cancellable);
  g_clear_object (&p->cancellable);
  g_clear_pointer (&p->agents, g_variant_unref);
  g_object_unref (p->settings);
  g_free (p);
}

GtkWidget *
dictate_llm_page_new (GtkWidget *window, VibeosPageStack *pages, GSettings *settings, DictateLlmShowCard show_card,
                      gpointer data)
{
  Page *p = g_new0 (Page, 1);
  GtkWidget *bar = vibeos_top_bar_new (_("Models")), *scroll = spongy_scroll_view_new ();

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
  g_object_set_data_full (G_OBJECT (p->page), "dictate-llm", p, page_free);
  g_object_set_data (G_OBJECT (window), "dictate-llm-page", p->page);
  show (p);
  fetch_agents (p);
  return p->page;
}
