#!/bin/sh
# Vibe stays out of the atoll session's start: the drop-in on the unit that
# systemd's xdg-autostart generator makes of vibeos.Agent-login.desktop, with
# its condition run against a stub systemctl (no user manager on a build host
# or in a container).
#
# vibe-login.sh [DIR|PKG.deb]  the drop-in in DIR (session/ next to tests/ by
#                              default), or as the .deb installs it (unpacked
#                              with ar and tar, no dpkg needed)
set -eu

here=$(cd "$(dirname "$0")" && pwd)
FAILS=0
ok() { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }

src=${1:-$here/../session}

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT

# the generator's name for the entry: app-, the desktop ID with each dash as
# \x2d, @autostart.service (systemd-xdg-autostart-generator)
unit='app-vibeos.Agent\x2dlogin@autostart.service'

case $src in
*.deb)
	src=$(cd "$(dirname "$src")" && pwd)/$(basename "$src")
	root=$t/root
	mkdir "$root"
	(cd "$root" && m=$(ar t "$src" | grep '^data\.tar') && case $m in
		*.xz) ar p "$src" "$m" | tar -xJ ;;
		*.zst) ar p "$src" "$m" | zstd -dc | tar -x ;;
		*) ar p "$src" "$m" | tar -x ;;
		esac)
	dropin=$root/usr/lib/systemd/user/$unit.d/50-atoll.conf
	;;
*)
	dropin=$src/vibe-login.conf
	;;
esac

echo "Vibe at the session's start ($src)"

[ -f "$dropin" ] && ok "the drop-in is there ($unit.d)" || fail "no drop-in at $dropin"
grep -q 'gnome-session@atoll.target' "$dropin" 2>/dev/null &&
	ok "the drop-in asks for the atoll session" || fail "the drop-in does not name gnome-session@atoll.target"
cond=$(sed -n "s/^ExecCondition=\/bin\/sh -c '\(.*\)'$/\1/p" "$dropin" 2>/dev/null)
mkdir -p "$t/cond-bin"
skips() { printf '#!/bin/sh\necho %s\n' "$1" > "$t/cond-bin/systemctl"; chmod +x "$t/cond-bin/systemctl"
	! PATH="$t/cond-bin:$PATH" sh -c "$cond"; }
[ -n "$cond" ] && skips active && skips activating && skips reloading && ! skips inactive &&
	ok "the condition skips Vibe while the atoll target is active or activating, not in VibeOS's session" ||
	fail "the condition does not tell the atoll session apart"
[ $FAILS = 0 ] || { echo "$FAILS failed"; exit 1; }
