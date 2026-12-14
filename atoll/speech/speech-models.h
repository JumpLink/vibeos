/* speech-models: the languages atoll-speech hears and the speech models installed for them.
 *
 * Adapted from VibeOS Dictate at 6f1972ca (apps/dictate/src/dictate-models.h), MIT, Copyright (c) 2026 pulpoff.
 * Changes: a model carries its identifier, name, features and languages as the D-Bus interface lists them; the
 * directories searched; the test model.
 *
 * A model is a directory, named as its recogniser names its downloads: Moonshine's tiny-streaming-en,
 * small-streaming-de, ...; Vosk's vosk-model-small-ru-0.22, or vosk-small-ru. They are looked for in
 * $ATOLL_SPEECH_MODEL_PATH (colon-separated), then in <dir>/atoll-speech/models for $XDG_DATA_HOME and every
 * directory of $XDG_DATA_DIRS, then in /usr/share/vibeos-dictate/models. A directory's language is the part of its
 * name that is a language's code, its recogniser what it holds. Where a language has several, the one used is the
 * first of: Moonshine's tiny, small, base and medium streaming models, then Vosk's; the earlier directory's before
 * the later. Its identifier is the directory's name. With ATOLL_SPEECH_TEST=1 a model "test" (speech-test.c) comes
 * first, and a directory test-<language> with a file test.model is a model of that recogniser. */
#pragma once

#include <glib.h>

G_BEGIN_DECLS

typedef enum {
  SPEECH_MOONSHINE,     /* punctuation and capitals of its own */
  SPEECH_VOSK,          /* lower case, no punctuation */
  SPEECH_TEST,          /* speech-test.c, for tests only */
} SpeechKind;

/* the interface's MODEL_FEATURE bits */
#define SPEECH_FEATURE_INTERIM      0x1
#define SPEECH_FEATURE_PUNCTUATION  0x2

typedef struct {
  char *id;             /* the directory's name; "test" */
  char *name;           /* for people: "Deutsch (Moonshine)" */
  char *dir;
  SpeechKind kind;
  guint arch;           /* Moonshine's model architecture (moonshine-api.h); 0 for the others */
  guint features;
  char **languages;     /* BCP 47, NULL-terminated */
} SpeechModel;

typedef struct {
  const char *code;     /* ISO 639-1: "de" */
  const char *name;     /* the language's name for itself: "Deutsch" */
} SpeechLanguage;

const SpeechLanguage *speech_language_lookup (const char *code);

/* the models whose recogniser can be loaded, in the order preferred: the test model, then one per language in the
 * order of the languages' names */
GPtrArray   *speech_models_installed (void);
/* the directories models are looked for in, existing or not (strings) */
GPtrArray   *speech_models_roots     (void);
/* the model, or NULL */
SpeechModel *speech_models_find      (GPtrArray *models, const char *id);
/* the first model that recognises `language` (BCP 47, "de-AT" is de); "": the one for the user's own language, else
 * English, else the first. NULL when none does. */
SpeechModel *speech_models_for       (GPtrArray *models, const char *language);
gboolean     speech_model_supports   (const SpeechModel *model, const char *language);
SpeechModel *speech_model_copy       (const SpeechModel *model);
void         speech_model_free       (SpeechModel *model);

G_DEFINE_AUTOPTR_CLEANUP_FUNC (SpeechModel, speech_model_free)

G_END_DECLS
