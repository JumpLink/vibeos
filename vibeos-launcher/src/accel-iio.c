/* An IIO accelerometer read off the main loop (see accel-iio.h). The thread and its starter share the state, each with
 * a reference: whichever lets go last frees it, so stopping never waits for a read that may take long. */
#include "accel-iio.h"

#include <fcntl.h>
#include <unistd.h>

struct AccelIio {
  gint     refs;
  GMutex   lock;
  GCond    wake;
  char    *files[3];
  gint64   interval;        /* µs */
  bool     stop;
  bool     have;            /* the latest reading worked */
  double   g[3];
};

static void
accel_iio_unref (AccelIio *a)
{
  if (!g_atomic_int_dec_and_test (&a->refs))
    return;
  for (int i = 0; i < 3; i++)
    g_free (a->files[i]);
  g_mutex_clear (&a->lock);
  g_cond_clear (&a->wake);
  g_free (a);
}

static bool
read_axis (const char *file, double *v)
{
  char buf[32];
  int fd = open (file, O_RDONLY | O_CLOEXEC);
  if (fd < 0)
    return false;
  ssize_t n = read (fd, buf, sizeof buf - 1);
  close (fd);
  if (n <= 0)
    return false;
  buf[n] = '\0';
  *v = g_ascii_strtod (buf, NULL);
  return true;
}

static gpointer
reader (gpointer data)
{
  AccelIio *a = data;
  g_mutex_lock (&a->lock);
  while (!a->stop) {
    /* interval 0: no readings, the thread sleeps until a nonzero one is set (or stop) */
    while (!a->stop && a->interval <= 0)
      g_cond_wait (&a->wake, &a->lock);
    if (a->stop)
      break;
    gint64 start = g_get_monotonic_time ();
    g_mutex_unlock (&a->lock);
    double g[3];
    bool ok = read_axis (a->files[0], &g[0]) && read_axis (a->files[1], &g[1]) && read_axis (a->files[2], &g[2]);
    g_mutex_lock (&a->lock);
    a->have = ok;
    if (ok)
      for (int i = 0; i < 3; i++)
        a->g[i] = g[i];
    /* the interval is read again on each wake: a shorter one set meanwhile ends the wait */
    while (!a->stop && g_get_monotonic_time () < start + a->interval)
      g_cond_wait_until (&a->wake, &a->lock, start + a->interval);
  }
  g_mutex_unlock (&a->lock);
  accel_iio_unref (a);
  return NULL;
}

AccelIio *
accel_iio_start (char *const files[3], gint64 interval_us)
{
  AccelIio *a = g_new0 (AccelIio, 1);
  a->refs = 2;              /* the caller's and the thread's */
  g_mutex_init (&a->lock);
  g_cond_init (&a->wake);
  for (int i = 0; i < 3; i++)
    a->files[i] = g_strdup (files[i]);
  a->interval = interval_us;
  g_thread_unref (g_thread_new ("accel-iio", reader, a));
  return a;
}

void
accel_iio_set_interval (AccelIio *a, gint64 interval_us)
{
  g_mutex_lock (&a->lock);
  a->interval = interval_us;
  g_cond_signal (&a->wake);
  g_mutex_unlock (&a->lock);
}

bool
accel_iio_latest (AccelIio *a, double g[3])
{
  g_mutex_lock (&a->lock);
  bool have = a->have;
  if (have)
    for (int i = 0; i < 3; i++)
      g[i] = a->g[i];
  g_mutex_unlock (&a->lock);
  return have;
}

void
accel_iio_stop (AccelIio *a)
{
  if (!a)
    return;
  g_mutex_lock (&a->lock);
  a->stop = true;
  g_cond_signal (&a->wake);
  g_mutex_unlock (&a->lock);
  accel_iio_unref (a);
}
