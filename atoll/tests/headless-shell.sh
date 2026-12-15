# headless-shell.sh, sourced by the tests that run a headless GNOME Shell of their own in the atoll mode
# (session-mode.sh, gestures.sh). The caller sets shell (the gnome-shell to run), vibeos (VibeOS's extension) and pkg
# (atoll/), then calls shell_setup and shell_run SCRIPT. Everything the shell uses is the test's own: a session bus and
# a system bus with a stand-in for GDM (session-mode-gdm.js), the runtime directory, HOME and XDG directories in $t,
# settings in memory. It never touches a session that is running. SHELL_MONITOR is the virtual monitor (1080x2340, the
# 6T's panel, by default); CHASSIS, if set, the chassis a stand-in for systemd-hostnamed reports.
#
#   shell_setup             $t with the mode file, shell@atoll and shell@vibeos (installed next to each other, as on
#                           the phone), VibeOS's settings schemas, the system bus and the GDM stand-in
#   shell_run SCRIPT [CMD]  the shell with SCRIPT (copied to $t) as its automation script; CMD, if given, runs on the
#                           shell's session bus before the shell starts (a shell snippet, may start background jobs)
#   shell_report            the automation script's TEST lines; fails unless it said ALL PASSED
# ATOLL_TEST_CHASSIS, if set, is handed to the shell in its own environment: the chassis the test set (the shell runs
# under env -i, so it gets nothing else).
t=
bus=
gdm=
shell_setup() {
	command -v "$shell" >/dev/null || { echo "no $shell"; exit 1; }
	# GNOME Shell has a lock screen only on a systemd system (LoginManager.canLock()); in a container: mkdir it
	[ -d /run/systemd/seats ] || { echo "no /run/systemd/seats: GNOME Shell would have no lock screen to start on"; exit 1; }
	t=$(mktemp -d) || exit 1
	trap 'set +e; [ -z "$gdm" ] || kill "$gdm" 2>/dev/null; [ -z "$bus" ] || kill "$bus" 2>/dev/null; rm -rf "${t:?}"' EXIT
	mkdir "$t/home" "$t/data" "$t/config" "$t/cache" "$t/schemas" "$t/bin"
	mkdir -p "$t/share/gnome-shell/modes" "$t/share/gnome-shell/extensions"
	mkdir -m 700 "$t/run"
	cp "$pkg/session/atoll.json" "$t/share/gnome-shell/modes/"
	cp -r "$pkg/shell-atoll" "$t/share/gnome-shell/extensions/shell@atoll"
	cp -r "$vibeos" "$t/share/gnome-shell/extensions/shell@vibeos"
	# VibeOS's modules read libvibeos's settings (vibeos.Interface, vibeos.Shell)
	[ -d "$vibeos/../libvibeos/data" ] && cp "$vibeos"/../libvibeos/data/*.gschema.xml "$t/schemas/" 2>/dev/null || true
	cp "$pkg/schemas/"*.gschema.xml "$t/schemas/"
	glib-compile-schemas "$t/schemas"
	cp "$pkg/tests/session-mode-gdm.js" "$t/"
	dbus-daemon --session --address="unix:path=$t/run/system_bus" --nofork --nopidfile > /dev/null 2>&1 &
	bus=$!
	i=0
	until [ -S "$t/run/system_bus" ]; do
		i=$((i + 1))
		[ $i -lt 300 ] || { echo "no system bus" >&2; exit 1; }
		sleep 0.1
	done
	DBUS_SYSTEM_BUS_ADDRESS="unix:path=$t/run/system_bus" CHASSIS=${CHASSIS:-} gjs -m "$t/session-mode-gdm.js" > "$t/gdm.log" 2>&1 &
	gdm=$!
	i=0
	until grep -q ready "$t/gdm.log"; do
		i=$((i + 1))
		[ $i -lt 300 ] && kill -0 "$gdm" 2>/dev/null || { echo "no GDM stand-in: $(cat "$t/gdm.log")" >&2; exit 1; }
		sleep 0.1
	done
}

shell_run() {
	cp "$1" "$t/"
	printf '%s\nexec "$@"\n' "${2:-}" > "$t/start.sh"
	env -i PATH=/usr/bin:/bin HOME="$t/home" XDG_RUNTIME_DIR="$t/run" XDG_DATA_HOME="$t/data" \
		XDG_CONFIG_HOME="$t/config" XDG_CACHE_HOME="$t/cache" XDG_CURRENT_DESKTOP=GNOME XDG_DATA_DIRS="$t/share:/usr/local/share:/usr/share" \
		GSETTINGS_BACKEND=memory GSETTINGS_SCHEMA_DIR="$t/schemas${GSETTINGS_SCHEMA_DIR:+:$GSETTINGS_SCHEMA_DIR}" \
		LANG=C.UTF-8 NO_AT_BRIDGE=1 GTK_A11Y=none GIO_USE_VFS=local \
		${ATOLL_TEST_CHASSIS:+ATOLL_TEST_CHASSIS="$ATOLL_TEST_CHASSIS"} \
		DBUS_SYSTEM_BUS_ADDRESS="unix:path=$t/run/system_bus" \
		dbus-run-session -- sh "$t/start.sh" timeout -k 10 "${SHELL_TIMEOUT:-600}" "$shell" --headless --wayland \
		--no-x11 --mode=atoll --virtual-monitor "${SHELL_MONITOR:-1080x2340}" --automation-script "$t/$(basename "$1")" \
		> "$t/shell.log" 2>&1 || true
	i=0
	while mountpoint -q "$t/run/doc" 2>/dev/null && [ $i -lt 50 ]; do
		sleep 0.2
		i=$((i + 1))
	done
}

shell_report() {
	# console.log's lines carry GLib's prefix ("GNOME Shell-Message: <time>: ")
	sed -n 's/.*: TEST /  /p' "$t/shell.log"
	sed -n 's/.*\(Atoll: .*\)/  LOG \1/p' "$t/shell.log" | head -5
	grep -q ': TEST ALL PASSED$' "$t/shell.log" || {
		grep -A8 'JS ERROR\|Script failed' "$t/shell.log" || tail -30 "$t/shell.log"
		FAILS=$((FAILS + 1))
	}
}
