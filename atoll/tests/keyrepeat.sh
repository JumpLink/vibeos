#!/bin/sh
# keyrepeat.sh: shell-atoll/keyrepeat.js, which keys are held down (keyrepeat-test.js: gjs alone, with stand-ins for
# the stage, the clock and mutter's autorepeat settings). Not checked here: the keys in a running shell, mutter's
# autorepeat itself, and a key whose release never reached the shell (a phone measurement).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out=$(gjs -m "$here/keyrepeat-test.js" 2>&1) || { echo "$out"; echo "failed"; exit 1; }
echo "$out"
