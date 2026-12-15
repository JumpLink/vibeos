/* speech-models: see speech-models.h.
 *
 * Adapted from VibeOS Dictate at 6f1972ca (apps/dictate/src/dictate-models.c), MIT, Copyright (c) 2026 pulpoff. */
#include "speech-recogniser.h"
#include "moonshine-api.h"

#include <string.h>

/* by their names, as Android lists languages */
static const SpeechLanguage LANGUAGES[] = {
  { "de", "Deutsch" },
  { "en", "English" },
  { "es", "Español" },
  { "fr", "Français" },
  { "it", "Italiano" },
  { "ru", "Русский" },
};

/* the 0.1.8 packages of VibeOS's Dictate put their models here */
#define FALLBACK_MODELS "/usr/share/vibeos-dictate/models"

/* Moonshine's streaming models, in the order they are preferred: the tiny one keeps up with speech on both reference
 * phones, the small one only on the faster */
static const struct { const char *prefix; guint arch; } MOONSHINE[] = {
  { "tiny-streaming-", MOONSHINE_MODEL_ARCH_TINY_STREAMING },
  { "small-streaming-", MOONSHINE_MODEL_ARCH_SMALL_STREAMING },
  { "base-streaming-", MOONSHINE_MODEL_ARCH_BASE_STREAMING },
  { "medium-streaming-", MOONSHINE_MODEL_ARCH_MEDIUM_STREAMING },
};
#define VOSK_RANK G_N_ELEMENTS (MOONSHINE)

/* a model as found on disk, before it is made a SpeechModel */
typedef struct {
  char *language;       /* its code */
  char *dir;
  SpeechKind kind;
  guint arch;
} Found;

static void
found_free (Found *found)
{
  g_free (found->language);
  g_free (found->dir);
  g_free (found);
}

const SpeechLanguage *
speech_language_lookup (const char *code)
{
  for (guint i = 0; code && i < G_N_ELEMENTS (LANGUAGES); i++)
    if (g_str_equal (LANGUAGES[i].code, code))
      return &LANGUAGES[i];
  return NULL;
}

static gboolean
has_files (const char *dir, const char *const *files)
{
  for (; *files; files++)
    {
      g_autofree char *path = g_build_filename (dir, *files, NULL);

      if (!g_file_test (path, G_FILE_TEST_IS_REGULAR))
        return FALSE;
    }
  return TRUE;
}

/* the language in a model's name: the part of it, between dashes, that is a language's code */
static const SpeechLanguage *
name_language (const char *name)
{
  g_auto (GStrv) parts = g_strsplit (name, "-", -1);

  for (guint i = 0; parts[i]; i++)
    {
      const SpeechLanguage *language = speech_language_lookup (parts[i]);

      if (language)
        return language;
    }
  return NULL;
}

/* how preferred the model in `dir` named `name` is (lower first), filling in `found`; -1 for none we can run */
static int
rank (const char *dir, const char *name, Found *found)
{
  static const char *const MOONSHINE_FILES[] = { "streaming_config.json", "tokenizer.bin", "encoder.ort",
                                                 "decoder_kv.ort", NULL };
  static const char *const VOSK_FILES[] = { "am/final.mdl", "conf/model.conf", NULL };
  static const char *const TEST_FILES[] = { "test.model", NULL };

  /* tests: a directory test-<language> with a file test.model is a model of the test recogniser */
  if (g_strcmp0 (g_getenv ("ATOLL_SPEECH_TEST"), "1") == 0 && g_str_has_prefix (name, "test-") &&
      has_files (dir, TEST_FILES))
    {
      found->kind = SPEECH_TEST;
      found->arch = 0;
      return 0;
    }
  for (guint i = 0; i < G_N_ELEMENTS (MOONSHINE); i++)
    if (g_str_has_prefix (name, MOONSHINE[i].prefix) && has_files (dir, MOONSHINE_FILES))
      {
        found->kind = SPEECH_MOONSHINE;
        found->arch = MOONSHINE[i].arch;
        return i;
      }
  if (g_str_has_prefix (name, "vosk-") && has_files (dir, VOSK_FILES))
    {
      found->kind = SPEECH_VOSK;
      found->arch = 0;
      return VOSK_RANK;
    }
  return -1;
}

GPtrArray *
speech_models_roots (void)
{
  GPtrArray *roots = g_ptr_array_new_with_free_func (g_free);
  const char *own = g_getenv ("ATOLL_SPEECH_MODEL_PATH");

  if (own)
    {
      g_auto (GStrv) dirs = g_strsplit (own, ":", -1);

      for (guint i = 0; dirs[i]; i++)
        if (*dirs[i])
          g_ptr_array_add (roots, g_strdup (dirs[i]));
    }
  g_ptr_array_add (roots, g_build_filename (g_get_user_data_dir (), "atoll-speech", "models", NULL));
  for (const char *const *d = g_get_system_data_dirs (); *d; d++)
    g_ptr_array_add (roots, g_build_filename (*d, "atoll-speech", "models", NULL));
  g_ptr_array_add (roots, g_strdup (FALLBACK_MODELS));
  return roots;
}

/* the best model for each language, by its code */
static GHashTable *
scan (void)
{
  GHashTable *best = g_hash_table_new_full (g_str_hash, g_str_equal, NULL, (GDestroyNotify) found_free);
  g_autoptr (GHashTable) ranks = g_hash_table_new (g_str_hash, g_str_equal);
  g_autoptr (GPtrArray) roots = speech_models_roots ();

  for (guint r = 0; r < roots->len; r++)
    {
      const char *models = roots->pdata[r];
      g_autoptr (GDir) list = g_dir_open (models, 0, NULL);
      g_autoptr (GPtrArray) names = g_ptr_array_new_with_free_func (g_free);
      const char *name;

      if (!list)
        continue;
      while ((name = g_dir_read_name (list)))
        g_ptr_array_add (names, g_strdup (name));
      /* the directory's order is the file system's: the same choice every time all the same */
      g_ptr_array_sort_values (names, (GCompareFunc) g_strcmp0);
      for (guint i = 0; i < names->len; i++)
        {
          const char *entry = names->pdata[i];
          const SpeechLanguage *language = name_language (entry);
          g_autofree char *dir = NULL;
          Found probe = { 0 };
          Found *found;
          int got;

          if (!language)
            continue;
          dir = g_build_filename (models, entry, NULL);
          got = rank (dir, entry, &probe);
          /* an earlier root's model of the same rank stays: its directory comes first */
          if (got < 0 || (g_hash_table_contains (ranks, language->code) &&
                          GPOINTER_TO_INT (g_hash_table_lookup (ranks, language->code)) <= got))
            continue;
          found = g_new0 (Found, 1);
          found->language = g_strdup (language->code);
          found->dir = g_steal_pointer (&dir);
          found->kind = probe.kind;
          found->arch = probe.arch;
          g_hash_table_insert (ranks, (gpointer) language->code, GINT_TO_POINTER (got));
          g_hash_table_insert (best, found->language, found);
        }
    }
  return best;
}

static SpeechModel *
model_new (const char *id, const char *name, const char *dir, SpeechKind kind, guint arch, guint features,
           const char *const *languages)
{
  SpeechModel *model = g_new0 (SpeechModel, 1);

  model->id = g_strdup (id);
  model->name = g_strdup (name);
  model->dir = g_strdup (dir);
  model->kind = kind;
  model->arch = arch;
  model->features = features;
  model->languages = g_strdupv ((char **) languages);
  return model;
}

GPtrArray *
speech_models_installed (void)
{
  g_autoptr (GHashTable) best = scan ();
  GPtrArray *models = g_ptr_array_new_with_free_func ((GDestroyNotify) speech_model_free);

  if (g_strcmp0 (g_getenv ("ATOLL_SPEECH_TEST"), "1") == 0)
    {
      const char *const languages[] = { "de", "en", NULL };

      g_ptr_array_add (models, model_new ("test", "Test recogniser", "", SPEECH_TEST, 0,
                                          SPEECH_FEATURE_INTERIM, languages));
    }
  for (guint i = 0; i < G_N_ELEMENTS (LANGUAGES); i++)
    {
      Found *found = g_hash_table_lookup (best, LANGUAGES[i].code);
      const SpeechRecogniserClass *class;
      const char *const languages[] = { LANGUAGES[i].code, NULL };
      g_autofree char *id = NULL;
      g_autofree char *name = NULL;
      guint features;

      if (!found)
        continue;
      class = speech_recogniser_class (found->kind);
      /* a model whose library is missing cannot be used: it is not offered, and the log says what to install */
      if (!class->installed ())
        {
          g_message ("%s: not offered, %s's library is missing (package %s)", found->dir, class->name,
                     class->package);
          continue;
        }
      id = g_path_get_basename (found->dir);
      name = g_strdup_printf ("%s (%s)", LANGUAGES[i].name, class->name);
      features = found->kind == SPEECH_MOONSHINE ? SPEECH_FEATURE_INTERIM | SPEECH_FEATURE_PUNCTUATION
                                                 : SPEECH_FEATURE_INTERIM;
      g_ptr_array_add (models, model_new (id, name, found->dir, found->kind, found->arch, features, languages));
    }
  return models;
}

SpeechModel *
speech_models_find (GPtrArray *models, const char *id)
{
  for (guint i = 0; i < models->len; i++)
    if (g_str_equal (((SpeechModel *) models->pdata[i])->id, id))
      return models->pdata[i];
  return NULL;
}

/* the primary subtag of a BCP 47 tag, lower case: "de-AT" is de */
static char *
primary (const char *tag)
{
  return g_ascii_strdown (tag, strcspn (tag, "-_.@"));
}

gboolean
speech_model_supports (const SpeechModel *model, const char *language)
{
  g_autofree char *wanted = primary (language);
  gboolean regional = strpbrk (language, "-_") != NULL;

  for (guint i = 0; model->languages[i]; i++)
    {
      g_autofree char *have = primary (model->languages[i]);

      /* a tag with a region on both sides must match whole; otherwise the language is enough */
      if (regional && strpbrk (model->languages[i], "-_"))
        {
          if (g_ascii_strcasecmp (model->languages[i], language) == 0)
            return TRUE;
        }
      else if (g_str_equal (have, wanted))
        return TRUE;
    }
  return FALSE;
}

SpeechModel *
speech_models_for (GPtrArray *models, const char *language)
{
  if (language && *language)
    {
      for (guint i = 0; i < models->len; i++)
        if (speech_model_supports (models->pdata[i], language))
          return models->pdata[i];
      return NULL;
    }
  if (models->len == 0)
    return NULL;
  /* "de_DE.UTF-8" is de */
  for (const char *const *locales = g_get_language_names (); *locales; locales++)
    {
      if (g_str_equal (*locales, "C"))
        continue;
      for (guint i = 0; i < models->len; i++)
        if (speech_model_supports (models->pdata[i], *locales))
          return models->pdata[i];
    }
  for (guint i = 0; i < models->len; i++)
    if (speech_model_supports (models->pdata[i], "en"))
      return models->pdata[i];
  return models->pdata[0];
}

SpeechModel *
speech_model_copy (const SpeechModel *model)
{
  return model_new (model->id, model->name, model->dir, model->kind, model->arch, model->features,
                    (const char *const *) model->languages);
}

void
speech_model_free (SpeechModel *model)
{
  if (!model)
    return;
  g_free (model->id);
  g_free (model->name);
  g_free (model->dir);
  g_strfreev (model->languages);
  g_free (model);
}
