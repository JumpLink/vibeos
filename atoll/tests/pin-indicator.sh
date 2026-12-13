#!/bin/sh
# pin-indicator.sh [SHELL [VIBEOS_EXTENSION]]: the lock screen's PIN dots (PinEntryIndicator in GNOME Shell Mobile's
# gdm/authPrompt.js) stop their loading animation when they are destroyed. The unlock dialog destroys them once the
# PIN is accepted, while the dots still bounce; the animation's timeout then found no dots and threw
# ("digit is null", once at every unlock on the 6T with atoll-mobile-shell +atoll7). pin-indicator.js says what is
# checked.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
pkg=$here/..
shell=${1:-gnome-shell}
vibeos=$(cd "${2:-$pkg/../extension}" && pwd)
FAILS=0
echo "$("$shell" --version 2>/dev/null || echo "no $shell"), the PIN dots' loading animation:"
. "$here/headless-shell.sh"
shell_setup
shell_run "$here/pin-indicator.js"
shell_report
[ $FAILS -eq 0 ] && echo "all ok" || echo "$FAILS failed"
exit $FAILS
