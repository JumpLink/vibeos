#!/bin/sh
# rotation-turns.sh SOURCE_DIR: a phone's turns as the panel's transforms (turns.js), on a panel that is portrait in
# its natural orientation and on one that is landscape (the Nintendo Switch's), driven by rotation-turns.js. No shell,
# no device, no bus.
set -eu
src=$1
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "${t:?}"' EXIT
cp "$here/rotation-turns.js" "$src/turns.js" "$t/"
gjs -m "$t/rotation-turns.js"
