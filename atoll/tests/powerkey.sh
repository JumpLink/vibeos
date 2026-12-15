#!/bin/sh
# powerkey.sh: shell-atoll/powerkey.js, the power key on a dark screen (powerkey-test.js: gjs alone, with stand-ins for
# the panel, the clock and the power key). Not checked here: the key in a running shell, gsd-media-keys and gsd-power
# themselves, and a phone that wakes with one press (a phone measurement).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out=$(gjs -m "$here/powerkey-test.js" 2>&1) || { echo "$out"; echo "failed"; exit 1; }
echo "$out"
