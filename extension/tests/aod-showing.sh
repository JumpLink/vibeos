#!/bin/sh
# aod-showing.sh SOURCE_DIR: the AOD and its panel (aod.js) on fake /sys/bus/mipi-dsi trees: which panel gets the
# panel's own clock and which the time drawn by the shell, and that time put into the panel's low power mode; and
# vibeos.Shell AodShowing (service.js, from power.js's state) and AodInterval (vibeos.Shell aod-interval, Settings'
# choice), which the sleep daemon reads before each sleep, that a KeyboardMotion is sent on the bus, and that
# HandleKeyboard's claim lasts until its caller gives it back or leaves the bus, on a bus of the test's own; and power.js's AOD on a charger only, for a panel without a low power mode. GNOME Shell's modules
# are stand-ins, GLib, Gio and GObject are real; no device, no shell.
set -eu
src=$1
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "${t:?}"' EXIT
mkdir -p "$t/p/keyboard" "$t/a" "$t/sys/bus/mipi-dsi/devices" "$t/sys/bus/i2c/devices"
cp "$here/aod-showing.js" "$t/"

# p/: power.js and service.js, with power-keys.sh's stand-ins and a few more of service.js's
cp "$here/mock/shell.js" "$t/p/"
sh "$here/mock/modules.sh" "$t/p"
for f in power.js service.js keyrepeat.js; do
	sed -E -e "s#'gi://(Clutter|Meta|Shell|St)'#'./gi-\1.js'#" \
	    -e "s#'resource:///org/gnome/shell/(ui|misc)/([a-z]+\.js)'#'./\2'#" "$src/$f" > "$t/p/$f"
done
cat > "$t/p/main.js" <<'EOF'
import {Main} from './shell.js';
export const {layoutManager, wm} = Main;
export const keyboard = {visible: false, connectObject() {}, disconnectObject() {}};
export const brightnessManager = {globalScale: null};
EOF
# GNOME Shell's EventEmitter (misc/signals.js), as far as service.js uses one: connect, disconnect, emit
cat > "$t/p/signals.js" <<'EOF'
export class EventEmitter {
    connect(name, fn) {
        this._handlers ??= new Map();
        this._lastId = (this._lastId ?? 0) + 1;
        this._handlers.set(this._lastId, {name, fn});
        return this._lastId;
    }

    disconnect(id) {
        if (!this._handlers?.delete(id))
            throw new Error(`no handler ${id}`);
    }

    emit(name, ...args) {
        for (const h of [...(this._handlers?.values() ?? [])].filter(x => x.name === name))
            h.fn(this, ...args);
    }

    get handlerCount() {
        return this._handlers?.size ?? 0;
    }
}
EOF
# (keyboardClaimChanged keeps what it was told, for the claims' test)
printf "export const dismissKeyboard = () => {};\nexport const keyboardOverlays = () => false;\nexport const claimsChanged = [];\nexport const keyboardClaimChanged = id => claimsChanged.push(id);\n" \
	> "$t/p/keyboard/keyboard.js"
# an app's claim of the keys (keyboard/claims.js) is the real one: it needs nothing of the shell
cp "$src/keyboard/claims.js" "$t/p/keyboard/"
# the keyboard's slides (keyboard/motion.js, its own test keyboard-overlay.sh): the service's announce kept, for the
# test to announce one on the bus
printf "export class KeyboardMotion {\n    constructor(announce) {\n        KeyboardMotion.announce = announce;\n    }\n\n    destroy() {}\n}\n" \
	> "$t/p/keyboard/motion.js"
printf "export class LaunchTransition {\n    cancelSplash() {}\n    destroy() {}\n}\n" > "$t/p/launch.js"
printf "export const isAppWindow = () => false;\n" > "$t/p/appwindows.js"
printf "export class Navigation {\n    setKeyguard() {}\n    destroy() {}\n}\n" > "$t/p/navigation.js"
# (service.js's Settings imports, since its app-info launch: none of them runs here)
printf "export const setExpectWindow = () => {};\nexport const openAppInfo = () => {};\nexport const settingsApp = () => null;\n" \
	> "$t/p/settings.js"
# q/: the same on a tablet (units.js TABLET), for power.js's wake floor
cp -R "$t/p" "$t/q"
sed -i 's/TABLET = false/TABLET = true/' "$t/q/units.js"
grep -q 'TABLET = true' "$t/q/units.js" || { echo "aod-showing.sh: no TABLET in units.js" >&2; exit 1; }

# a/: aod.js, its panels under the test's own /sys
sed -E -e "s#'gi://(Clutter|GnomeDesktop|St)'#'./gi-\1.js'#" \
    -e "s#'resource:///org/gnome/shell/ui/main\.js'#'./main.js'#" \
    -e "s#'/sys/bus/(mipi-dsi|i2c)/devices'#'$t/sys/bus/\1/devices'#" \
    "$src/aod.js" > "$t/a/aod.js"
grep -q "'$t/sys/bus/mipi-dsi/devices'" "$t/a/aod.js" && grep -q "'$t/sys/bus/i2c/devices'" "$t/a/aod.js" ||
	{ echo "aod-showing.sh: aod.js's sysfs paths were not moved" >&2; exit 1; }
printf "export default {ActorAlign: {}, Orientation: {}};\n" > "$t/a/gi-Clutter.js"
printf "export default {WallClock: class {}};\n" > "$t/a/gi-GnomeDesktop.js"
# aod.js's classes are GObject ones: their parents must be too
cat > "$t/a/gi-St.js" <<'EOF'
import GObject from 'gi://GObject';
export default {BoxLayout: GObject.registerClass(class BoxLayout extends GObject.Object {})};
EOF
printf "export const messageTray = {getSources: () => []};\nexport const layoutManager = {};\n" \
	> "$t/a/main.js"
cat > "$t/a/icons.js" <<'EOF'
import GObject from 'gi://GObject';
export const Canvas = GObject.registerClass(class Canvas extends GObject.Object {});
EOF
printf "export const DATE_LONG = 0;\nexport const formatDate = () => '';\nexport const formatPercent = () => '';\n" \
	> "$t/a/l10n.js"
printf "export const chargingText = () => '';\n" > "$t/a/state.js"
printf "export const notificationIcon = () => null;\n" > "$t/a/statusbar.js"
printf "export const px = v => v;\nexport const screenPixels = () => {};\nexport const SCALE = 1;\n" > "$t/a/units.js"

# vibeos.Shell's schema, for aod-interval, in memory
mkdir "$t/schemas"
cp "$src/../vibeos-launcher/data/vibeos.Shell.gschema.xml" "$t/schemas/"
glib-compile-schemas "$t/schemas"

# nothing of the session's: no GVFS daemon on the test's bus, the runtime directory the test's own
mkdir -m 700 "$t/run"
GIO_USE_VFS=local XDG_RUNTIME_DIR="$t/run" AOD_TEST_SYS="$t/sys" GSETTINGS_BACKEND=memory 	GSETTINGS_SCHEMA_DIR="$t/schemas" dbus-run-session -- gjs -m "$t/aod-showing.js"
