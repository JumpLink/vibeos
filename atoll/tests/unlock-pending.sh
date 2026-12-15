#!/bin/sh
# unlock-pending.sh [SHELL [VIBEOS_EXTENSION]]: the lock screen's prompt (AuthPrompt in GNOME Shell Mobile's
# gdm/authPrompt.js) keeps PAM's open question when the unlock dialog clears it, going back to the clock or deleting
# the whole PIN. It dropped the question's answer handler there, and every PIN after it threw "No pending request to
# complete": the 6T could not be unlocked until the session was unlocked from outside (atoll-mobile-shell +atoll10).
# unlock-pending.js says what is checked; it runs with a stand-in for the user verifier, without GDM.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
pkg=$here/..
shell=${1:-gnome-shell}
vibeos=$(cd "${2:-$pkg/../extension}" && pwd)
FAILS=0
echo "$("$shell" --version 2>/dev/null || echo "no $shell"), the unlock prompt keeps the PAM question across clear():"
. "$here/headless-shell.sh"
shell_setup
shell_run "$here/unlock-pending.js"
shell_report
[ $FAILS -eq 0 ] && echo "all ok" || echo "$FAILS failed"
exit $FAILS
