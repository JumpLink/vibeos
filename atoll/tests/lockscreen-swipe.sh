#!/bin/sh
# lockscreen-swipe.sh [SHELL [VIBEOS_EXTENSION]]: on GNOME Shell Mobile's lock screen a swipe up brings up the PIN
# prompt wherever it begins, on the notifications too. St.ScrollView's own touch scrolling took every vertical swipe
# that began on the notification list, so only the "Swipe up" hint below it unlocked. lockscreen-swipe.js says what is
# checked.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
pkg=$here/..
shell=${1:-gnome-shell}
vibeos=$(cd "${2:-$pkg/../extension}" && pwd)
FAILS=0
echo "$("$shell" --version 2>/dev/null || echo "no $shell"), a swipe up anywhere on the lock screen brings up the prompt:"
. "$here/headless-shell.sh"
shell_setup
shell_run "$here/lockscreen-swipe.js"
shell_report
[ $FAILS -eq 0 ] && echo "all ok" || echo "$FAILS failed"
exit $FAILS
