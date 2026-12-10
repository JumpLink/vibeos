#include "dictate-provider.h"

#include <errno.h>
#include <fcntl.h>
#include <glib/gstdio.h>
#include <string.h>
#include <unistd.h>

static const DictateProvider providers[] = {
  { "claude", "Claude", "Anthropic", "https://api.anthropic.com/v1", "platform.claude.com",
    "claude-opus-5-5", DICTATE_API_CLAUDE },
  { "openai", "OpenAI", "OpenAI", "https://api.openai.com/v1", "platform.openai.com", NULL, DICTATE_API_OPENAI },
  { "deepseek", "DeepSeek", "DeepSeek", "https://api.deepseek.com/v1", "platform.deepseek.com", NULL,
    DICTATE_API_OPENAI },
  { "zai", "GLM", "Z.ai", "https://api.z.ai/api/paas/v4", "z.ai", NULL, DICTATE_API_OPENAI },
};

const DictateProvider *
dictate_providers (guint *n)
{
  *n = G_N_ELEMENTS (providers);
  return providers;
}

const DictateProvider *
dictate_provider_by_id (const char *id)
{
  for (guint i = 0; id && i < G_N_ELEMENTS (providers); i++)
    if (g_str_equal (providers[i].id, id))
      return &providers[i];
  return NULL;
}

const char *
dictate_provider_url (const DictateProvider *p)
{
  g_autofree char *upper = g_ascii_strup (p->id, -1);
  g_autofree char *name = g_strdup_printf ("VIBE_%s_URL", upper);
  const char *env = g_getenv (name);

  return env && *env ? env : p->url;
}

const DictateProvider *
dictate_provider_for_url (const char *url)
{
  for (guint i = 0; url && i < G_N_ELEMENTS (providers); i++)
    {
      const char *base = dictate_provider_url (&providers[i]);
      gsize n = strlen (base);

      /* the base itself, or something under it: never another host that merely starts the same way */
      if (!strncmp (url, base, n) && (url[n] == '\0' || url[n] == '/'))
        return &providers[i];
    }
  return NULL;
}

static char *
file_of (const DictateProvider *p, const char *what)
{
  g_autofree char *name = g_strdup_printf ("%s.%s", p->id, what);

  return g_build_filename (g_get_user_data_dir (), "vibeos-dictate", "providers", name, NULL);
}

static char *
read_value (const DictateProvider *p, const char *what)
{
  g_autofree char *path = file_of (p, what);
  char *text = NULL;

  if (!g_file_get_contents (path, &text, NULL, NULL))
    return NULL;
  g_strstrip (text);
  if (!*text)
    g_clear_pointer (&text, g_free);
  return text;
}

/* one line of printable characters: it goes into an HTTP header or a JSON string */
static gboolean
value_is_clean (const char *value)
{
  if (strlen (value) > 512)
    return FALSE;
  for (const char *c = value; *c; c++)
    if ((guchar) *c <= 0x20 || (guchar) *c >= 0x7f)
      return FALSE;
  return TRUE;
}

static gboolean
write_value (const DictateProvider *p, const char *what, const char *value, GError **error)
{
  g_autofree char *path = file_of (p, what);
  g_autofree char *dir = g_path_get_dirname (path);
  g_autofree char *clean = g_strstrip (g_strdup (value ? value : ""));

  if (!*clean)
    {
      if (g_unlink (path) != 0 && errno != ENOENT)
        {
          g_set_error (error, G_FILE_ERROR, g_file_error_from_errno (errno), "%s", g_strerror (errno));
          return FALSE;
        }
      return TRUE;
    }
  if (!value_is_clean (clean))
    {
      g_set_error_literal (error, G_FILE_ERROR, G_FILE_ERROR_INVAL, "not one line of letters, digits and signs");
      return FALSE;
    }
  if (g_mkdir_with_parents (dir, 0700) != 0)
    {
      g_set_error (error, G_FILE_ERROR, g_file_error_from_errno (errno), "%s", g_strerror (errno));
      return FALSE;
    }
  /* made 0600 from the start, and moved into place whole */
  return g_file_set_contents_full (path, clean, -1, G_FILE_SET_CONTENTS_CONSISTENT, 0600, error);
}

char *
dictate_provider_key (const DictateProvider *p)
{
  return read_value (p, "key");
}

gboolean
dictate_provider_set_key (const DictateProvider *p, const char *key, GError **error)
{
  return write_value (p, "key", key, error);
}

char *
dictate_provider_model (const DictateProvider *p)
{
  char *chosen = read_value (p, "model");

  return chosen ? chosen : g_strdup (p->model);
}

gboolean
dictate_provider_set_model (const DictateProvider *p, const char *model, GError **error)
{
  return write_value (p, "model", model, error);
}

gboolean
dictate_provider_ready (const DictateProvider *p)
{
  g_autofree char *key = dictate_provider_key (p);
  g_autofree char *model = dictate_provider_model (p);

  return key && model;
}
