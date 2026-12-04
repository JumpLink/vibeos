/* The IIO accelerometer's reader (accel-iio.c): the readings come from its thread, a new one is picked up, a missing
 * file reads as no reading, and stopping does not wait out the interval. */
#include "accel-iio.h"

#include <glib.h>
#include <glib/gstdio.h>

typedef struct {
  char *dir;
  char *files[3];
} Axes;

static void
axes_write (Axes *a, int x, int y, int z)
{
  int v[3] = { x, y, z };
  for (int i = 0; i < 3; i++) {
    g_autofree char *s = g_strdup_printf ("%d\n", v[i]);
    g_assert_true (g_file_set_contents (a->files[i], s, -1, NULL));
  }
}

static Axes *
axes_new (void)
{
  Axes *a = g_new0 (Axes, 1);
  a->dir = g_dir_make_tmp ("test-accel-iio-XXXXXX", NULL);
  g_assert_nonnull (a->dir);
  const char *names[] = { "in_accel_x_raw", "in_accel_y_raw", "in_accel_z_raw" };
  for (int i = 0; i < 3; i++)
    a->files[i] = g_build_filename (a->dir, names[i], NULL);
  return a;
}

static void
axes_free (Axes *a)
{
  for (int i = 0; i < 3; i++) {
    g_unlink (a->files[i]);
    g_free (a->files[i]);
  }
  g_rmdir (a->dir);
  g_free (a->dir);
  g_free (a);
}

/* waits up to a second for the reader's latest to be x y z */
static bool
wait_for (AccelIio *r, double x, double y, double z)
{
  gint64 until = g_get_monotonic_time () + G_USEC_PER_SEC;
  while (g_get_monotonic_time () < until) {
    double g[3];
    if (accel_iio_latest (r, g) && g[0] == x && g[1] == y && g[2] == z)
      return true;
    g_usleep (1000);
  }
  return false;
}

static void
test_reads (void)
{
  Axes *a = axes_new ();
  axes_write (a, 10, -20, 30);
  AccelIio *r = accel_iio_start (a->files, 1000);
  g_assert_true (wait_for (r, 10, -20, 30));
  axes_write (a, -1, 2, -3);
  g_assert_true (wait_for (r, -1, 2, -3));
  accel_iio_stop (r);
  axes_free (a);
}

static void
test_missing (void)
{
  Axes *a = axes_new ();
  AccelIio *r = accel_iio_start (a->files, 1000);
  g_usleep (20000);
  double g[3];
  g_assert_false (accel_iio_latest (r, g));
  axes_write (a, 1, 2, 3);
  g_assert_true (wait_for (r, 1, 2, 3));
  accel_iio_stop (r);
  axes_free (a);
}

/* a long interval cut short: the next reading comes at once, not after the hour */
#define HOUR_US ((gint64) 3600 * G_USEC_PER_SEC)

static void
test_interval (void)
{
  Axes *a = axes_new ();
  axes_write (a, 1, 1, 1);
  AccelIio *r = accel_iio_start (a->files, HOUR_US);
  g_assert_true (wait_for (r, 1, 1, 1));
  axes_write (a, 2, 2, 2);
  g_usleep (50000);
  double g[3];
  g_assert_true (accel_iio_latest (r, g));
  g_assert_cmpfloat (g[0], ==, 1);        /* still waiting out the hour */
  accel_iio_set_interval (r, 1000);
  g_assert_true (wait_for (r, 2, 2, 2));
  gint64 t = g_get_monotonic_time ();
  accel_iio_set_interval (r, HOUR_US);
  accel_iio_stop (r);
  g_assert_cmpint (g_get_monotonic_time () - t, <, G_USEC_PER_SEC / 10);
  axes_free (a);
}

/* interval 0 pauses: no reading for as long as it stands, one at once when an interval is set again, and stopping
 * a paused reader does not wait */
static void
test_pause (void)
{
  Axes *a = axes_new ();
  axes_write (a, 1, 1, 1);
  AccelIio *r = accel_iio_start (a->files, 1000);
  g_assert_true (wait_for (r, 1, 1, 1));
  accel_iio_set_interval (r, 0);
  g_usleep (50000);                       /* a reading under way may still land */
  axes_write (a, 2, 2, 2);
  g_usleep (200000);
  double g[3];
  g_assert_true (accel_iio_latest (r, g));
  g_assert_cmpfloat (g[0], ==, 1);        /* paused: the new values are not read */
  accel_iio_set_interval (r, 1000);
  g_assert_true (wait_for (r, 2, 2, 2));
  accel_iio_set_interval (r, 0);
  gint64 t = g_get_monotonic_time ();
  accel_iio_stop (r);
  g_assert_cmpint (g_get_monotonic_time () - t, <, G_USEC_PER_SEC / 10);
  axes_free (a);
}

int
main (int argc, char **argv)
{
  g_test_init (&argc, &argv, NULL);
  g_test_add_func ("/accel-iio/reads", test_reads);
  g_test_add_func ("/accel-iio/missing", test_missing);
  g_test_add_func ("/accel-iio/interval", test_interval);
  g_test_add_func ("/accel-iio/pause", test_pause);
  return g_test_run ();
}
