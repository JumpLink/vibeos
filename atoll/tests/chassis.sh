#!/bin/sh
# chassis.sh: shell-atoll/chassis.js, which asks hostname1 for the machine's chassis (chassis-test.js: the logic on gjs
# alone, with stand-ins for the system bus and the extension's own settings).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out=$(gjs -m "$here/chassis-test.js" 2>&1) || { echo "$out"; echo "failed"; exit 1; }
echo "$out"
