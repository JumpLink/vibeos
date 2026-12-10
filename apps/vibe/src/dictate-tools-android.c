/* dictate-tools-android: the tools that use an Android app (dictate-android.h). Each that changes something answers
 * with the screen that came of it, so the model sees where it is without asking. */
#include "dictate-android.h"

#include <gio/gdesktopappinfo.h>
#include <gio/gunixsocketaddress.h>
#include <glib/gi18n.h>
#include <string.h>

#define HELPER_SOCKET "/run/vibeos-android-apps/helper.sock"
#define HELPER_TIMEOUT_S 40
#define ANSWER_MAX    (4 * 1024 * 1024)
#define OPEN_WAIT_S   40        /* Android starting, and the app in it */
#define SETTLE_MS     900       /* after a touch, for the app to draw what comes of it */
#define TEXT_MAX      1000      /* characters typed at once */
#define TYPED_KEPT    3         /* what was typed, shown on the card: the last ones */

/* the screen the model last read, which its numbers are about, and what was typed since the app was opened */
static GMutex lock;
static DictateAndroidScreen *last;
static char *typed_package;
static GPtrArray *typed;        /* oldest first: a number or a name looked for, then the message */

/* with `lock` held */
static void
forget_typed (void)
{
  g_clear_pointer (&typed_package, g_free);
  g_clear_pointer (&typed, g_ptr_array_unref);
}

static const char *
helper_path (void)
{
  const char *path = g_getenv ("DICTATE_ANDROID_HELPER");

  return path && *path ? path : HELPER_SOCKET;
}

gboolean
dictate_android_installed (void)
{
  return g_file_test (helper_path (), G_FILE_TEST_EXISTS);
}

/* one request of vibeos-android-helper: what follows its "ok" */
static char *
ask (const char *request, GCancellable *cancellable, GError **error)
{
  g_autoptr (GSocketClient) client = g_socket_client_new ();
  g_autoptr (GSocketAddress) address = g_unix_socket_address_new (helper_path ());
  g_autoptr (GSocketConnection) connection = NULL;
  g_autoptr (GString) answer = g_string_new (NULL);
  g_autofree char *line = g_strconcat (request, "\n", NULL);
  char buffer[16384];
  GInputStream *in;

  g_socket_client_set_timeout (client, HELPER_TIMEOUT_S);
  connection = g_socket_client_connect (client, G_SOCKET_CONNECTABLE (address), cancellable, NULL);
  if (!connection
      || !g_output_stream_write_all (g_io_stream_get_output_stream (G_IO_STREAM (connection)), line, strlen (line),
                                     NULL, cancellable, NULL))
    {
      tool_error (error, "Android apps cannot be reached: they may not be set up on this phone.");
      return NULL;
    }
  in = g_io_stream_get_input_stream (G_IO_STREAM (connection));
  while (!strchr (answer->str, '\n') && answer->len < ANSWER_MAX)
    {
      gssize n = g_input_stream_read (in, buffer, sizeof buffer, cancellable, NULL);

      if (n <= 0)
        break;
      g_string_append_len (answer, buffer, n);
    }
  g_strchomp (answer->str);
  if (!strcmp (answer->str, "ok") || g_str_has_prefix (answer->str, "ok "))
    return g_strdup (answer->str[2] ? answer->str + 3 : "");
  if (!strcmp (answer->str, "error unknown request"))
    tool_error (error, "The phone's Android apps package is too old for this: the user can update it in Software.");
  else if (g_str_has_prefix (answer->str, "error "))
    tool_error (error, "Android: %s.", answer->str + 6);
  else
    tool_error (error, "Android did not answer.");
  return NULL;
}

static gboolean
tell (const char *request, GCancellable *cancellable, GError **error)
{
  g_autofree char *answer = ask (request, cancellable, error);

  return answer != NULL;
}

static DictateAndroidScreen *
read_screen (GCancellable *cancellable, GError **error)
{
  g_autofree char *encoded = ask ("ui-screen", cancellable, error);
  g_autofree guchar *bytes = NULL;
  g_autofree char *xml = NULL, *valid = NULL;
  DictateAndroidScreen *screen;
  gsize n = 0;

  if (!encoded)
    return NULL;
  bytes = g_base64_decode (encoded, &n);
  xml = g_strndup ((char *) bytes, n);
  valid = g_utf8_make_valid (xml, -1);
  screen = dictate_android_parse (valid, NULL);
  if (!screen)
    tool_error (error, "The screen cannot be read now.");
  return screen;
}

static gboolean
wait_ms (guint ms, GCancellable *cancellable)
{
  for (guint i = 0; i < ms / 50; i++)
    {
      if (g_cancellable_is_cancelled (cancellable))
        return FALSE;
      g_usleep (50 * 1000);
    }
  return TRUE;
}

/* ---------------- the apps ---------------- */

/* Waydroid writes each Android app's entry as waydroid.PACKAGE.desktop */
static char *
package_of (GAppInfo *info)
{
  const char *id = g_app_info_get_id (info);

  if (!id || !g_str_has_prefix (id, "waydroid.") || !g_str_has_suffix (id, ".desktop")
      || strlen (id) <= strlen ("waydroid..desktop"))
    return NULL;
  return g_strndup (id + strlen ("waydroid."), strlen (id) - strlen ("waydroid..desktop"));
}

static char *
app_name (const char *package)
{
  g_autofree char *id = g_strdup_printf ("waydroid.%s.desktop", package);
  g_autoptr (GDesktopAppInfo) info = g_desktop_app_info_new (id);

  return g_strdup (info ? g_app_info_get_display_name (G_APP_INFO (info)) : package);
}

/* the Android app called `name`: exactly, else with a name containing it; `names` gets every one's */
static GAppInfo *
find_android_app (const char *name, GString *names)
{
  GList *all = g_app_info_get_all ();
  g_autofree char *want = name ? g_utf8_casefold (name, -1) : NULL;
  GAppInfo *exact = NULL, *contains = NULL;

  for (GList *l = all; l; l = l->next)
    {
      GAppInfo *info = l->data;
      g_autofree char *package = package_of (info);
      g_autofree char *display = NULL;

      if (!package || !g_app_info_should_show (info))
        continue;
      g_string_append_printf (names, "%s%s", names->len ? ", " : "", g_app_info_get_display_name (info));
      if (!want)
        continue;
      display = g_utf8_casefold (g_app_info_get_display_name (info), -1);
      if (!exact && !strcmp (display, want))
        exact = info;
      else if (!contains && strstr (display, want))
        contains = info;
    }
  if (!exact)
    exact = contains;
  if (exact)
    g_object_ref (exact);
  g_list_free_full (all, g_object_unref);
  return exact;
}

/* ---------------- the results ---------------- */

/* the screen as the tool's result; it becomes the one the numbers are about (taken) */
static JsonNode *
result (DictateAndroidScreen *screen, const char *note)
{
  g_autoptr (JsonBuilder) b = json_builder_new ();
  g_autofree char *name = app_name (screen->package);
  g_autofree char *text = dictate_android_describe (screen);

  json_builder_begin_object (b);
  if (note)
    {
      json_builder_set_member_name (b, "note");
      json_builder_add_string_value (b, note);
    }
  json_builder_set_member_name (b, "app");
  json_builder_add_string_value (b, name);
  json_builder_set_member_name (b, "android_screen");
  json_builder_add_string_value (b, text);
  json_builder_end_object (b);
  g_mutex_lock (&lock);
  dictate_android_screen_free (last);
  last = screen;
  g_mutex_unlock (&lock);
  return json_builder_get_root (b);
}

static JsonNode *
screen_after (ToolRun *run, const char *note)
{
  DictateAndroidScreen *screen;

  wait_ms (SETTLE_MS, tool_run_cancellable (run));
  screen = read_screen (tool_run_cancellable (run), NULL);
  if (!screen)
    {
      /* what was asked has happened: an error would have the model do it again */
      g_autoptr (JsonBuilder) b = json_builder_new ();

      json_builder_begin_object (b);
      json_builder_set_member_name (b, "note");
      json_builder_add_string_value (b, "Done, but the screen is still changing and cannot be read yet: use "
                                        "android_screen now.");
      json_builder_end_object (b);
      return json_builder_get_root (b);
    }
  return result (screen, note);
}

/* the element numbered "element" in the last screen read, copied; `package` its app's */
static gboolean
wanted (JsonObject *args, DictateAndroidElement *out, char **package, GError **error)
{
  gint64 n = tool_arg_int (args, "element", 0);
  gboolean found = FALSE;

  g_mutex_lock (&lock);
  if (!last)
    tool_error (error, "No screen has been read yet: use android_open or android_screen first.");
  else if (n < 1 || n > last->elements->len)
    tool_error (error, "There is no element %" G_GINT64_FORMAT " on the screen.", n);
  else
    {
      const DictateAndroidElement *e = g_ptr_array_index (last->elements, n - 1);

      *out = *e;
      out->label = g_strdup (e->label);
      out->value = g_strdup (e->value);
      out->id = g_strdup (e->id);
      *package = g_strdup (last->package);
      found = TRUE;
    }
  g_mutex_unlock (&lock);
  return found;
}

static void
element_clear (DictateAndroidElement *e)
{
  g_free (e->label);
  g_free (e->value);
  g_free (e->id);
}
G_DEFINE_AUTO_CLEANUP_CLEAR_FUNC (DictateAndroidElement, element_clear)

static char *
tap_request (int x, int y)
{
  return g_strdup_printf ("ui-tap %d %d", x, y);
}

/* a tap's result: when it changed nothing the model is told, or it taps the same title for ever */
static JsonNode *
screen_after_tap (ToolRun *run)
{
  g_autofree char *before = NULL;
  g_autoptr (GString) fields = g_string_new (NULL);
  g_autofree char *note = NULL;
  JsonNode *node;
  JsonObject *object;

  g_mutex_lock (&lock);
  if (last)
    before = dictate_android_describe (last);
  g_mutex_unlock (&lock);
  node = screen_after (run, NULL);
  object = json_node_get_object (node);
  if (!before || g_strcmp0 (before, json_object_get_string_member_with_default (object, "android_screen", "")))
    return node;
  g_mutex_lock (&lock);
  for (guint i = 0; last && i < last->elements->len; i++)
    if (((const DictateAndroidElement *) g_ptr_array_index (last->elements, i))->kind == DICTATE_ANDROID_FIELD)
      g_string_append_printf (fields, "%s%u", fields->len ? ", " : "", i + 1);
  g_mutex_unlock (&lock);
  note = g_strdup_printf ("That tap changed nothing: do not tap it again. %s%s%s",
                          fields->len ? "To enter text, use android_type with the number of a text field (here: " : "",
                          fields->len ? fields->str : "Choose another button, scroll, or go back.",
                          fields->len ? ")." : "");
  json_object_set_string_member (object, "note", note);
  return node;
}

/* ---------------- the card ---------------- */

/* the user tapped the card: the button is looked for again, and tapped only where it still is. `spec`: its kind, id
 * and label, and where it was */
static gboolean
tap_confirmed (const char *package, const char *spec, GError **error)
{
  g_auto (GStrv) part = g_strsplit (spec, "\n", 5);
  g_autoptr (DictateAndroidScreen) screen = NULL;
  g_autofree char *id = g_strdup_printf ("waydroid.%s.desktop", package);
  g_autofree char *request = NULL;
  const DictateAndroidElement *found = NULL;
  int kind, x, y, best = G_MAXINT;

  g_return_val_if_fail (g_strv_length (part) == 5, FALSE);
  kind = (int) g_ascii_strtoll (part[0], NULL, 10);
  x = (int) g_ascii_strtoll (part[1], NULL, 10);
  y = (int) g_ascii_strtoll (part[2], NULL, 10);
  /* the app comes to the front, so the user sees what the tap does */
  tool_launch_app (id, NULL, NULL);
  wait_ms (SETTLE_MS, NULL);
  screen = read_screen (NULL, NULL);
  if (screen && !strcmp (screen->package, package))
    for (guint i = 0; i < screen->elements->len; i++)
      {
        const DictateAndroidElement *e = g_ptr_array_index (screen->elements, i);
        int away = ABS (e->x - x) + ABS (e->y - y);

        if ((int) e->kind == kind && !strcmp (e->id, part[3]) && !strcmp (e->label, part[4]) && away < best)
          found = e, best = away;
      }
  if (!found)
    {
      g_set_error_literal (error, G_IO_ERROR, G_IO_ERROR_FAILED, _("The screen has changed, so nothing was tapped"));
      return FALSE;
    }
  request = tap_request (found->x, found->y);
  if (!tell (request, NULL, NULL))
    {
      g_set_error_literal (error, G_IO_ERROR, G_IO_ERROR_FAILED, _("Android did not take the tap"));
      return FALSE;
    }
  g_mutex_lock (&lock);
  forget_typed ();
  g_mutex_unlock (&lock);
  return TRUE;
}

/* a label of every app's top bar, which says nothing about what the card is about */
static gboolean
plain_control (const char *label)
{
  static const char *const controls[] = { "Navigate up", "Back", "More options", "Close", "Search", "Menu", NULL };

  return g_strv_contains (controls, label);
}

static JsonNode *
propose_tap (const DictateAndroidElement *e, const char *package, ToolRun *run)
{
  g_autofree char *name = app_name (package);
  const char *label = *e->label ? e->label : _("the button without a name");
  g_autofree char *title = g_strdup_printf (_("Tap “%s” in %s?"), label, name);
  g_autofree char *about = g_strdup_printf ("tapping \"%s\" in %s", label, name);
  g_autofree char *spec = g_strdup_printf ("%d\n%d\n%d\n%s\n%s", (int) e->kind, e->x, e->y, e->id, e->label);
  g_autoptr (GString) shows = g_string_new (NULL);
  g_autoptr (GString) wrote = g_string_new (NULL);
  g_autoptr (JsonBuilder) b = json_builder_new ();
  g_autoptr (DictateAction) action = NULL;
  const char *lines[3] = { NULL };
  guint n = 0, texts = 0;

  g_mutex_lock (&lock);
  /* what Vibe typed to get here, which is what goes out: whom it looked for, what it wrote */
  if (typed && !g_strcmp0 (typed_package, package))
    for (guint i = 0; i < typed->len; i++)
      g_string_append_printf (wrote, "%s“%s”", i ? "\n" : "", (const char *) g_ptr_array_index (typed, i));
  /* what is at the top of the screen says where this is: the chat's name, the price of the ride */
  for (guint i = 0; last && i < last->elements->len && texts < 3; i++)
    {
      const DictateAndroidElement *t = g_ptr_array_index (last->elements, i);

      /* not the top bar's own buttons: Back, the menu, a call */
      if (t->y < last->height / 5 && *t->label && t->kind != DICTATE_ANDROID_FIELD
          && g_utf8_strlen (t->label, -1) <= 60 && !plain_control (t->label)
          && !dictate_android_needs_tap (t, FALSE))
        g_string_append_printf (shows, "%s%s", texts++ ? " · " : "", t->label);
    }
  g_mutex_unlock (&lock);
  if (wrote->len)
    lines[n++] = wrote->str;
  if (shows->len)
    lines[n++] = shows->str;
  if (!n)
    lines[n++] = name;
  action = dictate_action_new ("tap a button in an Android app", title, lines, _("Tap it"), _("Tapped"), about,
                               tap_confirmed, package, spec);
  dictate_action_set_log (action, "android_tap", "whatever the app sends when its button is tapped");
  dictate_action_set_tap_only (action);
  tool_run_propose (run, action);
  /* the app is in front of Vibe: the card has to be seen */
  if (!tool_run_dry (run))
    tool_launch_app ("vibeos.Agent.desktop", run, NULL);

  json_builder_begin_object (b);
  json_builder_set_member_name (b, "not_tapped_yet");
  json_builder_add_string_value (b, "A card on the screen asks the user to confirm this tap. Nothing has happened "
                                    "yet: say in a few words what it will do and that they have to tap the card. Do "
                                    "not use any other android tool now.");
  json_builder_end_object (b);
  return json_builder_get_root (b);
}

/* ---------------- the tools ---------------- */

/* the links an app may be opened at: a map search, a place, a WhatsApp chat with its text written. No other: a link
 * is also a way to send what was read off a screen to whoever wrote on it */
static gboolean
link_allowed (const char *link)
{
  static const char *const starts[] = {
    "geo:", "google.navigation:", "https://wa.me/", "https://maps.google.com/", "https://www.google.com/maps/",
  };

  if (strlen (link) > 600 || strpbrk (link, " \n\r\t\"'\\"))
    return FALSE;
  for (guint i = 0; i < G_N_ELEMENTS (starts); i++)
    if (g_str_has_prefix (link, starts[i]))
      return TRUE;
  return FALSE;
}

JsonNode *
tool_android_open (JsonObject *args, ToolRun *run, GError **error)
{
  const char *name = tool_arg_string (args, "app");
  const char *link = tool_arg_string (args, "link");
  GCancellable *cancellable = tool_run_cancellable (run);
  g_autoptr (GString) names = g_string_new (NULL);
  g_autoptr (GAppInfo) app = find_android_app (name, names);
  g_autoptr (DictateAndroidScreen) screen = NULL;
  g_autofree char *package = NULL;
  gint64 until;

  if (link && !link_allowed (link))
    {
      tool_error (error, "That link is not one an app can be opened at. Open the app without it and tap your way.");
      return NULL;
    }
  if (!app)
    {
      tool_error (error, "There is no Android app called \"%s\". The Android apps on the phone: %s.",
                  name ? name : "", names->len ? names->str : "none yet (they come from Google Play)");
      return NULL;
    }
  package = package_of (app);
  g_mutex_lock (&lock);
  forget_typed ();
  g_mutex_unlock (&lock);
  if (!tool_run_dry (run) && !tool_launch_app (g_app_info_get_id (app), run, error))
    return NULL;

  /* Android may have to start first */
  until = g_get_monotonic_time () + OPEN_WAIT_S * G_TIME_SPAN_SECOND;
  while (g_get_monotonic_time () < until)
    {
      g_autoptr (GError) why = NULL;

      if (!wait_ms (1500, cancellable))
        break;
      g_clear_pointer (&screen, dictate_android_screen_free);
      screen = read_screen (cancellable, &why);
      if (screen && !strcmp (screen->package, package))
        break;
    }
  if (link && screen && !tool_run_dry (run))
    {
      const char *argv[] = { "waydroid", "app", "intent", "android.intent.action.VIEW", link, NULL };

      /* not waited for: it can take a minute to return */
      if (!g_spawn_async (NULL, (char **) argv, NULL,
                          G_SPAWN_SEARCH_PATH | G_SPAWN_STDOUT_TO_DEV_NULL | G_SPAWN_STDERR_TO_DEV_NULL, NULL, NULL,
                          NULL, error))
        return NULL;
      wait_ms (3500, cancellable);
      return screen_after (run, NULL);
    }
  if (!screen)
    {
      tool_error (error, "Android is still starting, or cannot be read. Try again in a moment.");
      return NULL;
    }
  /* the first screen of an app is often a splash: read once more */
  return screen_after (run, strcmp (screen->package, package) ? "Another app is in front than the one asked for."
                                                              : NULL);
}

JsonNode *
tool_android_screen (JsonObject *args, ToolRun *run, GError **error)
{
  DictateAndroidScreen *screen = read_screen (tool_run_cancellable (run), error);

  return screen ? result (screen, NULL) : NULL;
}

JsonNode *
tool_android_tap (JsonObject *args, ToolRun *run, GError **error)
{
  g_auto (DictateAndroidElement) e = { 0 };
  g_autofree char *package = NULL;
  g_autofree char *request = NULL;
  gboolean written;

  if (!wanted (args, &e, &package, error))
    return NULL;
  g_mutex_lock (&lock);
  written = !g_strcmp0 (typed_package, package);
  g_mutex_unlock (&lock);
  if (dictate_android_needs_tap (&e, written))
    return propose_tap (&e, package, run);
  request = tap_request (e.x, e.y);
  if (!tool_run_dry (run) && !tell (request, tool_run_cancellable (run), error))
    return NULL;
  return screen_after_tap (run);
}

JsonNode *
tool_android_type (JsonObject *args, ToolRun *run, GError **error)
{
  const char *text = tool_arg_string (args, "text");
  g_auto (DictateAndroidElement) e = { 0 };
  g_autofree char *package = NULL, *line = NULL, *encoded = NULL, *tap = NULL, *request = NULL;

  if (!text || g_utf8_strlen (text, -1) > TEXT_MAX)
    {
      tool_error (error, "text is missing, or too long.");
      return NULL;
    }
  if (!wanted (args, &e, &package, error))
    return NULL;
  if (e.kind != DICTATE_ANDROID_FIELD)
    {
      tool_error (error, "That element is not a text field. Tap it, and type into the field that appears.");
      return NULL;
    }
  if (e.password)
    {
      tool_error (error, "Passwords and codes are for the user to type. Ask them to.");
      return NULL;
    }
  /* one line: in some apps a new line sends */
  line = g_strdelimit (g_strdup (text), "\r\n\t", ' ');
  encoded = g_base64_encode ((const guchar *) line, strlen (line));
  tap = tap_request (e.x, e.y);
  request = g_strconcat ("ui-text ", encoded, tool_arg_bool (args, "enter", FALSE) ? " submit" : "", NULL);
  if (!tool_run_dry (run))
    {
      if (!tell (tap, tool_run_cancellable (run), error))
        return NULL;
      wait_ms (SETTLE_MS, tool_run_cancellable (run));
      if (!tell (request, tool_run_cancellable (run), error))
        return NULL;
    }
  g_mutex_lock (&lock);
  if (g_strcmp0 (typed_package, package))
    forget_typed ();
  if (!typed)
    typed_package = g_strdup (package), typed = g_ptr_array_new_with_free_func (g_free);
  /* typed again (the first go missed): listed once */
  for (guint i = 0; i < typed->len; i++)
    if (!strcmp (g_ptr_array_index (typed, i), line))
      {
        g_ptr_array_remove_index (typed, i);
        break;
      }
  if (typed->len >= TYPED_KEPT)
    g_ptr_array_remove_index (typed, 0);
  g_ptr_array_add (typed, g_strdup (line));
  g_mutex_unlock (&lock);
  return screen_after (run, NULL);
}

JsonNode *
tool_android_scroll (JsonObject *args, ToolRun *run, GError **error)
{
  const char *direction = tool_arg_string (args, "direction");
  gboolean up = !g_strcmp0 (direction, "up");
  g_autofree char *request = NULL;
  int width = 0, height = 0;

  g_mutex_lock (&lock);
  if (last)
    width = last->width, height = last->height;
  g_mutex_unlock (&lock);
  if (!width || !height)
    {
      tool_error (error, "No screen has been read yet: use android_open or android_screen first.");
      return NULL;
    }
  request = g_strdup_printf ("ui-swipe %d %d %d %d", width / 2, height * (up ? 35 : 70) / 100, width / 2,
                             height * (up ? 70 : 35) / 100);
  if (!tool_run_dry (run) && !tell (request, tool_run_cancellable (run), error))
    return NULL;
  return screen_after (run, NULL);
}

JsonNode *
tool_android_back (JsonObject *args, ToolRun *run, GError **error)
{
  if (!tool_run_dry (run) && !tell ("ui-back", tool_run_cancellable (run), error))
    return NULL;
  return screen_after (run, NULL);
}
