/* The test recogniser (model "test", on only with ATOLL_SPEECH_TEST=1): it hears no words, only sound. A stream that
 * got any non-silent audio has the interim text "eins…", and when it ends the final text "wort N", N the number of
 * streams this thread began so far (the service begins one per turn, on one thread per recognition), so a test knows
 * the text without a model or a library. */
#include "speech-recogniser.h"

#include <math.h>

#define LOUD 0.02f      /* a sample at least this far from zero is sound */

struct _SpeechRecogniser {
  int unused;
};

struct _SpeechStream {
  gboolean heard;
  guint number;
};

static __thread guint began;

static gboolean
installed (void)
{
  return TRUE;
}

static SpeechRecogniser *
load (const SpeechModel *model, char **error)
{
  return g_new0 (SpeechRecogniser, 1);
}

static void
unload (SpeechRecogniser *recogniser)
{
  g_free (recogniser);
}

static SpeechStream *
begin (SpeechRecogniser *recogniser, char **error)
{
  SpeechStream *self = g_new0 (SpeechStream, 1);

  self->number = ++began;
  return self;
}

static void
hear (SpeechStream *self, const float *samples, guint n, GPtrArray *finished, char **partial)
{
  for (guint i = 0; i < n && !self->heard; i++)
    if (fabsf (samples[i]) >= LOUD)
      self->heard = TRUE;
  *partial = g_strdup (self->heard ? "eins…" : "");
}

static void
end (SpeechStream *self, GPtrArray *finished)
{
  if (self->heard)
    g_ptr_array_add (finished, g_strdup_printf ("wort %u", self->number));
  g_free (self);
}

const SpeechRecogniserClass speech_test = {
  .name = "Test",
  .package = "atoll-speech",
  .installed = installed,
  .load = load,
  .unload = unload,
  .begin = begin,
  .hear = hear,
  .end = end,
};
