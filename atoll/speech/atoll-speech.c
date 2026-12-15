/* atoll-speech: the session D-Bus service org.atollos.Speech.Recognizer (org.atollos.Speech.Recognizer.xml).
 *
 * One Recognize call is one worker thread. It reads S16LE mono 16 kHz from the caller's audio fd, cuts the speech into
 * turns by its loudness (a turn ends after TURN_END_MS of quiet; the logic is Dictate's, taken from VibeOS Dictate at
 * 6f1972ca, apps/dictate/src/dictate-engine.c, MIT, Copyright (c) 2026 pulpoff, without its voice activity model),
 * gives each turn's audio to a recogniser stream and writes the results as JSON lines to the result fd.
 *
 * A model is loaded by the first recognition that wants it and kept; recognitions on one model share it, and the
 * calls into it are serialised by a lock. The process ends after ATOLL_SPEECH_IDLE_SECONDS (default 60) without a
 * recognition. */
#include "config.h"
#include "speech-dbus.h"
#include "speech-recogniser.h"

#include <errno.h>
#include <gio/gunixfdlist.h>
#include <json-glib/json-glib.h>
#include <math.h>
#include <poll.h>
#include <signal.h>
#include <string.h>
#include <unistd.h>

#define BUS_NAME        "org.atollos.Speech.Recognizer"
#define OBJECT_PATH     "/org/atollos/Speech/Recognizer"
#define ERROR_PREFIX    "org.atollos.Speech.Recognizer.Error."

#define FRAME           512                                     /* samples looked at at a time (32 ms) */
#define FRAME_MS        (FRAME * 1000 / SPEECH_RATE)
#define QUIET_DB        -55.0   /* loudness: level 0 at or under this */
#define LOUD_DB         -20.0   /* ... 1 at or over this */
#define LOUD            0.3     /* a frame this loud (as the level) is speech */
#define TURN_END_MS     700     /* this long quiet after speech, the turn is over */
#define PREROLL         (300 * SPEECH_RATE / 1000)      /* the audio before the speech's start that goes with it */
#define FLUSH           (300 * SPEECH_RATE / 1000)      /* speech given to the recogniser in pieces of this size */
#define DEFAULT_IDLE_S  60

typedef struct {
  SpeechModel *model;
  SpeechRecogniser *recogniser;
  GMutex lock;          /* around every call into the recogniser */
} Loaded;

typedef struct {
  int audio_fd, result_fd;
  SpeechModel *model;
  gboolean interim, continuous;
} Request;

typedef struct {
  Request *request;
  Loaded *loaded;
  const SpeechRecogniserClass *class;
  SpeechStream *stream;         /* while a turn is on */
  GArray *preroll, *speech;
  char *partial;                /* the interim text as last sent */
  gboolean speaking, stop, aborted, any_final, error_sent;
  guint quiet;                  /* quiet frames in a row */
} Session;

static GPtrArray *models;       /* SpeechModel, set at start, then read only */
static GHashTable *loaded;      /* model id -> Loaded */
G_LOCK_DEFINE_STATIC (loaded);
static int active;              /* atomic: recognitions running */
static int last_activity;       /* atomic: monotonic seconds */
static GMainLoop *loop;
static int exit_status;

static void
touch (void)
{
  g_atomic_int_set (&last_activity, (int) (g_get_monotonic_time () / G_USEC_PER_SEC));
}

/* --- results */

static gboolean
send_json (int fd, const char *member, const char *text)
{
  g_autoptr (JsonBuilder) builder = json_builder_new ();
  g_autoptr (JsonGenerator) generator = json_generator_new ();
  g_autofree char *valid = g_utf8_make_valid (text, -1);
  g_autofree char *json = NULL;
  g_autofree char *line = NULL;
  JsonNode *root;
  gsize done = 0, total;

  json_builder_begin_object (builder);
  json_builder_set_member_name (builder, member);
  json_builder_add_string_value (builder, valid);
  json_builder_end_object (builder);
  root = json_builder_get_root (builder);
  json_generator_set_root (generator, root);
  json_node_unref (root);
  json = json_generator_to_data (generator, NULL);
  line = g_strconcat (json, "\n", NULL);
  total = strlen (line);
  while (done < total)
    {
      ssize_t w = write (fd, line + done, total - done);

      if (w < 0)
        {
          if (errno == EINTR)
            continue;
          return FALSE;
        }
      done += w;
    }
  return TRUE;
}

static void
send_or_abort (Session *s, const char *member, const char *text)
{
  if (!send_json (s->request->result_fd, member, text))
    s->aborted = s->stop = TRUE;
}

static void
send_error (Session *s, const char *code)
{
  s->error_sent = TRUE;
  send_or_abort (s, "error", code);
  s->stop = TRUE;
}

static void
emit_finals (Session *s, GPtrArray *finished)
{
  for (guint i = 0; i < finished->len && !s->stop; i++)
    {
      send_or_abort (s, "final", finished->pdata[i]);
      if (s->aborted)
        break;
      s->any_final = TRUE;
      /* not continuous: the first final result is the last */
      if (!s->request->continuous)
        s->stop = TRUE;
    }
  if (finished->len > 0)
    {
      g_free (s->partial);
      s->partial = g_strdup ("");
    }
}

/* --- the loaded models */

static Loaded *
loaded_get (const SpeechModel *model, char **error)
{
  Loaded *entry;

  G_LOCK (loaded);
  entry = g_hash_table_lookup (loaded, model->id);
  if (!entry)
    {
      SpeechRecogniser *recogniser = speech_recogniser_class (model->kind)->load (model, error);

      if (recogniser)
        {
          entry = g_new0 (Loaded, 1);
          entry->model = speech_model_copy (model);
          entry->recogniser = recogniser;
          g_mutex_init (&entry->lock);
          g_hash_table_insert (loaded, entry->model->id, entry);
        }
    }
  G_UNLOCK (loaded);
  return entry;
}

/* --- one recognition */

/* the speech so far to the stream; what it heard to the caller */
static void
feed (Session *s)
{
  g_autoptr (GPtrArray) finished = g_ptr_array_new_with_free_func (g_free);
  g_autofree char *now = NULL;

  if (!s->stream || s->speech->len == 0 || s->stop)
    return;
  g_mutex_lock (&s->loaded->lock);
  s->class->hear (s->stream, (const float *) s->speech->data, s->speech->len, finished, &now);
  g_mutex_unlock (&s->loaded->lock);
  g_array_set_size (s->speech, 0);
  emit_finals (s, finished);
  if (!s->stop && s->request->interim && now && *now && !g_str_equal (now, s->partial))
    {
      send_or_abort (s, "interim", now);
      g_free (s->partial);
      s->partial = g_strdup (now);
    }
}

/* the turn is over: the stream's last sentences, then it is freed. `report`: they go to the caller. */
static void
end_turn (Session *s, gboolean report)
{
  g_autoptr (GPtrArray) finished = g_ptr_array_new_with_free_func (g_free);

  if (!s->stream)
    return;
  if (report)
    feed (s);
  g_mutex_lock (&s->loaded->lock);
  s->class->end (s->stream, finished);
  g_mutex_unlock (&s->loaded->lock);
  s->stream = NULL;
  g_array_set_size (s->speech, 0);
  if (report && !s->stop)
    emit_finals (s, finished);
  g_free (s->partial);
  s->partial = g_strdup ("");
}

static void
process_frame (Session *s, const float *frame)
{
  double sum = 0, db;
  gboolean loud;

  for (guint i = 0; i < FRAME; i++)
    sum += frame[i] * frame[i];
  db = 10 * log10 (sum / FRAME + 1e-12);
  loud = (db - QUIET_DB) / (LOUD_DB - QUIET_DB) >= LOUD;

  if (!s->speaking)
    {
      if (!loud)
        {
          g_array_append_vals (s->preroll, frame, FRAME);
          if (s->preroll->len > PREROLL)
            g_array_remove_range (s->preroll, 0, s->preroll->len - PREROLL);
          return;
        }
      {
        g_autofree char *error = NULL;

        g_mutex_lock (&s->loaded->lock);
        s->stream = s->class->begin (s->loaded->recogniser, &error);
        g_mutex_unlock (&s->loaded->lock);
        if (!s->stream)
          {
            g_warning ("%s: %s", s->class->name, error ? error : "no stream");
            send_error (s, "aborted");
            return;
          }
      }
      /* speech: what came just before it goes too, for its first sound */
      s->speaking = TRUE;
      s->quiet = 0;
      g_array_append_vals (s->speech, s->preroll->data, s->preroll->len);
      g_array_set_size (s->preroll, 0);
      g_array_append_vals (s->speech, frame, FRAME);
      return;
    }
  /* the quiet within the speech goes on to the recogniser too: it ends its sentences on it */
  g_array_append_vals (s->speech, frame, FRAME);
  s->quiet = loud ? 0 : s->quiet + 1;
  if (s->speech->len >= FLUSH)
    feed (s);
  if (!s->stop && s->quiet * FRAME_MS >= TURN_END_MS)
    {
      end_turn (s, TRUE);
      s->speaking = FALSE;
    }
}

static void
request_free (Request *request)
{
  speech_model_free (request->model);
  g_free (request);
}

static gpointer
recognize (gpointer data)
{
  Request *request = data;
  Session s = { .request = request };
  g_autofree char *error = NULL;
  g_autoptr (GArray) pending = g_array_new (FALSE, FALSE, sizeof (float));
  guint8 bytes[8192];
  gsize carry = 0;
  gboolean read_failed = FALSE;

  s.class = speech_recogniser_class (request->model->kind);
  s.preroll = g_array_new (FALSE, FALSE, sizeof (float));
  s.speech = g_array_new (FALSE, FALSE, sizeof (float));
  s.partial = g_strdup ("");
  s.loaded = loaded_get (request->model, &error);
  if (!s.loaded)
    {
      g_warning ("%s: %s", s.class->name, error ? error : "model not loaded");
      send_error (&s, "aborted");
    }

  while (!s.stop)
    {
      struct pollfd fds[2] = { { request->audio_fd, POLLIN, 0 }, { request->result_fd, 0, 0 } };
      ssize_t n;
      gsize samples;
      guint at = 0;

      if (poll (fds, 2, -1) < 0)
        {
          if (errno == EINTR)
            continue;
          read_failed = TRUE;
          break;
        }
      /* the caller closed its end of the results: abort, whether or not it has audio left to send */
      if (fds[1].revents & (POLLERR | POLLHUP | POLLNVAL))
        {
          s.aborted = s.stop = TRUE;
          break;
        }
      if (!fds[0].revents)
        continue;
      n = read (request->audio_fd, bytes + carry, sizeof bytes - carry);
      if (n < 0)
        {
          if (errno == EINTR || errno == EAGAIN)
            continue;
          read_failed = TRUE;
          break;
        }
      if (n == 0)
        break;
      n += carry;
      samples = n / 2;
      for (gsize i = 0; i < samples; i++)
        {
          float f = (gint16) (bytes[2 * i] | (bytes[2 * i + 1] << 8)) / 32768.0f;

          g_array_append_val (pending, f);
        }
      carry = n - samples * 2;
      if (carry)
        bytes[0] = bytes[n - 1];
      while (!s.stop && pending->len - at >= FRAME)
        {
          process_frame (&s, (const float *) pending->data + at);
          at += FRAME;
        }
      g_array_remove_range (pending, 0, at);
    }

  /* the end of the audio finishes the turn that is on; a stop or an abort drops what it heard */
  end_turn (&s, !s.stop);
  if (!s.aborted && !s.error_sent)
    {
      if (read_failed)
        send_error (&s, "audio-capture");
      else if (!s.any_final)
        send_error (&s, "no-speech");
    }

  g_array_unref (s.preroll);
  g_array_unref (s.speech);
  g_free (s.partial);
  close (request->audio_fd);
  close (request->result_fd);
  request_free (request);
  touch ();
  g_atomic_int_dec_and_test (&active);
  return NULL;
}

/* --- D-Bus */

static gboolean
on_recognize (AtollSpeechRecognizer *iface, GDBusMethodInvocation *invocation, GUnixFDList *fd_list,
              GVariant *audio_handle, GVariant *result_handle, const char *model_id, const char *language,
              GVariant *options, gpointer user_data)
{
  g_autoptr (GError) error = NULL;
  g_autoptr (GVariantDict) dict = g_variant_dict_new (options);
  SpeechModel *model;
  Request *request;
  gboolean interim = TRUE, continuous = TRUE;
  int audio_fd, result_fd;

  if (!fd_list)
    {
      g_dbus_method_invocation_return_error_literal (invocation, G_DBUS_ERROR, G_DBUS_ERROR_INVALID_ARGS,
                                                     "audio_fd and result_fd must be passed as file descriptors");
      return TRUE;
    }
  if (*model_id)
    {
      model = speech_models_find (models, model_id);
      if (!model)
        {
          g_dbus_method_invocation_return_dbus_error (invocation, ERROR_PREFIX "UnknownModel", "No such model");
          return TRUE;
        }
      if (*language && !speech_model_supports (model, language))
        {
          g_dbus_method_invocation_return_dbus_error (invocation, ERROR_PREFIX "LanguageNotSupported",
                                                      "The model does not recognise this language");
          return TRUE;
        }
    }
  else
    {
      model = speech_models_for (models, language);
      if (!model)
        {
          g_dbus_method_invocation_return_dbus_error (invocation,
                                                      models->len ? ERROR_PREFIX "LanguageNotSupported"
                                                                  : ERROR_PREFIX "NoModel",
                                                      models->len ? "No model recognises this language"
                                                                  : "No speech model is installed");
          return TRUE;
        }
    }

  audio_fd = g_unix_fd_list_get (fd_list, g_variant_get_handle (audio_handle), &error);
  if (audio_fd < 0)
    {
      g_dbus_method_invocation_return_error_literal (invocation, G_DBUS_ERROR, G_DBUS_ERROR_INVALID_ARGS,
                                                     error->message);
      return TRUE;
    }
  result_fd = g_unix_fd_list_get (fd_list, g_variant_get_handle (result_handle), &error);
  if (result_fd < 0)
    {
      close (audio_fd);
      g_dbus_method_invocation_return_error_literal (invocation, G_DBUS_ERROR, G_DBUS_ERROR_INVALID_ARGS,
                                                     error->message);
      return TRUE;
    }

  g_variant_dict_lookup (dict, "interim", "b", &interim);
  g_variant_dict_lookup (dict, "continuous", "b", &continuous);
  request = g_new0 (Request, 1);
  request->audio_fd = audio_fd;
  request->result_fd = result_fd;
  request->model = speech_model_copy (model);
  request->interim = interim;
  request->continuous = continuous;
  g_atomic_int_inc (&active);
  touch ();
  g_thread_unref (g_thread_new ("recognize", recognize, request));
  atoll_speech_recognizer_complete_recognize (iface, invocation, NULL);
  return TRUE;
}

static GVariant *
models_variant (void)
{
  GVariantBuilder builder;

  g_variant_builder_init (&builder, G_VARIANT_TYPE ("a(sstas)"));
  for (guint i = 0; i < models->len; i++)
    {
      const SpeechModel *m = models->pdata[i];

      g_variant_builder_add (&builder, "(sst^as)", m->name, m->id, (guint64) m->features, m->languages);
    }
  return g_variant_builder_end (&builder);
}

static void
on_bus_acquired (GDBusConnection *connection, const char *name, gpointer data)
{
  AtollSpeechRecognizer *iface = atoll_speech_recognizer_skeleton_new ();
  g_autoptr (GError) error = NULL;

  atoll_speech_recognizer_set_models (iface, models_variant ());
  atoll_speech_recognizer_set_name (iface, "Atoll speech recognition");
  g_signal_connect (iface, "handle-recognize", G_CALLBACK (on_recognize), NULL);
  if (!g_dbus_interface_skeleton_export (G_DBUS_INTERFACE_SKELETON (iface), connection, OBJECT_PATH, &error))
    {
      g_printerr ("atoll-speech: %s\n", error->message);
      exit_status = 1;
      g_main_loop_quit (loop);
    }
}

static void
on_name_lost (GDBusConnection *connection, const char *name, gpointer data)
{
  g_printerr ("atoll-speech: cannot own %s\n", name);
  exit_status = 1;
  g_main_loop_quit (loop);
}

static gboolean
check_idle (gpointer data)
{
  int idle = GPOINTER_TO_INT (data);
  int now = (int) (g_get_monotonic_time () / G_USEC_PER_SEC);

  if (g_atomic_int_get (&active) == 0 && now - g_atomic_int_get (&last_activity) >= idle)
    g_main_loop_quit (loop);
  return G_SOURCE_CONTINUE;
}

int
main (int argc, char **argv)
{
  const char *idle_env = g_getenv ("ATOLL_SPEECH_IDLE_SECONDS");
  int idle = idle_env ? atoi (idle_env) : DEFAULT_IDLE_S;
  GHashTableIter iter;
  gpointer value;
  guint owner;

  if (argc > 1 && g_str_equal (argv[1], "--version"))
    {
      g_print ("atoll-speech " PACKAGE_VERSION "\n");
      return 0;
    }
  /* a caller that went away is an abort (EPIPE on the write), not a signal */
  signal (SIGPIPE, SIG_IGN);

  models = speech_models_installed ();
  loaded = g_hash_table_new (g_str_hash, g_str_equal);
  loop = g_main_loop_new (NULL, FALSE);
  touch ();
  owner = g_bus_own_name (G_BUS_TYPE_SESSION, BUS_NAME, G_BUS_NAME_OWNER_FLAGS_NONE, on_bus_acquired, NULL,
                          on_name_lost, NULL, NULL);
  g_timeout_add_seconds (1, check_idle, GINT_TO_POINTER (idle > 0 ? idle : DEFAULT_IDLE_S));
  g_main_loop_run (loop);
  g_bus_unown_name (owner);

  g_hash_table_iter_init (&iter, loaded);
  while (g_hash_table_iter_next (&iter, NULL, &value))
    {
      Loaded *entry = value;

      speech_recogniser_class (entry->model->kind)->unload (entry->recogniser);
    }
  return exit_status;
}
