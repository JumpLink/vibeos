#!/bin/sh
# screen-lock.sh: atoll-session's schema override turns GNOME's screen lock on, after a minute, over VibeOS's
# 90_vibeos (lock-enabled=false, a stand-in here), both compiled next to each other as libglib2.0's trigger compiles
# /usr/share/glib-2.0/schemas.
#
# screen-lock.sh [SCHEMAS]   SCHEMAS: where org.gnome.desktop.screensaver's schema is (/usr/share/glib-2.0/schemas)
set -eu

here=$(cd "$(dirname "$0")" && pwd)
schemas=${1:-/usr/share/glib-2.0/schemas}
FAILS=0
ok() { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT

cp "$schemas/org.gnome.desktop.screensaver.gschema.xml" "$schemas"/org.gnome.desktop.enums.xml "$t/"
cat >"$t/90_vibeos.gschema.override" <<'EOT'
[org.gnome.desktop.screensaver]
lock-enabled=false
EOT

echo "atoll screen lock"

get() { GSETTINGS_SCHEMA_DIR=$t GSETTINGS_BACKEND=memory gsettings get org.gnome.desktop.screensaver "$1"; }
want() { # KEY VALUE
	v=$(get "$1")
	if [ "$v" = "$2" ]; then ok "$1 = $2"; else fail "$1 = $v, not $2"; fi
}

glib-compile-schemas --strict "$t"
want lock-enabled false

cp "$here/../session/96_atoll-screen-lock.gschema.override" "$t/"
glib-compile-schemas --strict "$t" || fail "the override does not compile"
want lock-enabled true
want lock-delay "uint32 60"

[ "$FAILS" -eq 0 ] && echo "all ok" || { echo "$FAILS FAILED"; exit 1; }
