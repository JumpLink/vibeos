/* An IIO accelerometer read off the main loop. A raw read through sysfs can take long: st_lsm6dsx (the Nintendo
 * Switch's) switches the sensor on for each read and waits three output-data periods, 240 ms an axis at its 12.5 Hz
 * default. Read on the main loop, that held every frame, tap and swipe up. A thread takes the readings, one every
 * interval at most, and the main loop only picks up the latest. */
#pragma once

#include <glib.h>
#include <stdbool.h>

typedef struct AccelIio AccelIio;

/* files: the x, y and z raw readings' sysfs files; interval_us: the least time from one reading's start to the next's.
 * Readings start at once, in a thread of their own (0: paused from the start). */
AccelIio *accel_iio_start (char *const files[3], gint64 interval_us);
/* takes effect at once: a reading waiting out a longer interval is taken now if this one is up. 0 pauses: no reading is
 * taken (the thread sleeps) until a nonzero interval is set, which then takes one at once. */
void      accel_iio_set_interval (AccelIio *a, gint64 interval_us);
/* the latest reading; false before the first, or when the latest failed */
bool      accel_iio_latest (AccelIio *a, double g[3]);
/* Never waits: a read under way finishes in the thread, which then lets go of everything. NULL is fine. */
void      accel_iio_stop (AccelIio *a);
