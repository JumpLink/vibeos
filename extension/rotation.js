// A phone turns its apps, not itself: the lock screen is portrait and so is the home screen (a launcher's "Allow home
// screen rotation" is off by default on a phone). A tablet turns everything: the lock screen, home and the drawer
// follow the sensor as its apps do (Launcher3 rotates its home screen on a tablet whatever its setting says), and
// "portrait" and "landscape" are its panel's natural shape or the other one, whichever that is (the Galaxy Tab S5e's
// panel is landscape at rotation 0). With GNOME's orientation lock
// (Android's auto-rotate) off, the panel follows the phone only while an app is in front; locked, at home or in the app
// drawer it is upright, and an app going away turns it back. An app opens the way the panel is now and turns when the
// phone is turned after that: the sensor's last reading may be older than the hold (the phone lay flat, or was
// turned while it was held), and applied as the app opened it turned an app started upright sideways (2026-11-17).
// An app can also have an orientation of its own, as an
// Android app's manifest gives it: X-Phone-Orientation=landscape in its desktop file (a game) keeps the panel sideways
// while it is in front, however the phone is held, or lies on the table; X-Phone-Orientation=portrait keeps it
// upright (an app laid out for portrait only). A window can ask the same for itself, at any time, with its toplevel
// tag (xdg-toplevel-tag-v1): "vibeos-orientation:landscape" or "vibeos-orientation:portrait", read before the desktop
// file and followed as it changes. Android apps' composer sets it on an Android app's window when the app asks Android
// for an orientation (YouTube's full-screen button), which nothing else tells the shell. As Android ends an app's
// request when the phone is turned, a tag holds the panel only until the next turn of the phone (its accelerometer's
// reading changes; the rule reads it itself, since mutter's tracking is held meanwhile): then the panel turns the way
// the phone is held and follows it, and that tag is spent until the window sets one again (the composer clears it
// once the panel has turned against it). The accelerometer is claimed for that only while the tagged window is in
// front with the screen on and unlocked: never for a window behind, a locked or dark phone, or a tag that has ended.
// The shell says it follows the tags (vibeos.Shell's OrientationTags, ORIENTATION_TAGS), and Android apps tag only a
// shell that does. It follows them only on a mutter that is safe from them: one whose list of VibeOS's patches, beside
// the libmutter the shell runs on, has 0007 (MUTTER_PATCHES). Mutter's orientation manager turns the panel with the
// accelerometer;
// while the panel is to stay upright or sideways its tracking is held and the panel set with a temporary monitor
// config, as mutter applies the sensor's own. The shell's UI is laid out for an upright panel too, so a shell started
// sideways turns before it is built (whenUpright). Docked (another monitor on) nothing is turned.
//
// Holding the tracking needs meta_orientation_manager_inhibit_tracking(), which a stock mutter has in its typelib but
// does not export (VibeOS's mutter patch 0004 does). GJS calling it there does not throw: it aborts the shell (an
// assertion in its function invoker), so the symbol is looked up first. Without it the panel is held with GNOME's
// orientation lock
// instead: set while held, and given back as the user had it when let go. The user's own setting is kept in a file
// meanwhile, so a shell that dies holding the lock gives it back as it starts again, and Android's Auto-rotate
// (state.js) reads and sets the user's setting, not the hold.
import Gio from 'gi://Gio';
import GIRepository from 'gi://GIRepository?version=3.0';
import GLib from 'gi://GLib';
import GObject from 'gi://GObject';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {coveredTurn, dropCover} from './turn.js';
import {isNaturalLandscape, LANDSCAPE, NORMAL, panelTransform, phoneTurn, SEASCAPE} from './turns.js';
import {TABLET} from './units.js';

const FOLLOW = -1;              // not a transform: the panel follows the phone
const TAG = 'vibeos-orientation:';      // a window's toplevel tag asking for an orientation: TAG + landscape|portrait
// A tag is safe only with VibeOS's mutter patch 0007: without it a tag set on a toplevel that has no window just then
// (a modal dialog unmanaged with its parent) crashes mutter, and the session with it. Each mutter build lists the
// patches it applied beside its library (image/mutter-patches-marker.sh: PREFIX/share/vibeos/mutter-patches, for
// /opt/gnome-mobile and /usr), and the libmutter this shell runs on is the one its process has mapped. A mutter built
// before the lists, a list without 0007, a library replaced on disk since it was loaded, anything unreadable: no tags.
const TAG_PATCH = '0007-wayland-a-toplevel-tag-for-a-toplevel-without-a-window-is-ignored.patch';
const MAPS = '/proc/self/maps';
const MUTTER_PATCHES = 'share/vibeos/mutter-patches';

// the running mutter's list has TAG_PATCH (the reason it has not, in the journal, once)
function mutterHasTagPatch() {
    let why;
    try {
        const decoder = new TextDecoder();
        // "ADDRESS PERMS OFFSET DEV INODE PATH": the first libmutter-N.so* (not its clutter, cogl or mtk)
        const lib = decoder.decode(GLib.file_get_contents(MAPS)[1]).split('\n')
            .map(line => line.match(/^\S+\s+\S+\s+\S+\s+\S+\s+\d+\s+(\/.*)$/)?.[1])
            .find(path => path && /\/libmutter-\d+\.so[^/]*$/.test(path));
        if (!lib) {
            why = 'no libmutter mapped';
        } else if (lib.endsWith(' (deleted)')) {
            why = `${lib}: replaced on disk since it was loaded`;
        } else if (!lib.includes('/lib/')) {
            why = `${lib}: not in a PREFIX/lib`;
        } else {
            const list = `${lib.slice(0, lib.lastIndexOf('/lib/'))}/${MUTTER_PATCHES}`;
            if (decoder.decode(GLib.file_get_contents(list)[1]).split('\n').some(line => line.trim() === TAG_PATCH))
                return true;
            why = `${list} has not got 0007`;
        }
    } catch (e) {
        why = e.message;        // no list (a mutter built before them), or no maps
    }
    console.log(`vibeos: rotation: Android apps' orientation tags off, mutter is not safe from them: ${why}`);
    return false;
}

// a mutter with xdg-toplevel-tag and patch 0007
const TAGS = typeof Meta.Window.prototype.get_tag === 'function' && mutterHasTagPatch();
// what the shell says it does (vibeos.Shell's OrientationTags): Android apps' composer tags only if it is true
export const ORIENTATION_TAGS = TAGS;
// iio-sensor-proxy, read while a tag holds the panel: its accelerometer's readings, as the transforms they turn to
const SENSOR_BUS = 'net.hadess.SensorProxy';
const SENSOR_PATH = '/net/hadess/SensorProxy';
const READINGS = new Map([['normal', 0], ['left-up', 1], ['bottom-up', 2], ['right-up', 3]]);
// a tablet's, not transforms: which one is found when the panel turns (_resolve), from its natural shape
const PORTRAIT = 'portrait';
const LANDSCAPE_ANY = 'landscape';
// the sensor's reading as the transform mutter would give the panel for it
const SENSOR_TRANSFORMS = new Map([
    [Meta.Orientation.NORMAL, 0],
    [Meta.Orientation.LEFT_UP, 1],
    [Meta.Orientation.BOTTOM_UP, 2],
    [Meta.Orientation.RIGHT_UP, 3],
]);
const TEMPORARY = 1;            // MetaMonitorsConfigMethod
// a shell started sideways is built anyway if the panel has not turned by then
const UPRIGHT_TIMEOUT_MS = 2000;
// an app that asks for landscape is turned for as it starts, before its window maps; held for it this long at most
const STARTING_MS = 10000;
// a sideways app's window gone with nothing in front: upright only if none comes back by then (a game re-creating
// its window, or a dialog of its own between two of its windows)
const SETTLE_MS = 400;
// A new reading of the sensor turns a panel that follows it only once it has held this long: mutter turned at once,
// and the Xiaomi Pad 5 turned 81 times in 105 s, 0.4-0.8 s apart, often to upside down and back (2026-11-26; the
// owner: "it is rotating quite willfully"). A reading that goes back meanwhile turns nothing.
const TURN_SETTLE_MS = 450;

export const STATE_TYPE = '(ua((ssss)a(siiddada{sv})a{sv})a(iiduba(ssss)a{sv})a{sv})';

// what a turn decided, one line each (the journal, as "vibeos: rotation: ..."), for a panel or a window that ends up
// the wrong way round
function turnName(t) {
    if (t === FOLLOW)
        return 'follow';
    if (t === null || t === undefined)
        return 'none';
    return typeof t === 'number' ? `t${t}` : t;
}

const LOCK_KEY = 'orientation-lock';
// the user's orientation lock while the panel is held with it: 'true' or 'false'
const SAVED_LOCK = GLib.build_filenamev([GLib.get_user_state_dir(), 'vibeos', 'orientation-lock']);

// The Rotations holding the panel with GNOME's orientation lock, and the user's own setting meanwhile. Two can hold
// at once (the extension turned on again before its last instance is gone): the first takes the user's setting, the
// last gives it back.
const lockHolders = new Set();
let userLock = false;

// mutter exports the tracking inhibit: both symbols found as GJS finds them before a call
function canInhibitTracking() {
    try {
        const info = GIRepository.Repository.dup_default().find_by_name('Meta', 'OrientationManager');
        const typelib = info?.get_typelib();
        return !!typelib && ['inhibit_tracking', 'uninhibit_tracking'].every(name => {
            const method = info.find_method(name);
            return !!method && typelib.symbol(method.get_symbol())[0];
        });
    } catch (e) {
        logError(e, 'vibeos: looking up mutter\'s orientation tracking inhibit');
        return false;
    }
}

function readSavedLock() {
    try {
        const [, bytes] = GLib.file_get_contents(SAVED_LOCK);
        const text = new TextDecoder().decode(bytes).trim();
        return text === 'true' ? true : text === 'false' ? false : null;
    } catch {
        return null;
    }
}

function writeSavedLock(locked) {
    try {
        GLib.mkdir_with_parents(GLib.path_get_dirname(SAVED_LOCK), 0o700);
        GLib.file_set_contents(SAVED_LOCK, locked ? 'true' : 'false');
    } catch (e) {
        logError(e, 'vibeos: saving the orientation lock');
    }
}

function dropSavedLock() {
    GLib.unlink(SAVED_LOCK);
}

// GNOME's orientation lock as the user set it (Android's auto-rotate, inverted), whether or not the panel is held
// with it now
export function userOrientationLock(settings) {
    return lockHolders.size ? userLock : settings.get_boolean(LOCK_KEY);
}

export function setUserOrientationLock(settings, locked) {
    if (lockHolders.size) {
        userLock = locked;
        writeSavedLock(locked);
    } else {
        settings.set_boolean(LOCK_KEY, locked);
    }
}

export function displayConfig(method, params, type = null) {
    return new Promise((resolve, reject) => Gio.DBus.session.call('org.gnome.Mutter.DisplayConfig',
        '/org/gnome/Mutter/DisplayConfig', 'org.gnome.Mutter.DisplayConfig', method, params,
        type ? new GLib.VariantType(type) : null, Gio.DBusCallFlags.NONE, -1, null, (bus, res) => {
            try {
                resolve(bus.call_finish(res));
            } catch (e) {
                reject(e);
            }
        }));
}

// The first turn of the phone from the way it is held now: ONTURN(transform) once, with the transform of its new
// way. The accelerometer is claimed on a system bus connection of the watch's own: iio-sensor-proxy keeps claims per
// connection, and the shell's own (mutter's, released while its tracking is held, claimed again as it is let go)
// must not be released with the watch's. Closing the connection releases it.
class TurnWatch {
    constructor(onTurn) {
        this._onTurn = onTurn;
        this._from = null;              // the first reading: the way the phone was held as the watch began
        this._cancellable = new Gio.Cancellable();
        this._bus = null;
        this._open().catch(e => {
            if (!e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED))
                console.log(`vibeos: rotation: no accelerometer for a tag's turn (${e.message})`);
        });
    }

    async _open() {
        const address = Gio.dbus_address_get_for_bus_sync(Gio.BusType.SYSTEM, this._cancellable);
        this._bus = await new Promise((resolve, reject) => Gio.DBusConnection.new_for_address(address,
            Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, null,
            this._cancellable, (_o, res) => {
                try {
                    resolve(Gio.DBusConnection.new_for_address_finish(res));
                } catch (e) {
                    reject(e);
                }
            }));
        if (this._cancellable.is_cancelled()) {
            this._close();
            return;
        }
        this._bus.signal_subscribe(SENSOR_BUS, 'org.freedesktop.DBus.Properties', 'PropertiesChanged', SENSOR_PATH,
            SENSOR_BUS, Gio.DBusSignalFlags.NONE, (_c, _s, _p, _i, _n, params) => {
                const reading = params.deepUnpack()[1].AccelerometerOrientation;
                if (reading)
                    this._read(reading.deepUnpack());
            });
        await this._call('ClaimAccelerometer', SENSOR_BUS, null);
        if (this._cancellable.is_cancelled())
            return;
        // the property as it is once claimed (a reading from before the claim may be stale)
        const [value] = (await this._call('Get', 'org.freedesktop.DBus.Properties',
            new GLib.Variant('(ss)', [SENSOR_BUS, 'AccelerometerOrientation']))).deepUnpack();
        if (!this._cancellable.is_cancelled())
            this._read(value.deepUnpack());
    }

    _call(method, iface, params) {
        return new Promise((resolve, reject) => this._bus.call(SENSOR_BUS, SENSOR_PATH, iface, method, params, null,
            Gio.DBusCallFlags.NO_AUTO_START, -1, this._cancellable, (bus, res) => {
                try {
                    resolve(bus.call_finish(res));
                } catch (e) {
                    reject(e);
                }
            }));
    }

    _read(reading) {
        if (!READINGS.has(reading) || !this._onTurn)
            return;
        if (this._from === null) {
            this._from = reading;
        } else if (reading !== this._from) {
            const onTurn = this._onTurn;
            this._onTurn = null;
            onTurn(READINGS.get(reading));
        }
    }

    _close() {
        this._bus?.close(null, null);
        this._bus = null;
    }

    stop() {
        this._onTurn = null;
        this._cancellable.cancel();
        this._close();
    }
}

export class Rotation {
    constructor() {
        this._sensor = global.backend.get_orientation_manager();
        this._touchscreen = new Gio.Settings({schema_id: 'org.gnome.settings-daemon.peripherals.touchscreen'});
        this._keyguard = null;
        this._prompts = null;
        this._home = null;
        this._tracker = Shell.WindowTracker.get_default();
        this._held = false;
        this._wanted = FOLLOW;          // FOLLOW or the transform the panel is held at
        this._forced = false;           // held sideways for an app
        this._busy = false;
        this._again = false;
        this._resyncId = 0;
        this._syncId = 0;
        this._starting = null;          // an app asking for landscape that is starting, before its window maps
        this._startingId = 0;
        this._destroyedAt = 0;          // when a window last went away (monotonic us)
        this._settleId = 0;
        this._waits = new Map();        // whenUpright's: id -> its timeout
        this._nextWait = 0;
        this._canInhibit = canInhibitTracking();    // else the orientation lock holds the panel
        this._lastNote = null;
        this._naturalLandscape = false;     // the panel's natural shape (turns.js), from its mode
        this._learnPanel();
        this._spent = new WeakMap();    // window -> its tag that a turn of the phone ended
        this._turns = null;             // {win, tag, watch}: the turn ending the tag that holds the panel
        this._power = null;             // the screen's state (power.js): no turn watched while it is off
        this._followTo = null;          // the transform a turn that ended a tag is to turn the panel to
        this._turnSettleId = 0;
        this._turnQueue = Promise.resolve();    // the sensor's turns, one at a time
        // a shell that died holding the orientation lock: the user's own setting back first
        const saved = lockHolders.size ? null : readSavedLock();
        if (saved !== null) {
            this._touchscreen.set_boolean(LOCK_KEY, saved);
            dropSavedLock();
        }
        // Mutter turns the panel the moment the sensor's reading changes, before anything connected here runs, and
        // with nothing over the windows still at the old size. Its own handlers of the reading are held while this
        // is on, and the panel turns here instead: once the reading has settled, under a picture of the screen
        // (turn.js). Held before connecting this one, as holding matches every handler of the signal.
        this._mutterHeld = ['orientation-changed', 'sensor-active'].map(signalId =>
            GObject.signal_handlers_block_matched(this._sensor, {signalId}));
        this._note(`mutter's own turns held (${this._mutterHeld.join(' + ')} handlers)`);
        this._sensor.connectObject('orientation-changed', () => this._sensorChanged(false),
            'sensor-active', () => this._sensorChanged(true), this);
        // Touch mode back (a keyboard or mouse put away): the panel follows the sensor again, at once. Mutter got
        // there through its own inhibit of the sensor while it did not manage the panel's way, set up by its first
        // handling of a reading, which may now never run.
        global.backend.get_monitor_manager().connectObject('notify::panel-orientation-managed', manager => {
            if (manager.panel_orientation_managed)
                this._sensorChanged(true);
        }, this);
        Main.layoutManager.connectObject('monitors-changed', () => this._monitorsChanged(), this);
    }

    // the panel upright, or not ours to turn; a tablet's lays out whichever way it is turned
    get upright() {
        const monitors = Main.layoutManager.monitors;
        if (monitors.length !== 1 || TABLET)
            return true;
        return monitors[0].height >= monitors[0].width;
    }

    // Upright until this is called (the shell starts locked); then upright while the lock screen shows, or an admin
    // prompt (@prompts, authprompt.js: the lock screen's bouncer, laid out upright as it is), or no app is in front of
    // the launcher
    follow(keyguard, home, prompts = null) {
        this._keyguard = keyguard;
        this._home = home;
        this._prompts = prompts;
        keyguard.connectObject('changed', () => this._sync(), this);
        prompts?.connectObject('changed', () => this._sync(), this);
        const queue = () => this._queueSync();
        global.display.connectObject('restacked', queue, 'notify::focus-window', queue, this);
        if (TAGS) {
            const watch = win => win.connectObject('notify::tag', () => {
                this._spent.delete(win);
                queue();
            }, this);
            for (const win of global.display.list_all_windows())
                watch(win);
            global.display.connectObject('window-created', (_d, win) => watch(win), this);
        }
        global.window_manager.connectObject('minimize', queue, 'unminimize', queue, 'map', queue,
            'destroy', () => {
                this._destroyedAt = GLib.get_monotonic_time();
                queue();
            }, this);
        Shell.AppSystem.get_default().connectObject('app-state-changed', (_sys, app) => this._appStateChanged(app),
            this);
        this._sync();
    }

    // the screen's state (power.js's Power, made after follow()): asleep, no turn of the phone is watched
    setPower(power) {
        this._power?.disconnectObject(this);
        this._power = power;
        power.connectObject('state-changed', () => this._queueSync(), this);
        this._queueSync();
    }

    // A game tapped on the home screen turns the panel as it starts: waiting for its window, the game first drew a
    // portrait window for a second and a half, then the turn
    _appStateChanged(app) {
        if (app.state === Shell.AppState.STARTING) {
            if (this._bouncer || app.get_app_info()?.get_string('X-Phone-Orientation') !== 'landscape')
                return;
            this._setStarting(app);
            this.holdSideways();
        } else if (app === this._starting) {
            this._setStarting(null);
            this._queueSync();
        }
    }

    _setStarting(app) {
        if (this._startingId)
            GLib.source_remove(this._startingId);
        this._startingId = 0;
        this._starting = app;
        if (app) {
            this._startingId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, STARTING_MS, () => {
                this._startingId = 0;
                this._starting = null;
                this._queueSync();
                return GLib.SOURCE_REMOVE;
            });
        }
    }

    // the top app window over the launcher on this workspace (going home minimizes them all), as the status bar has
    // it; null at home
    _frontApp() {
        const workspace = global.workspace_manager.get_active_workspace();
        const windows = workspace.list_windows().filter(w =>
            !w.minimized && !this._home.isHome(w) && w.get_window_type() === Meta.WindowType.NORMAL);
        return global.display.sort_windows_by_stacking(windows).at(-1) ?? null;
    }

    // the window's own tag (an Android app asking), unless a turn of the phone ended it: landscape, portrait or null
    _taggedOrientation(win) {
        const tag = TAGS ? win.get_tag() ?? '' : '';
        if (this._spent.get(win) === tag)
            return null;
        return tag === `${TAG}landscape` ? 'landscape' : tag === `${TAG}portrait` ? 'portrait' : null;
    }

    // the window's tag, else X-Phone-Orientation in the window's app's desktop file: landscape (a game), portrait (an
    // app laid out for portrait only, turning its icons itself as Aperture's nosensor activity does), or null to
    // follow the phone
    _wantedOrientation(win) {
        const tagged = this._taggedOrientation(win);
        if (tagged)
            return tagged;
        const info = this._tracker.get_window_app(win)?.get_app_info();
        return info?.get_string('X-Phone-Orientation') ?? null;
    }

    // an idle, not a later before the next redraw: a fullscreen game is scanned out, and the shell may not redraw
    // until something of its own moves (a game opened sideways stayed upright)
    _queueSync() {
        if (this._syncId)
            return;
        this._syncId = GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
            this._syncId = 0;
            this._sync();
            return GLib.SOURCE_REMOVE;
        });
    }

    // the lock screen, or an admin prompt, is up: the panel as the lock screen has it
    get _bouncer() {
        return !!(this._keyguard?.showing || this._prompts?.showing);
    }

    _sync() {
        if (!this._keyguard)
            return;
        const front = this._bouncer ? null : this._frontApp();
        const wanted = front ? this._wantedOrientation(front) : null;
        const awake = !this._power || this._power.interactive;
        this._watchTurns(awake && front && this._taggedOrientation(front) ? front : null);
        if (!front && this._starting && !this._bouncer) {
            this.holdSideways();
            return;
        }
        if (!front && this._forced && !this._bouncer && this._settle())
            return;
        if (wanted === 'portrait')
            this.holdPortrait();
        else if (wanted === 'landscape')
            this.holdSideways();
        else if (!front)
            this.holdHome();
        else
            this.release();
    }

    // A tag holding the panel for WIN (null: none) ends at the phone's next turn: the tag spent, the panel turned the
    // way the phone is held then, and following it
    _watchTurns(win) {
        const tag = win?.get_tag() ?? null;
        if (this._turns?.win === win && this._turns?.tag === tag)
            return;
        this._turns?.watch.stop();
        this._turns = null;
        if (!win)
            return;
        const watch = this._watchTurn(transform => {
            if (this._turns?.watch !== watch)
                return;
            this._turns = null;
            watch.stop();
            this._spent.set(win, tag);
            this._followTo = transform;
            this._note(`turned: ${tag} ends, to ${turnName(transform)}`);
            this._sync();
        });
        this._turns = {win, tag, watch};
    }

    // the phone's next turn: ONTURN(transform); stop() on what it returns
    _watchTurn(onTurn) {
        return new TurnWatch(onTurn);
    }

    // true while a window that went away may still be followed by another of the same app: sync again after
    _settle() {
        const left = SETTLE_MS - (GLib.get_monotonic_time() - this._destroyedAt) / 1000;
        if (left <= 0)
            return false;
        if (!this._settleId) {
            this._settleId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, Math.ceil(left), () => {
                this._settleId = 0;
                this._sync();
                return GLib.SOURCE_REMOVE;
            });
        }
        return true;
    }

    // upright, whichever way the phone is held
    hold() {
        this._want(NORMAL);
    }

    // the lock screen's and home's: upright on a phone, the sensor's on a tablet
    holdHome() {
        if (TABLET)
            this.release();
        else
            this.hold();
    }

    // portrait, whichever way the device is held: a phone upright; a tablet's panel turned to portrait, the way it
    // is held if it is
    holdPortrait() {
        if (!TABLET)
            this.hold();
        else if (this._wanted !== PORTRAIT)
            this._want(PORTRAIT);
    }

    // sideways, whichever way the phone is held: the way it is turned if it is (Android's sensorLandscape, read as
    // it starts), else Android's landscape. A tablet: landscape, the way it is held if it is.
    holdSideways() {
        if (TABLET) {
            if (this._wanted !== LANDSCAPE_ANY)
                this._want(LANDSCAPE_ANY);
            return;
        }
        if (this._wanted === LANDSCAPE || this._wanted === SEASCAPE)
            return;
        const turnedRight = !this._held &&
            phoneTurn(this._sensorTransform(), this._naturalLandscape) === SEASCAPE;
        this._want(turnedRight ? SEASCAPE : LANDSCAPE);
    }

    // following the phone
    release() {
        this._want(FOLLOW);
    }

    _want(wanted) {
        this._wanted = wanted;
        if (wanted !== FOLLOW)
            this._grab();
        this._converge();
    }

    // a decision in the journal; the same line twice in a row only once (a restack syncs again with nothing changed)
    _note(text) {
        if (text === this._lastNote)
            return;
        this._lastNote = text;
        console.log(`vibeos: rotation: ${text}`);
    }

    // the screen as the shell lays it out now, and the sensor's way
    _where() {
        const monitors = Main.layoutManager.monitors;
        const screen = monitors.length === 1 ? `${monitors[0].width}x${monitors[0].height}`
            : `${monitors.length} monitors`;
        return `screen ${screen}, sensor ${turnName(this._sensorTransform())}`;
    }

    // one turn at a time, towards whatever is wanted when it ends
    async _converge() {
        if (this._busy) {
            this._again = true;
            return;
        }
        this._busy = true;
        try {
            do {
                this._again = false;
                const wanted = this._wanted;
                if (wanted === FOLLOW) {
                    // held sideways for an app: upright first, as the phone lying flat has no way of its own; a
                    // tablet turns the way it is held (mutter turns the panel on the sensor's next change only).
                    // A turn of the phone that ended a tag: the way it was turned to.
                    const turned = this._followTo;
                    this._followTo = null;
                    const back = (this._forced || turned !== null) && this._held;
                    // a phone's turn (turns.js), a tablet's the sensor's transform
                    const to = TABLET ? turned ?? this._sensorTransform()
                        : turned !== null ? phoneTurn(turned, this._naturalLandscape) : NORMAL;
                    this._note(`converge: wanted follow, ${back ? `held for an app: back to ${turnName(to)} first`
                        : 'nothing held for an app'}; ${this._where()}`);
                    if (back)
                        await this._turnTo(to);
                    if (this._again)
                        continue;
                    this._forced = false;
                    this._letGo();
                } else {
                    this._forced = wanted !== NORMAL;
                    const turn = wanted !== NORMAL || !this.upright;
                    this._note(`converge: wanted ${turnName(wanted)}, ${turn ? 'turning' : 'upright already'}; ${
                        this._where()}`);
                    if (turn)
                        await this._turnTo(wanted);
                }
            } while (this._again && !this._destroyed);
        } catch (e) {
            logError(e, 'vibeos: turning the panel');
        } finally {
            this._busy = false;
        }
    }

    _grab() {
        this._cancelResync();
        if (!this._held) {
            this._held = true;
            this._inhibit(true);
        }
    }

    _letGo() {
        if (!this._held)
            return;
        this._note(`letGo: the panel back to mutter's tracking; ${this._where()}`);
        this._held = false;
        // mutter claims the sensor again and turns the panel on the next change of its reading only
        this._inhibit(false);
        this._cancelResync();
    }

    // call back once the panel is upright (at once if it is): the id to cancel it with, 0 if called already
    whenUpright(callback) {
        if (this.upright) {
            callback();
            return 0;
        }
        const id = ++this._nextWait;
        const timeoutId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, UPRIGHT_TIMEOUT_MS, () => {
            this._waits.delete(id);
            callback();
            return GLib.SOURCE_REMOVE;
        });
        this._waits.set(id, {timeoutId, callback});
        return id;
    }

    cancelWait(id) {
        const wait = this._waits.get(id);
        if (!wait)
            return;
        GLib.source_remove(wait.timeoutId);
        this._waits.delete(id);
    }

    _monitorsChanged() {
        if (!this.upright)
            return;
        const waits = [...this._waits.values()];
        this._waits.clear();
        for (const {timeoutId, callback} of waits) {
            GLib.source_remove(timeoutId);
            callback();
        }
    }

    // the transform the sensor's reading would turn the panel to, null without one (lying flat)
    _sensorTransform() {
        return SENSOR_TRANSFORMS.get(this._sensor.get_orientation()) ?? null;
    }

    // A tablet's portrait or landscape as a transform: none if the panel is that way already; else the way the
    // device is held if the sensor says it is, else the first of the two. The panel's natural shape is its mode's.
    _resolve(target, mode, current) {
        const naturalLandscape = mode[1] > mode[2];
        const sideways = current === 1 || current === 3;
        const isLandscape = naturalLandscape !== sideways;
        if ((target === LANDSCAPE_ANY) === isLandscape)
            return current;
        const fromSensor = this._sensorTransform();
        const turned = (target === LANDSCAPE_ANY) !== naturalLandscape;
        if (fromSensor !== null && (fromSensor === 1 || fromSensor === 3) === turned)
            return fromSensor;
        return turned ? 1 : 0;
    }

    // The sensor's new reading (@active: the sensor has just come on: the shell starting, the screen coming on, the
    // panel let go): a panel that follows it turns there once the reading has held TURN_SETTLE_MS; at once when the
    // sensor has just come on, as mutter did
    _sensorChanged(active) {
        this._cancelResync();
        if (this._turnSettleId)
            GLib.source_remove(this._turnSettleId);
        this._turnSettleId = 0;
        this._note(`sensor: ${turnName(this._sensorTransform())}${active ? ', just on' : ''}${this._held ? ', held'
            : active ? ': turning now' : `: turning if it holds ${TURN_SETTLE_MS} ms`}`);
        if (this._held)
            return;
        if (active) {
            this._followTurn();
            return;
        }
        this._turnSettleId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, TURN_SETTLE_MS, () => {
            this._turnSettleId = 0;
            this._followTurn();
            return GLib.SOURCE_REMOVE;
        });
    }

    // where the sensor's reading turns a panel that follows it: none lying flat, none for a phone held upside down
    // (Android's default: a phone's screen has three ways, a tablet's four; upside down is two quarter turns from the
    // phone's upright, t3 on a panel that is landscape in its natural orientation), none while mutter does not manage
    // the panel's way (a keyboard or mouse in use: no touch mode), as mutter's own turn checked
    _followTarget() {
        const target = this._sensorTransform();
        if (target === null || (!TABLET && phoneTurn(target, this._naturalLandscape) === 2))
            return null;
        if (!global.backend.get_monitor_manager().panel_orientation_managed)
            return null;
        return target;
    }

    _followTurn() {
        const target = this._followTarget();
        if (target === null || this._held)
            return;
        this._turnQueue = this._turnQueue.then(() => this._turnTo(target, true)).catch(e =>
            logError(e, 'vibeos: turning the panel with the sensor'));
    }

    // the windows a turn waits for, laid out the new way round, before its picture goes: the app in front, else the
    // launcher's
    _turnWindows() {
        if (!this._home || this._keyguard?.showing)
            return [];
        const front = this._frontApp();
        if (front)
            return [front];
        return global.get_window_actors().map(a => a.meta_window).filter(w => this._home.isHome(w));
    }

    // the single panel's current mode and transform, null docked or without one
    _panelState(monitors, logical) {
        if (logical.length !== 1)
            return null;
        const [, , scale, current, , specs] = logical[0];
        const connector = specs[0][0];
        const mode = monitors.find(([spec]) => spec[0] === connector)?.[1].find(m => m[6]['is-current']);
        return mode ? {scale, current, connector, mode} : null;
    }

    // the panel's natural shape, before the first turn needs it (which way a landscape game is turned)
    async _learnPanel() {
        try {
            const [, monitors, logical] = (await displayConfig('GetCurrentState', null, STATE_TYPE))
                .recursiveUnpack();
            const panel = this._panelState(monitors, logical);
            if (panel)
                this._naturalLandscape = isNaturalLandscape(panel.mode[1], panel.mode[2]);
        } catch (e) {
            logError(e, 'vibeos: reading the panel\'s mode');
        }
    }

    // @target: a phone's turn (turns.js), a tablet's transform (the sensor's), null for none, or a tablet's PORTRAIT
    // or LANDSCAPE_ANY; @follow: the sensor's turn of a panel nothing holds (@target is then the panel's transform)
    async _turnTo(target, follow = false) {
        if (target === null) {
            this._note('turnTo: no target (the sensor has no way: lying flat)');
            return;
        }
        const [serial, monitors, logical] = (await displayConfig('GetCurrentState', null, STATE_TYPE))
            .recursiveUnpack();
        if (logical.length !== 1 || this._held === follow) {
            this._note(`turnTo: target ${turnName(target)}${follow ? ' (the sensor)' : ''}, no turn: ${
                logical.length !== 1 ? `${logical.length} logical monitors`
                    : follow ? 'held meanwhile' : 'let go meanwhile'}`);
            return;
        }
        const panel = this._panelState(monitors, logical);
        if (!panel) {
            this._note(`turnTo: target ${turnName(target)}, current t${logical[0][3]}, no turn: the panel has no ` +
                'current mode');
            return;
        }
        const {scale, current, connector, mode} = panel;
        this._naturalLandscape = isNaturalLandscape(mode[1], mode[2]);
        const transform = typeof target !== 'number' ? this._resolve(target, mode, current)
            : follow || TABLET ? target : panelTransform(target, this._naturalLandscape);
        this._note(`turnTo: target ${turnName(target)}${follow ? ' (the sensor)' : ''}, current t${current}, mode ${
            mode[1]}x${mode[2]}: ${transform === current ? 'stays' : `to t${transform}`}; sensor ${
            turnName(this._sensorTransform())}`);
        if (transform === current)
            return;
        await coveredTurn(() => displayConfig('ApplyMonitorsConfig', new GLib.Variant('(uua(iiduba(ssa{sv}))a{sv})',
            [serial, TEMPORARY, [[0, 0, scale, transform, true, [[connector, mode[0], {}]]]], {}])),
        current, transform, this._turnWindows());
    }

    // mutter's tracking, held or let go: with its own call where mutter exports it (VibeOS's mutter patch 0004),
    // else with GNOME's orientation lock
    _inhibit(held) {
        if (!this._canInhibit) {
            if (!this._warned)
                log('vibeos: mutter does not export its orientation tracking inhibit: the panel is held upright ' +
                    'with the orientation lock');
            this._warned = true;
            if (held)
                this._holdLock();
            else
                this._releaseLock();
        } else if (held) {
            this._sensor.inhibit_tracking();
        } else {
            this._sensor.uninhibit_tracking();
        }
    }

    _holdLock() {
        if (lockHolders.has(this))
            return;
        if (!lockHolders.size) {
            userLock = this._touchscreen.get_boolean(LOCK_KEY);
            writeSavedLock(userLock);
        }
        lockHolders.add(this);
        this._touchscreen.set_boolean(LOCK_KEY, true);
    }

    _releaseLock() {
        if (!lockHolders.delete(this) || lockHolders.size)
            return;
        this._touchscreen.set_boolean(LOCK_KEY, userLock);
        dropSavedLock();
    }

    _cancelResync() {
        if (this._resyncId)
            GLib.source_remove(this._resyncId);
        this._resyncId = 0;
    }

    destroy() {
        this._destroyed = true;
        for (const id of [...this._waits.keys()])
            this.cancelWait(id);
        this._cancelResync();
        if (this._syncId)
            GLib.source_remove(this._syncId);
        this._syncId = 0;
        if (this._settleId)
            GLib.source_remove(this._settleId);
        this._settleId = 0;
        this._setStarting(null);
        this._turns?.watch.stop();
        this._turns = null;
        this._power?.disconnectObject(this);
        if (this._turnSettleId)
            GLib.source_remove(this._turnSettleId);
        this._turnSettleId = 0;
        dropCover();
        Shell.AppSystem.get_default().disconnectObject(this);
        global.backend.get_monitor_manager().disconnectObject(this);
        this._sensor.disconnectObject(this);
        // mutter's own turns back (this one's handlers are gone: unholding matches every handler of the signal)
        for (const signalId of ['orientation-changed', 'sensor-active'])
            GObject.signal_handlers_unblock_matched(this._sensor, {signalId});
        Main.layoutManager.disconnectObject(this);
        this._keyguard?.disconnectObject(this);
        this._prompts?.disconnectObject(this);
        this._prompts = null;
        global.display.disconnectObject(this);
        global.window_manager.disconnectObject(this);
        if (TAGS) {
            for (const win of global.display.list_all_windows())
                win.disconnectObject(this);
        }
        if (this._held)
            this._inhibit(false);
        this._held = false;
    }
}
