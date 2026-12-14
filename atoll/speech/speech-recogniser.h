/* speech-recogniser: the speech recognisers atoll-speech runs, behind one interface, driven by atoll-speech.c.
 *
 * From VibeOS Dictate at 6f1972ca (apps/dictate/src/dictate-recogniser.h), MIT, Copyright (c) 2026 pulpoff.
 * Renamed (dictate -> speech), the library lookup moved to speech-library.c, a test recogniser added.
 *
 * Neither real one is part of Atoll's own code. Each is a library loaded at run time (speech-library.c), once, and
 * kept: Moonshine's (speech-moonshine.c) and Vosk's (speech-vosk.c). Their models are found by speech-models.c. Each
 * stream is used by one thread at a time; the service serialises the calls on one loaded model. */
#pragma once

#include "speech-models.h"

G_BEGIN_DECLS

#define SPEECH_RATE 16000       /* the samples' rate */

typedef struct _SpeechRecogniser SpeechRecogniser;      /* a model, loaded */
typedef struct _SpeechStream SpeechStream;              /* a stretch of speech, being heard */

typedef struct {
  const char *name;     /* for the log */
  const char *package;  /* the Debian package with the library, for the user */
  /* the library is there to load */
  gboolean            (*installed) (void);
  /* the library loaded (the first time) and `model`; NULL with what went wrong, for the log */
  SpeechRecogniser *  (*load)      (const SpeechModel *model, char **error);
  void                (*unload)    (SpeechRecogniser *recogniser);
  SpeechStream *      (*begin)     (SpeechRecogniser *recogniser, char **error);
  /* `n` more samples of the speech (mono, -1..1). The sentences it finished since the last call go onto `finished`,
   * each a new string, trimmed and not empty; *partial is set to a new string, the one being spoken as heard so far
   * ("" for none). */
  void                (*hear)      (SpeechStream *stream, const float *samples, guint n, GPtrArray *finished,
                                    char **partial);
  /* the speech is over: its last sentences onto `finished`, and the stream freed */
  void                (*end)       (SpeechStream *stream, GPtrArray *finished);
} SpeechRecogniserClass;

extern const SpeechRecogniserClass speech_moonshine;
extern const SpeechRecogniserClass speech_vosk;
extern const SpeechRecogniserClass speech_test;

static inline const SpeechRecogniserClass *
speech_recogniser_class (SpeechKind kind)
{
  switch (kind)
    {
    case SPEECH_VOSK:
      return &speech_vosk;
    case SPEECH_TEST:
      return &speech_test;
    case SPEECH_MOONSHINE:
    default:
      return &speech_moonshine;
    }
}

/* library: "libvosk.so", the path from the first of the library directories (speech-library.c) that has it, else
 * library itself, for dlopen's search */
char     *speech_library_path      (const char *library);
gboolean  speech_library_installed (const char *library);

G_END_DECLS
