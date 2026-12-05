#!/bin/sh
# rotation-tag.sh SOURCE_DIR: a window's own orientation (rotation.js: its toplevel tag, "vibeos-orientation:landscape"
# or ":portrait", read before its app's X-Phone-Orientation and followed as it changes; a mutter without tags reads
# the desktop file alone), driven by rotation-tag.js on copies of rotation.js whose GNOME Shell imports are its own
# stand-ins: with a MetaWindow that has get_tag, and one without. GLib and Gio are real; the panel is not turned (the
# holds are recorded) and no window is real. The turn of the phone is read from a stand-in iio-sensor-proxy on a bus
# of the test's own (dbus-run-session, as the system bus). Each copy reads its own /proc/self/maps: the libmutter it
# runs on, in a fake PREFIX/lib whose PREFIX/share/vibeos/mutter-patches (image/mutter-patches-marker.sh's list) has
# 0007 (tags, old), is missing (nolist), lists 0001-0006 (no0007) or another 0007 (other0007); or has 0007 for a
# library replaced on disk since it was loaded (replaced).
set -eu
src=$1
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "${t:?}"' EXIT
cp "$here/rotation-tag.js" "$here/rotation-tag-stand-ins.js" "$src/service.js" "$src/turns.js" "$t/"
# the mutter builds' lists (image/mutter-patches-marker.sh) as they come out of patches/mutter, and older ones
six='0001-clutter-blur-keep-the-blur-s-buffers-for-the-next-frame.patch
0002-monitor-manager-let-the-compositor-keep-the-outputs-on.patch
0003-monitor-allow-a-phone-s-logical-size.patch
0004-orientation-manager-export-the-tracking-inhibit.patch
0005-window-actor-wayland-sync-again-when-a-surface-changes-size.patch
0006-window-a-maximized-window-leaving-fullscreen-fits-the-work-area-as-it-is-now.patch'
seven="$six
0007-wayland-a-toplevel-tag-for-a-toplevel-without-a-window-is-ignored.patch"
list() {	# PREFIX LIST
	mkdir -p "$t/$1/share/vibeos" "$t/$1/lib"
	printf '%s\n' "$2" > "$t/$1/share/vibeos/mutter-patches"
}
list mobile "$seven"
list six "$six"
list other "$six
0007-another-fix.patch"
mkdir -p "$t/bare/lib"
# a process's maps: the shell, an anonymous mapping, mutter's clutter (from the prefix with 0007: it does not count),
# libmutter
maps() {	# NAME PREFIX [SUFFIX]
	printf '%s\n' "aaaac0de0000-aaaac0df0000 r-xp 00000000 b3:02 1001                       $t/$2/bin/gnome-shell" \
		"ffff80000000-ffff80021000 rw-p 00000000 00:00 0 " \
		"ffff89e00000-ffff8a000000 r-xp 00000000 b3:02 1002                       $t/mobile/lib/mutter-51/libmutter-clutter-51.so.0" \
		"ffff8a200000-ffff8a400000 r-xp 00000000 b3:02 1003                       $t/$2/lib/libmutter-51.so.0.0.0${3:-}" \
		"ffff8a400000-ffff8a410000 r--p 00200000 b3:02 1003                       $t/$2/lib/libmutter-51.so.0.0.0${3:-}" > "$t/maps-$1"
}
maps tags mobile; maps old mobile; maps nolist bare; maps no0007 six; maps other0007 other; maps replaced mobile ' (deleted)'
for c in tags:tags old:old nolist:tags no0007:tags other0007:tags replaced:tags; do
	v=${c%%:*} m=${c#*:}
	sed -E -e "s#'gi://Meta'#'./gi-Meta-$m.js'#" -e "s#'gi://Shell'#'./gi-Shell.js'#" \
	    -e "s#'gi://GIRepository\?version=3.0'#'./gi-GIRepository.js'#" \
	    -e "s#'resource:///org/gnome/shell/ui/main.js'#'./main.js'#" \
	    -e "s#^const MAPS = '/proc/self/maps';\$#const MAPS = '$t/maps-$v';#" "$src/rotation.js" > "$t/rotation-$v.js"
	grep -q "^const MAPS = '$t/maps-$v';\$" "$t/rotation-$v.js" || { echo "rotation.js: no MAPS to point at the test's" >&2; exit 1; }
done
for m in tags old; do
	printf "import {meta} from './rotation-tag-stand-ins.js';\nexport default meta('%s');\n" "$m" > "$t/gi-Meta-$m.js"
done
printf "import {Shell as m} from './rotation-tag-stand-ins.js';\nexport default m;\n" > "$t/gi-Shell.js"
printf "import {Main} from './rotation-tag-stand-ins.js';\nexport const {layoutManager} = Main;\n" > "$t/main.js"
printf "export const TABLET = false;\n" > "$t/units.js"
# a turn's picture (turn.js) is the stage's, and the test turns no panel: the turn itself, nothing over it
printf "export const coveredTurn = apply => apply();\nexport function dropCover() {}\n" > "$t/turn.js"
# the tracking inhibit is looked up as the rule is made, which the test does not do (a desk may lack the typelib)
printf "export default {Repository: {dup_default: () => null}};\n" > "$t/gi-GIRepository.js"
# the system bus is the test's own (iio-sensor-proxy there is the test's), and so are the runtime directory and home
mkdir -m 700 "$t/run" "$t/home"
GIO_USE_VFS=local XDG_RUNTIME_DIR="$t/run" HOME="$t/home" XDG_CONFIG_HOME="$t/home/.config" \
	XDG_STATE_HOME="$t/home/.local/state" XDG_CACHE_HOME="$t/home/.cache" XDG_DATA_HOME="$t/home/.local/share" \
	dbus-run-session -- sh -c 'DBUS_SYSTEM_BUS_ADDRESS=$DBUS_SESSION_BUS_ADDRESS exec gjs -m "$1"' sh "$t/rotation-tag.js"
