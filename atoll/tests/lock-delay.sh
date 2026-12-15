#!/bin/sh
# lock-delay.sh [SHELL [VIBEOS_EXTENSION]]: GNOME Shell Mobile's screen shield (ui/screenShield.js) waits for
# org.gnome.desktop.screensaver lock-delay when the system suspends, as it does when the session goes idle, and locks
# on waking when the delay is over. Before, a suspend (the power key) locked at once whatever the delay, and an idle
# lock that a suspend interrupted came only after the delay's awake time. lock-delay.js says what is checked.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
pkg=$here/..
shell=${1:-gnome-shell}
vibeos=$(cd "${2:-$pkg/../extension}" && pwd)
FAILS=0
echo "$("$shell" --version 2>/dev/null || echo "no $shell"), the screen locks after lock-delay, suspended or not:"
. "$here/headless-shell.sh"
shell_setup
shell_run "$here/lock-delay.js"
shell_report
[ $FAILS -eq 0 ] && echo "all ok" || echo "$FAILS failed"
exit $FAILS
