#!/bin/sh
# desktop-mode.sh [CHASSIS [SHELL [VIBEOS_EXTENSION]]]: GNOME Shell in the atoll mode on a machine whose chassis says a
# computer (desktop by default, laptop with CHASSIS=laptop).
# The phone's parts (shell@atoll's PARTS that carry {phoneOnly: true}) are left out there, the rest runs, and the
# session starts unlocked: a computer's user logs in themselves.
#
# The chassis is a stand-in for systemd-hostnamed on the test's own system bus (CHASSIS in headless-shell.sh), so the
# shell is told what the machine is, as hostnamed tells it on a real one. desktop-mode.js, its automation script, checks
# that the phone's parts do not run, that the others do, and that the session starts unlocked.
#
# Everything the shell uses is the test's own (headless-shell.sh): it never touches a session that is running.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
pkg=$here/..
chassis=${1:-desktop}
shell=${2:-gnome-shell}
vibeos=$(cd "${3:-$pkg/../extension}" && pwd)
FAILS=0
ok() { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }

echo "a machine that says it is a computer ($chassis):"
. "$here/headless-shell.sh"
CHASSIS=$chassis
ATOLL_TEST_CHASSIS=$chassis
export CHASSIS ATOLL_TEST_CHASSIS
shell_setup
# a computer's session starts unlocked, so the mode does not ask for a locked startup (the phone's mode does)
printf '%s\n' '{"parentMode": "user", "enabledExtensions": ["shell@atoll"]}' > "$t/share/gnome-shell/modes/atoll.json"
shell_run "$here/desktop-mode.js"
shell_report
[ $FAILS -eq 0 ] && echo "all ok" || echo "$FAILS failed"
exit $FAILS
