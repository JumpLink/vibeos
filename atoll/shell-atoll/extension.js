// Atoll's shell extension: GNOME Shell Mobile keeps its own UI, and this extension adds the phone functions of
// VibeOS's extension, imported from where gnome-shell-extension-vibeos installs it: shell@vibeos next to this
// extension's own directory (/usr/share/gnome-shell/extensions; a test's copy has its own). VibeOS's extension itself stays
// disabled; nothing of it is patched or copied, so every VibeOS update arrives as it is.
//
// Measured on a OnePlus 6T under gnome-shell-mobile 51.1.mobile.22 (2026-12-04): an extension can import these
// modules by file URL. Each import is a module instance of its own, so with VibeOS's extension running too, a module
// that registers a GObject class fails ("Type name Gjs_shell_vibeos_cutout_Cutout is already registered"). The two
// extensions are never enabled together.
import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import * as InputSources from 'resource:///org/gnome/shell/ui/status/keyboard.js';
import * as AppFavorites from 'resource:///org/gnome/shell/ui/appFavorites.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as Layout from 'resource:///org/gnome/shell/ui/layout.js';
import {ControlsState} from 'resource:///org/gnome/shell/ui/overviewControls.js';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

import {FirstPin} from './firstpin.js';
import {Flashlight} from './flashlight.js';
import {FlashlightToggle} from './flashlighttoggle.js';
import {isHandset} from './chassis.js';
import {KeyRepeat} from './keyrepeat.js';
import {KeyboardShell} from './keyboardshell.js';
import {RotationButton} from './rotationbutton.js';
import {RotationSuggestion} from './rotationsuggestion.js';
import {RestartToBootloader} from './bootloader.js';
import {SessionSwitch} from './sessionswitch.js';
import {StayAwake} from './stayawake.js';
import {StayAwakeToggle, hookPowerKey, isLocked, lock} from './stayawaketoggle.js';
import {PowerKeyWake} from './powerkey.js';
import {WordSuggestions} from './wordsuggestions.js';
import {resetStackLeftovers} from './workspaces.js';

// VibeOS's modules that need nothing of its look, in the order they start: [name, file in shell@vibeos, make]. make(m)
// gets the imported module and returns the running part (anything with destroy()). A module that does not load or
// start is logged and left out; the others run.
//
// A part may carry {phoneOnly: true}: it needs a phone, and is left out on a computer (chassis.js says what a handset
// is). The parts that carry it are the ones whose code is in this tree and whose purpose is a phone's: the keyboard's
// overlap (keyboardshell), the keyboard's words (wordsuggestions), the bootloader, the session switch, the first PIN
// and the torch. The parts whose code is not in this tree (the camera hole, the on-screen keyboard's focus, the keys'
// sounds and haptics) keep running everywhere: their purpose is a phone's, but what they do without one is not known
// here.
//
// Left out, and why:
// - VibeOS's look, which GNOME Mobile's own UI replaces: home, service (vibeos.Shell takes Home), statusbar, shade,
//   headsup, taskbar, keyguard, secret, authprompt, startcover, endmark, theme, contrast, gtkcss, keyboard/keyboard;
// - built on that look: power, powermenu, chord, keylaunch, keys (Power and KeyLaunch take Keyguard, PowerMenu and the
//   Shade), whenlocked, micprompt, pairdialog, bluetooth (their dialogs and the pairing agent take Keyguard),
//   locksound, volume, notifysound (GNOME's own banner plays the sound), modalwatch;
// - GNOME Mobile does it itself and two would fight: rotation (a VibeOS policy of its own over mutter's; only its
//   suggestion button is Atoll's own, rotationsuggestion.js, in GNOME's look), closebutton (the title bars' ×);
// - not on an Atoll phone yet: osk (Waydroid's keyboard), dock, tvhold, tvhome (a display plugged in);
// - helpers the parts import themselves: units, l10n, haptics, chargepower, state, scanout.
// Each coupled one comes in once it takes an interface instead of VibeOS's look (roadmap 1.4).
const PARTS = [
    // Atoll's own: which keys are held down, as mutter's autorepeat says (keyrepeat.js). A key whose release never
    // reached the shell is let go once its repeat is overdue, so a key is not held for ever. Every part that wants to
    // know whether a key is held asks this one
    ['keyrepeat', null, () => {
        const part = new KeyRepeat({});
        part.watch(global.stage);
        return part;
    }],
    // The shell's components kept to the session mode: GNOME Shell's ComponentManager left the keyring's prompter on
    // under the lock screen, and a session that starts locked had GNOME's standalone gcr-prompter ask for the
    // keyring's password in a window of its own, over the apps, with no keyboard (measured on the 6T, 2026-12-05: two
    // prompts after the automatic login). componentsync.js turns the components the mode does not list off, has the
    // shell's prompter (off: every prompt cancelled) own the name, and ends a standalone prompter.
    ['componentsync', 'componentsync.js', m => new m.ComponentSync(Main.componentManager, Main.sessionMode)],
    // vibeos.Shell's keyboard members, for apps that make room for the keys themselves (atoll-os/atoll#1). The slides
    // are VibeOS's keyboard/motion.js (pulpoff/vibeos#58) where the installed shell@vibeos has it, else null
    ['keyboardshell', 'keyboard/motion.js', m => new KeyboardShell(m), {optional: true, phoneOnly: true}],
    // the shell's "Keep these display settings?" on the built-in panel, where a finger can answer it
    ['displaychange', 'displaychange.js', m => new m.DisplayChangeOnPanel()],
    // the camera hole, for apps to keep clear of
    ['cutout', 'cutout.js', m => new m.Cutout()],
    // a new language from VibeOS's Settings: the shell's password prompt in it from the next one on
    ['language', 'language.js', m => new m.LanguageFollow(Main.componentManager, Main.sessionMode)],
    // GJS's collection of the whole heap moved to a moment the screen is still, out of the next gesture's animation
    ['gc', 'gc.js', m => new m.CollectWhenStill()],
    // windows drawn small (an app growing out of its icon, the overview's cards) with no mipmaps rebuilt at each frame
    ['mipmaps', 'mipmaps.js', m => new m.NoWindowMipmaps()],
    // frame times in the journal while $XDG_RUNTIME_DIR/vibeos-frame-log exists, to measure the session's animations
    ['framelog', 'framelog.js', m => new m.FrameLog()],
    // a tapped text field opens GNOME's on-screen keyboard also where the app never asks for it (a web page's fields,
    // a browser's address bar), and a button tapped while it is up is not moved away from under the finger
    ['oskfocus', 'oskfocus.js', m => new m.TouchFocusKeyboard()],
    // the keys' click (vibeos.Shell keyboard-sounds: off on a phone with a motor), let go when the extension is disabled
    ['sounds', 'sounds.js', m => ({destroy: () => m.destroySounds()})],
    // GNOME's on-screen keyboard's keys tick under the finger. Nothing else in the session starts feedbackd (the
    // shell's haptics only find it running), so it is started here, as VibeOS's extension does
    ['keyhaptics', 'keyhaptics.js', m => {
        startFeedbackd();
        return new m.KeyHaptics();
    }],
    // words in GNOME's keyboard strip, from VibeOS's keyboard/suggest.js and its word lists (read from shell@vibeos, not
    // copied; no auto-correction yet, see wordsuggestions.js)
    ['wordsuggestions', 'keyboard/suggest.js', (m, extension) => new WordSuggestions({
        suggest: m,
        wordsDir: GLib.build_filenamev([extension.dir.get_parent().get_child('shell@vibeos').get_path(), 'keyboard', 'words']),
        learntDir: GLib.build_filenamev([GLib.get_user_data_dir(), 'atoll', 'keyboard']),
        inputMethod: Main.inputMethod,
        keyboard: Main.keyboard,
        inputSources: InputSources.getInputSourceManager(),
        purposes: Clutter.InputContentPurpose,
        hints: Clutter.InputContentHintFlags,
        settings: extension.getSettings(),
    }), {phoneOnly: true}],
    // Android's rotation suggestion with auto-rotate off, in GNOME's look (rotationsuggestion.js); only VibeOS's turns.js
    ['rotationsuggestion', 'turns.js', (m, extension) => new RotationSuggestion({
        turns: m,
        settings: extension.getSettings(),
        touchscreen: new Gio.Settings({schema_id: 'org.gnome.settings-daemon.peripherals.touchscreen'}),
        conditions: rotationConditions(),
        makeButton: onTap => new RotationButton(onTap, s => extension.gettext(s)),
    })],
    // Atoll's own, no file of shell@vibeos: "Restart to Bootloader…" in the power menu where the device tree has the mode
    ['bootloader', null, (m, extension) => new RestartToBootloader({gettext: s => extension.gettext(s)}), {phoneOnly: true}],
    // Atoll's own: "Switch Session…" in the power menu, between the sessions the phone has (atoll-try-session, by pkexec)
    ['sessionswitch', null, (m, extension) => new SessionSwitch({gettext: s => extension.gettext(s)}), {phoneOnly: true}],
    // Atoll's own: a freshly installed phone asks for a PIN of its own before its lock screen takes the password the
    // image carries (firstpin.js; nothing of it runs on a phone that was upgraded)
    ['firstpin', null, (m, extension) => new FirstPin({gettext: s => extension.gettext(s)}), {phoneOnly: true}],
    // Atoll's own: a "Flashlight" tile in GNOME's quick settings where the phone has a torch LED (flashlight.js; VibeOS's
    // tile and state.js findTorch are tied to its look and its State, so the logic is rewritten lean)
    ['flashlight', null, (m, extension) => new Flashlight({
        makeToggle: onTap => new FlashlightToggle(onTap, s => extension.gettext(s)),
        onOpen: callback => {
            const menu = Main.panel.statusArea.quickSettings.menu;
            const id = menu.connect('open-state-changed', (_menu, open) => open && callback());
            return () => menu.disconnect(id);
        },
    }), {phoneOnly: true}],
    // Atoll's own: the power key on a dark screen only wakes the phone (powerkey.js); before stayawake, which has the
    // key only while the panel is on
    ['powerkey', null, () => new PowerKeyWake({
        hookPowerKey,
        panel: powerSaveMode(),
        wake: () => Main.screenShield?._wakeUpScreen?.(),
    })],
    // Atoll's own: a "Stay Awake" tile in GNOME's quick settings that keeps the phone out of suspend, its subtitle and
    // a top bar icon saying when an app or a service already does (stayawake.js)
    ['stayawake', null, (m, extension) => new StayAwake({
        makeToggle: onTap => new StayAwakeToggle(onTap, s => extension.gettext(s), extension.dir),
        onOpen: callback => {
            const menu = Main.panel.statusArea.quickSettings.menu;
            const id = menu.connect('open-state-changed', (_menu, open) => open && callback());
            return () => menu.disconnect(id);
        },
        hookPowerKey,
        isLocked,
        lock,
        gettext: s => extension.gettext(s),
        appName: id => Shell.AppSystem.get_default().lookup_app(`${id}.desktop`)?.get_name() ?? id,
    })],
];

// PowerKeyWake's panel: off is any power save mode but ON (standby, suspend, off)
function powerSaveMode() {
    const monitors = global.backend.get_monitor_manager();
    return {
        isOff: () => !!Meta.PowerSaveMode && monitors.power_save_mode !== Meta.PowerSaveMode.ON,
        onChanged(callback) {
            if (!Meta.PowerSaveMode)
                return () => {};
            const id = monitors.connect('power-save-mode-changed', callback);
            return () => monitors.disconnect(id);
        },
    };
}

// What the rotation suggestion needs of the shell (RotationSuggestion's `conditions`): the screen on and unlocked, touch
// mode, the phone's own panel alone, an app in front. connect(callback) says when any of it may have changed.
function rotationConditions() {
    const monitors = global.backend.get_monitor_manager();
    const seat = global.stage.context.get_backend().get_default_seat();
    return {
        ok() {
            const front = global.display.focus_window;
            return !Main.screenShield?.locked && !Main.sessionMode.isLocked &&
                (!Meta.PowerSaveMode || monitors.power_save_mode === Meta.PowerSaveMode.ON) &&
                seat.touch_mode && Main.layoutManager.monitors.length === 1 &&
                monitors.get_monitors().some(m => m.is_builtin()) &&
                !!front && !front.minimized && front.get_window_type() === Meta.WindowType.NORMAL;
        },
        connect(callback) {
            const watch = [
                [global.display, 'notify::focus-window'], [Main.layoutManager, 'monitors-changed'],
                [seat, 'notify::touch-mode'], [Main.screenShield, 'locked-changed'],
                ...Meta.PowerSaveMode ? [[monitors, 'power-save-mode-changed']] : [],
            ].filter(([object]) => object).map(([object, signal]) => [object, object.connect(signal, callback)]);
            return () => watch.forEach(([object, id]) => object.disconnect(id));
        },
    };
}

function startFeedbackd() {
    Gio.DBus.session.call('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus',
        'StartServiceByName', new GLib.Variant('(su)', ['org.sigxcpu.Feedback', 0]), null,
        Gio.DBusCallFlags.NONE, -1, null, null);
}

// The session starts on GNOME's lock screen: GDM logs the owner in automatically, and without this the phone came up
// unlocked (measured on the 6T, 2026-12-05). The stage stays hidden (holdStartup(), patches/gnome-shell/0004) until the
// lock screen is up; the atoll mode's lockedStartup (0006) never shows it otherwise, and ends the session when the
// lock screen did not come up within 120 s. Only at startup: the extension stays enabled on the lock screen
// (session-modes), so it is not enabled again by an unlock. holdStartup() returns the release; lockAtStartup(release)
// locks and releases the hold once the lock screen is shown.
function holdAtStartup() {
    if (!Main.layoutManager._startingUp)
        return null;
    return Main.layoutManager.holdStartup?.() ?? (() => {});
}

function lockAtStartup(release) {
    // GNOME Shell has a lock screen only with GDM and systemd (LoginManager.canLock()): without one the hold stays
    if (!Main.screenShield) {
        console.error('Atoll: no lock screen to start on (no GDM?): the stage stays hidden');
        return;
    }
    if (Main.screenShield.locked) {
        release();
        return;
    }
    // A shell without holdStartup() (no VibeOS patch 0004: Fedora's GNOME Mobile, Debian's own) loads extensions while
    // its startup animation may already run, and a lock in the middle of it hid the overview whose first allocation the
    // animation awaits: the startup never completed (atoll/sim on Fedora, 2026-12-10, not on every start). There is no
    // hidden stage to keep on such a shell anyway, so it locks once the startup is complete
    if (!Main.layoutManager.holdStartup && Main.layoutManager._startingUp) {
        const id = Main.layoutManager.connect('startup-complete', () => {
            Main.layoutManager.disconnect(id);
            lockAtStartup(release);
        });
        return;
    }
    const id = Main.screenShield.connect('lock-screen-shown', () => {
        Main.screenShield.disconnect(id);
        release();
    });
    Main.screenShield.lock(false);
    console.log(`Atoll: locked at startup: ${Main.screenShield.locked}`);
}

// A held startup has no startup animation, so the overview's controls are first allocated when a gesture first shows
// the overview, and that gesture found none of the boxes it takes its distance from: from then on every swipe from the
// bottom edge logged "Invalid position" and a swipe up and back down left the overview over the app (the 6T's first
// Atoll session, 2026-12-05; atoll/tests/gestures.sh). The controls are laid out before the gesture reads them.
// fixed upstream in VibeOS: patches/gnome-shell/0010 (pulpoff/vibeos#56); remove once /opt/gnome-mobile carries it
function layOutBeforeOverviewGesture() {
    const controls = Main.overview._overview?.controls;
    if (!controls?.overviewGestureBegin || !controls.layoutManager?.getWorkspacesBoxForState)
        return null;
    const begin = controls.overviewGestureBegin;
    controls.overviewGestureBegin = function (...args) {
        if (!this.layoutManager.getWorkspacesBoxForState(ControlsState.HIDDEN))
            this.get_allocation_box();
        return begin.apply(this, args);
    };
    return () => delete controls.overviewGestureBegin;
}

// The phone's app grid has no dash, so GNOME Shell Mobile keeps no favourites there (AppFavorites.reload() returns early
// in the XSMALL size class), and the grid leaves out every favourite, for the dash shows them. But reload() returns
// without forgetting the favourites it loaded before the size class became XSMALL, and those apps were in neither:
// Epiphany, Nautilus, Software and Calculator, the apps Atoll switches to, were missing from the grid (VibeOS's
// gnome-shell 51.1.mobile.22 in atoll/sim, 2026-12-10; Fedora's 51.2.mobile.8 came up XSMALL and had none).
// Upstream report: atoll-os/linux-fajita#18, to file by hand with gnome-shell-mobile; remove once it is fixed there
function forgetFavoritesOnPhone() {
    const favorites = AppFavorites.getAppFavorites();
    if (typeof favorites.reload !== 'function' || Layout.SizeClass?.XSMALL === undefined)
        return null;
    favorites.reload = function () {
        if (Main.layoutManager.size_class === Layout.SizeClass.XSMALL)
            this._favorites = {};
        return Object.getPrototypeOf(this).reload.call(this);
    };
    const update = () => {
        favorites.reload();
        favorites.emit('changed');
    };
    update();
    return () => {
        delete favorites.reload;
        update();
    };
}

export default class AtollExtension extends Extension {
    async enable() {
        const run = this._run = {};
        this._parts = [];
        this._running = [];
        this._skipped = [];
        this._started = false;
        // what this machine is: a handset (the 6T) or a computer. The phone's parts are left out on a computer, and so
        // is the locked startup: a desktop's user logs in themselves and does not come to a lock screen (chassis.js)
        const handset = isHandset(this.getSettings());
        this._handset = handset;
        try {
            // after mutter's prefs have the reset: the tracker lays out again and gives each window its workspace
            resetStackLeftovers(undefined, () => GLib.idle_add(GLib.PRIORITY_DEFAULT_IDLE, () => {
                Main.wm.workspaceTracker?._redoLayout?.();
                return GLib.SOURCE_REMOVE;
            }));
        } catch (e) {
            console.error(`Atoll: workspace settings not reset: ${e}`);
        }
        this._restoreOverviewGesture = layOutBeforeOverviewGesture();
        this._restoreFavorites = forgetFavoritesOnPhone();
        // locked first, before anything awaits: a lock that came while the startup animation ran left that animation
        // unfinished, and the startup never completed (Debian's gnome-shell 51 in CI, 2026-12-06); a shell without
        // holdStartup() locks once its startup is complete (lockAtStartup). Fails closed: locked even when nothing of
        // VibeOS's can be imported. Only on a phone: a computer's session starts unlocked, the way its user left it
        if (handset) {
            const release = holdAtStartup();
            if (release)
                lockAtStartup(release);
        }
        const VIBEOS = this.dir.get_parent().get_child('shell@vibeos').get_uri();
        // the parts that need a phone are not even imported on a computer
        const wanted = [];
        for (const part of PARTS) {
            const [name, , , {phoneOnly} = {}] = part;
            if (phoneOnly && !handset)
                this._skipped.push(name);
            else
                wanted.push(part);
        }
        // imported together, each started as soon as it and the ones before it are in: componentsync waits for none
        const imports = wanted.map(([name, file, , {optional} = {}]) => file === null ? Promise.resolve(null) :
            import(`${VIBEOS}/${file}`).catch(e => {
                if (optional) {
                    console.log(`Atoll: no ${file} in shell@vibeos (${e.message})`);
                    return null;
                }
                console.error(`Atoll: ${name}: cannot import ${VIBEOS}/${file}: ${e}`);
                return undefined;
            }));
        for (const [i, [name, , make]] of wanted.entries()) {
            const module = await imports[i];
            // disable() may have run while the import was pending, and enable() again after it
            if (this._run !== run)
                return;
            if (module === undefined)
                continue;
            try {
                this._parts.push(make(module, this));
                this._running.push(name);
            } catch (e) {
                console.error(`Atoll: ${name} did not start: ${e}`);
            }
        }
        this._started = true;
        console.log(`Atoll: ${this._running.length} of ${PARTS.length} parts running: ${this._running.join(' ')} ` +
            `(${GLib.get_monotonic_time()})`);
        if (this._skipped.length)
            console.log(`Atoll: ${this._skipped.length} of ${PARTS.length} parts skipped (not a handset): ` +
                `${this._skipped.join(' ')}`);
    }

    disable() {
        this._run = null;
        this._restoreOverviewGesture?.();
        this._restoreOverviewGesture = null;
        this._restoreFavorites?.();
        this._restoreFavorites = null;
        for (const part of this._parts?.reverse() ?? [])
            part.destroy();
        this._parts = [];
        this._running = [];
        this._skipped = [];
        this._started = false;
    }
}
