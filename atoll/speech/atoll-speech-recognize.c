/* atoll-speech-recognize: a client of org.atollos.Speech.Recognizer. It sends one audio file (16 kHz mono S16LE: a WAV
 * file or raw samples; "-" is standard input) to the service and prints each final result on a line. */
#include "config.h"

#include <errno.h>
#include <fcntl.h>
#include <gio/gio.h>
#include <gio/gunixfdlist.h>
#include <json-glib/json-glib.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

typedef struct {
  int in, out;
  guint8 first[12];
  gsize first_len;      /* audio bytes already read, to be sent before the rest */
} Feed;

static gboolean
read_full (int fd, guint8 *buffer, gsize n, gsize *got)
{
  *got = 0;
  while (*got < n)
    {
      ssize_t r = read (fd, buffer + *got, n - *got);

      if (r < 0 && errno == EINTR)
        continue;
      if (r <= 0)
        return r == 0;
      *got += r;
    }
  return TRUE;
}

/* a WAV file's header read, up to its audio: FALSE (with *error) if it is not 16 kHz mono 16-bit PCM; `feed` keeps
 * what was read and is audio */
static gboolean
skip_header (Feed *feed, char **error)
{
  guint8 header[12];
  gsize got;

  if (!read_full (feed->in, header, sizeof header, &got) || got < sizeof header ||
      memcmp (header, "RIFF", 4) != 0 || memcmp (header + 8, "WAVE", 4) != 0)
    {
      memcpy (feed->first, header, got);
      feed->first_len = got;
      return TRUE;
    }
  for (;;)
    {
      guint8 chunk[8];
      guint32 size;
      g_autofree guint8 *body = NULL;

      if (!read_full (feed->in, chunk, sizeof chunk, &got) || got < sizeof chunk)
        {
          *error = g_strdup ("the WAV file has no audio");
          return FALSE;
        }
      size = chunk[4] | (chunk[5] << 8) | (chunk[6] << 16) | ((guint32) chunk[7] << 24);
      if (memcmp (chunk, "data", 4) == 0)
        return TRUE;
      /* chunks are padded to an even size */
      body = g_malloc (size + (size & 1));
      if (!read_full (feed->in, body, size + (size & 1), &got) || got < size)
        {
          *error = g_strdup ("the WAV file is cut off");
          return FALSE;
        }
      if (memcmp (chunk, "fmt ", 4) == 0)
        {
          guint format = size >= 16 ? body[0] | (body[1] << 8) : 0;
          guint channels = size >= 16 ? body[2] | (body[3] << 8) : 0;
          guint rate = size >= 16 ? body[4] | (body[5] << 8) | (body[6] << 16) | ((guint) body[7] << 24) : 0;
          guint bits = size >= 16 ? body[14] | (body[15] << 8) : 0;

          if (format != 1 || channels != 1 || rate != 16000 || bits != 16)
            {
              *error = g_strdup_printf ("the WAV file is not 16 kHz mono 16-bit PCM (format %u, %u channels, "
                                        "%u Hz, %u bits)", format, channels, rate, bits);
              return FALSE;
            }
        }
    }
}

static gboolean
write_all (int fd, const guint8 *data, gsize n)
{
  while (n > 0)
    {
      ssize_t w = write (fd, data, n);

      if (w < 0 && errno == EINTR)
        continue;
      if (w < 0)
        return FALSE;
      data += w;
      n -= w;
    }
  return TRUE;
}

static gpointer
feeder (gpointer data)
{
  Feed *feed = data;
  guint8 buffer[4096];

  if (feed->first_len && !write_all (feed->out, feed->first, feed->first_len))
    goto out;
  for (;;)
    {
      ssize_t r = read (feed->in, buffer, sizeof buffer);

      if (r < 0 && errno == EINTR)
        continue;
      if (r <= 0 || !write_all (feed->out, buffer, r))
        break;
    }
out:
  /* the end of the audio: the service finishes what it has heard */
  close (feed->out);
  return NULL;
}

int
main (int argc, char **argv)
{
  g_autoptr (GOptionContext) context = g_option_context_new ("FILE");
  g_autoptr (GError) error = NULL;
  g_autofree char *model = NULL, *language = NULL, *message = NULL;
  gboolean once = FALSE, interim = FALSE;
  int abort_after = 0, status = 0, lines = 0;
  GOptionEntry entries[] = {
    { "model", 'm', 0, G_OPTION_ARG_STRING, &model, "Model identifier (default: the service's choice)", "ID" },
    { "lang", 'l', 0, G_OPTION_ARG_STRING, &language, "Language, a BCP 47 tag (default: the model's first)", "L" },
    { "once", 0, 0, G_OPTION_ARG_NONE, &once, "Stop after the first final result", NULL },
    { "interim", 0, 0, G_OPTION_ARG_NONE, &interim, "Also print interim results, to standard error", NULL },
    { "abort-after", 0, 0, G_OPTION_ARG_INT, &abort_after, "Close the results after N lines (an abort)", "N" },
    { NULL }
  };
  g_autoptr (GDBusConnection) connection = NULL;
  g_autoptr (GUnixFDList) fds = g_unix_fd_list_new ();
  g_autoptr (GVariant) reply = NULL;
  GVariantBuilder options;
  Feed *feed = g_new0 (Feed, 1);
  int audio[2], result[2], audio_index, result_index;
  const char *file;
  FILE *results;
  char *line = NULL;
  size_t line_size = 0;

  g_option_context_add_main_entries (context, entries, NULL);
  g_option_context_set_summary (context, "Print what a 16 kHz mono 16-bit audio file (WAV or raw; - for standard "
                                         "input) says, one final result per line.");
  if (!g_option_context_parse (context, &argc, &argv, &error) || argc != 2)
    {
      g_printerr ("%s\n", error ? error->message : "Usage: atoll-speech-recognize [OPTION…] FILE");
      return 2;
    }
  file = argv[1];
  signal (SIGPIPE, SIG_IGN);

  feed->in = g_str_equal (file, "-") ? dup (STDIN_FILENO) : open (file, O_RDONLY | O_CLOEXEC);
  if (feed->in < 0)
    {
      g_printerr ("atoll-speech-recognize: %s: %s\n", file, g_strerror (errno));
      return 2;
    }
  if (!skip_header (feed, &message))
    {
      g_printerr ("atoll-speech-recognize: %s: %s\n", file, message);
      return 2;
    }
  connection = g_bus_get_sync (G_BUS_TYPE_SESSION, NULL, &error);
  if (!connection)
    {
      g_printerr ("atoll-speech-recognize: %s\n", error->message);
      return 1;
    }
  if (pipe2 (audio, O_CLOEXEC) < 0 || pipe2 (result, O_CLOEXEC) < 0)
    {
      g_printerr ("atoll-speech-recognize: pipe: %s\n", g_strerror (errno));
      return 1;
    }
  audio_index = g_unix_fd_list_append (fds, audio[0], &error);
  result_index = audio_index < 0 ? -1 : g_unix_fd_list_append (fds, result[1], &error);
  if (audio_index < 0 || result_index < 0)
    {
      g_printerr ("atoll-speech-recognize: %s\n", error->message);
      return 1;
    }
  close (audio[0]);
  close (result[1]);

  g_variant_builder_init (&options, G_VARIANT_TYPE ("a{sv}"));
  g_variant_builder_add (&options, "{sv}", "continuous", g_variant_new_boolean (!once));
  g_variant_builder_add (&options, "{sv}", "interim", g_variant_new_boolean (interim));
  reply = g_dbus_connection_call_with_unix_fd_list_sync (
    connection, "org.atollos.Speech.Recognizer", "/org/atollos/Speech/Recognizer", "org.atollos.Speech.Recognizer",
    "Recognize", g_variant_new ("(hhssa{sv})", audio_index, result_index, model ? model : "",
                                language ? language : "", &options),
    NULL, G_DBUS_CALL_FLAGS_NONE, -1, fds, NULL, NULL, &error);
  /* the list holds its own copies of the pipe ends: the results only end when the service has the last one */
  g_clear_object (&fds);
  if (!reply)
    {
      g_printerr ("atoll-speech-recognize: %s\n", error->message);
      return 1;
    }

  feed->out = audio[1];
  g_thread_unref (g_thread_new ("feed", feeder, feed));

  results = fdopen (result[0], "r");
  while (getline (&line, &line_size, results) > 0)
    {
      g_autoptr (JsonParser) parser = json_parser_new ();
      JsonNode *root;
      JsonObject *object;

      if (!json_parser_load_from_data (parser, line, -1, NULL) || !(root = json_parser_get_root (parser)) ||
          !JSON_NODE_HOLDS_OBJECT (root))
        continue;
      object = json_node_get_object (root);
      if (json_object_has_member (object, "final"))
        {
          g_print ("%s\n", json_object_get_string_member (object, "final"));
          fflush (stdout);
        }
      else if (json_object_has_member (object, "interim"))
        {
          if (interim)
            g_printerr ("… %s\n", json_object_get_string_member (object, "interim"));
        }
      else if (json_object_has_member (object, "error"))
        {
          g_printerr ("atoll-speech-recognize: %s\n", json_object_get_string_member (object, "error"));
          status = 1;
        }
      if (abort_after > 0 && ++lines >= abort_after)
        break;
    }
  free (line);
  fclose (results);
  return status;
}
