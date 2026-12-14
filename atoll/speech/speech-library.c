/* speech-library: where the recognisers' libraries are.
 *
 * From VibeOS Dictate at 6f1972ca (apps/dictate/src/dictate-engine.c, dictate_library_path and
 * dictate_library_installed), MIT, Copyright (c) 2026 pulpoff. Changed: more than one directory.
 *
 * Searched in this order: $ATOLL_SPEECH_LIBRARY_PATH (colon-separated), <libdir>/atoll-speech (PKGLIBDIR, meson's
 * libdir, so /app/lib/atoll-speech in a Flatpak), /usr/lib/vibeos-dictate (VibeOS Dictate's 0.1.8 packages), then
 * dlopen's own search. */
#include "config.h"
#include "speech-recogniser.h"

#include <dlfcn.h>

static char *
in_dir (const char *dir, const char *library)
{
  char *path = g_build_filename (dir, library, NULL);

  if (g_file_test (path, G_FILE_TEST_EXISTS))
    return path;
  g_free (path);
  return NULL;
}

char *
speech_library_path (const char *library)
{
  const char *own = g_getenv ("ATOLL_SPEECH_LIBRARY_PATH");
  char *path;

  if (own)
    {
      g_auto (GStrv) dirs = g_strsplit (own, ":", -1);

      for (guint i = 0; dirs[i]; i++)
        if (*dirs[i] && (path = in_dir (dirs[i], library)))
          return path;
    }
  if ((path = in_dir (PKGLIBDIR, library)) || (path = in_dir ("/usr/lib/vibeos-dictate", library)))
    return path;
  return g_strdup (library);
}

gboolean
speech_library_installed (const char *library)
{
  g_autofree char *path = speech_library_path (library);
  void *handle;

  if (g_path_is_absolute (path))
    return TRUE;
  /* in the system's path, if anywhere: there is nothing to look for but loading it */
  handle = dlopen (path, RTLD_LAZY | RTLD_LOCAL);
  if (handle)
    dlclose (handle);
  return handle != NULL;
}
