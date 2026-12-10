#include "dictate-provider.h"

#include <string.h>

static const DictateProvider providers[] = {
  { "claude", "Claude", "Anthropic", "https://api.anthropic.com/v1", "claude-opus-5-5", DICTATE_API_CLAUDE },
  { "openai", "OpenAI", "OpenAI", "https://api.openai.com/v1", NULL, DICTATE_API_OPENAI },
  { "deepseek", "DeepSeek", "DeepSeek", "https://api.deepseek.com/v1", NULL, DICTATE_API_OPENAI },
  { "zai", "GLM", "Z.ai", "https://api.z.ai/api/paas/v4", NULL, DICTATE_API_OPENAI },
};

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

/* `name` under [chat] in vibe.conf, or NULL */
static char *
config_value (const char *name)
{
  g_autofree char *path = g_build_filename (g_get_user_config_dir (), "vibeos", "vibe.conf", NULL);
  g_autoptr (GKeyFile) file = g_key_file_new ();
  g_autoptr (GError) error = NULL;
  g_autofree char *value = NULL;

  if (!g_key_file_load_from_file (file, path, G_KEY_FILE_NONE, &error))
    {
      /* (the error's words may quote a line of the file, the key's among them: not logged) */
      if (!g_error_matches (error, G_FILE_ERROR, G_FILE_ERROR_NOENT))
        g_message ("provider: %s could not be read", path);
      return NULL;
    }
  value = g_key_file_get_string (file, "chat", name, NULL);
  if (!value || !*g_strstrip (value) || !value_is_clean (value))
    return NULL;
  return g_steal_pointer (&value);
}

const DictateProvider *
dictate_provider_chosen (void)
{
  g_autofree char *id = config_value ("provider");
  const DictateProvider *p = dictate_provider_by_id (id);

  if (id && !p && !g_str_equal (id, "vibeos"))
    g_message ("provider: vibe.conf names no provider Vibe knows, so VibeOS's server is used");
  return p;
}

char *
dictate_provider_key (const DictateProvider *p)
{
  return dictate_provider_chosen () == p ? config_value ("key") : NULL;
}

char *
dictate_provider_model (const DictateProvider *p)
{
  char *model = dictate_provider_chosen () == p ? config_value ("model") : NULL;

  return model ? model : g_strdup (p->model);
}
