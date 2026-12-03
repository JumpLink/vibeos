#!/bin/sh
# closebutton.sh SOURCE_DIR: closebutton.js (the × in the title bars) against the real vibeos.Interface schema, a
# stand-in of GNOME's button-layout schema and a stand-in seat, on a memory GSettings backend. Run twice: with the
# schema installed, and without it (an image that has no such key yet). No shell, no bus, no device.
set -eu
src=$1
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "${t:?}"' EXIT
cp "$src/closebutton.js" "$t/"
cp "$here/closebutton.js" "$t/test.js"
for dir in with without; do
	mkdir -p "$t/$dir"
	# gsettings-desktop-schemas' key, as it has it
	cat > "$t/$dir/org.gnome.desktop.wm.preferences.gschema.xml" <<'XML'
<schemalist><schema id="org.gnome.desktop.wm.preferences" path="/org/gnome/desktop/wm/preferences/">
  <key name="button-layout" type="s"><default>'appmenu:close'</default></key>
</schema></schemalist>
XML
done
cp "$src/../libvibeos/data/vibeos.Interface.gschema.xml" "$t/with/"
glib-compile-schemas "$t/with"
glib-compile-schemas "$t/without"
cd "$t"
GSETTINGS_SCHEMA_DIR="$t/with" GSETTINGS_BACKEND=memory GIO_USE_VFS=local gjs -m "$t/test.js"
GSETTINGS_SCHEMA_DIR="$t/without" GSETTINGS_BACKEND=memory GIO_USE_VFS=local VIBEOS_TEST_NO_SCHEMA=1 \
	gjs -m "$t/test.js"
