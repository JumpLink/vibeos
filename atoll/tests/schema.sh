#!/bin/sh
# schema.sh [SCHEMAS_DIR]: shell@atoll's GSettings schema (schemas/org.gnome.shell.extensions.atoll.gschema.xml)
# compiles strictly, and both keys are booleans that default to true. gnome-shell-extension-atoll installs it into
# /usr/share/glib-2.0/schemas, where libglib2.0's trigger compiles it with the others.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
dir=${1:-$here/../schemas}
FAILS=0
ok() { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
cp "$dir"/org.gnome.shell.extensions.atoll.gschema.xml "$t/"
glib-compile-schemas --strict "$t" && ok "the schema compiles (--strict)" || fail "the schema does not compile"
for key in suggest-rotation word-suggestions; do
	v=$(GSETTINGS_BACKEND=memory GSETTINGS_SCHEMA_DIR="$t" gsettings get org.gnome.shell.extensions.atoll "$key" 2>&1) || true
	[ "$v" = true ] && ok "$key defaults to true" || fail "$key: $v"
	r=$(GSETTINGS_BACKEND=memory GSETTINGS_SCHEMA_DIR="$t" gsettings range org.gnome.shell.extensions.atoll "$key" 2>&1) || true
	[ "$r" = "type b" ] && ok "$key is a boolean" || fail "$key range: $r"
done
# the chassis: what the machine is taken to be. 'auto' asks hostname1, the others say it
v=$(GSETTINGS_BACKEND=memory GSETTINGS_SCHEMA_DIR="$t" gsettings get org.gnome.shell.extensions.atoll chassis 2>&1) || true
[ "$v" = "'auto'" ] && ok "chassis defaults to 'auto'" || fail "chassis: $v"
r=$(GSETTINGS_BACKEND=memory GSETTINGS_SCHEMA_DIR="$t" gsettings range org.gnome.shell.extensions.atoll chassis 2>&1) || true
echo "$r" | grep -q "^'auto'$" && echo "$r" | grep -q "^'handset'$" && echo "$r" | grep -q "^'desktop'$" &&
	echo "$r" | grep -q "^'laptop'$" && ok "chassis offers auto, handset, desktop and laptop" ||
	fail "chassis range: $r"
[ $FAILS -eq 0 ] && echo "all ok" || echo "$FAILS failed"
exit $FAILS
