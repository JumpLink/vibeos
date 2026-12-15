#!/bin/sh
# lock-keeps-extension.sh [SHELL [VIBEOS_EXTENSION]]: GNOME Shell Mobile keeps the atoll mode's extensions while the
# screen is locked (ui/sessionMode.js, the unlock-dialog mode), so shell@atoll, which names unlock-dialog in its
# session-modes, is not disabled at every lock and enabled anew at every unlock. lock-keeps-extension.js says what is
# checked.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
pkg=$here/..
shell=${1:-gnome-shell}
vibeos=$(cd "${2:-$pkg/../extension}" && pwd)
FAILS=0
echo "$("$shell" --version 2>/dev/null || echo "no $shell"), shell@atoll stays enabled on the lock screen:"
. "$here/headless-shell.sh"
shell_setup
shell_run "$here/lock-keeps-extension.js"
shell_report
[ $FAILS -eq 0 ] && echo "all ok" || echo "$FAILS failed"
exit $FAILS
