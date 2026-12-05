// What the keys that open an app open (Settings > System > Gestures): a double press of the power key (power.js) and
// the side button (keys.js AppSwitchKey). vibeos.Shell power-double-press-app and side-key-app hold a desktop file id,
// 'recents' (the side button only) or '' for nothing, and are read at each press, so a change in Settings counts at
// once. An app that is not installed counts as nothing for the double press, and as recent apps for the side button,
// the button's job before it could open an app.
//
// An app opens the way Android opens the one a key asks for: the shade and recents close, the screen is on (power.js
// wakes it for the double press), and on a locked phone the bouncer comes up first and the app opens once the phone
// is unlocked, as KeyguardManager.requestDismissKeyguard has it.
//
// Holding the power key opens the power menu (power.js), or talks to Agent (Vibe), as Android 17's "Press & hold power
// button" has it: vibeos.Shell power-key-hold, 'power-menu' or 'vibe' (Settings > System > Gestures), the power menu
// by default and Vibe only when the user picks it (owner, 11-28). Read at each press. Held for Vibe, Agent listens from
// the long press, through any pause while the key is held, and once it is let go until the speaker pauses, as
// Android's assistant listens on; then it answers. Agent is told through its
// GApplication action "hold" ((bb): held, locked), which D-Bus activation queues for it while it starts. On an
// unlocked phone its window opens as an app a key opens; on a locked one nothing is unlocked and no window shows:
// Agent listens and answers aloud, and only reads (no alarm set, no call, no message) until the phone is unlocked.
// Which app the hold talks to is vibeos.Shell power-hold-app (a desktop file id, Vibe's by default): an assistant that
// takes the two actions on the bus name and object path GApplication derives from its id. Only an app whose desktop
// file says DBusActivatable=true arms the hold: the first "hold" has to wait for it through D-Bus activation, which a
// locked phone, with no window to open, cannot do otherwise. Any other app leaves the power menu.
// A hold that becomes part of a chord (volume up for the power menu, chord.js) is given up: Agent's "hold-cancel"
// stops the listening and drops what was heard.
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Shell from 'gi://Shell';

const DOUBLE_PRESS_KEY = 'power-double-press-app';
const SIDE_KEY = 'side-key-app';
const HOLD_KEY = 'power-key-hold';
const HOLD_APP_KEY = 'power-hold-app';
const RECENTS = 'recents';
const AGENT = 'vibeos.Agent.desktop';

// a desktop file id's GApplication: its bus name, and the object path g_application_id_to_object_path () makes of it
function gapplication(desktopId) {
    const name = desktopId.replace(/\.desktop$/, '');
    return {name, path: `/${name.replace(/\./g, '/').replace(/-/g, '_')}`};
}

export class KeyLaunch {
    // @service: service.js's Service (launchApp, toggleRecents); @keyguard; @power: power.js's Power (interactive);
    // @shade: closed for the app
    constructor({service, keyguard, power, shade}) {
        this._service = service;
        this._keyguard = keyguard;
        this._power = power;
        this._shade = shade;
        const schema = Gio.SettingsSchemaSource.get_default()?.lookup('vibeos.Shell', true);
        this._settings = schema ? new Gio.Settings({settings_schema: schema}) : null;
    }

    // a key's value, or null when the installed schema is older than the key
    _value(key) {
        return this._settings?.settings_schema.has_key(key) ? this._settings.get_string(key) : null;
    }

    _app(id) {
        return id ? Shell.AppSystem.get_default().lookup_app(id) : null;
    }

    // power.js: whether a second press of the power key opens an app (the first press's lock then waits for it)
    get doublePressArmed() {
        return !!this._app(this._value(DOUBLE_PRESS_KEY));
    }

    // the power key's second press, the screen already waking
    doublePress() {
        const app = this._app(this._value(DOUBLE_PRESS_KEY));
        if (app)
            this._open(app, 'power key double press');
    }

    // power.js: whether holding the power key talks to Agent (else it opens the power menu): Vibe picked, and the app
    // installed and D-Bus activatable
    get holdArmed() {
        return this._value(HOLD_KEY) === 'vibe' && !!this._holdApp()?.get_app_info()?.get_boolean('DBusActivatable');
    }

    // the app the hold talks to: power-hold-app's, Vibe when the installed schema is older than the key
    _holdApp() {
        return this._app(this._value(HOLD_APP_KEY) ?? AGENT);
    }

    // the power key held long enough (held), and let go (!held): Agent listens from the one until the speaker pauses
    // after the other
    hold(held) {
        if (held) {
            // the phone as it is at the hold's start: a hold begun locked stays a locked one to its end
            this._holdLocked = this._keyguard.showing;
            // and the app as well: a setting changed during the hold does not split it between two apps
            this._holdTarget = this._holdApp()?.get_id() ?? AGENT;
            log(`vibeos: power key held: Agent listens${this._holdLocked ? ', the phone locked' : ''}`);
            if (!this._holdLocked) {
                if (this._shade?.isOpen)
                    this._shade.close();
                if (this._service.navigation.recentsShown)
                    this._service.navigation.recentsBack();
                this._service.launchApp(this._app(this._holdTarget));
            }
        }
        // after the launch's own activation, on the same connection: Agent gets them in this order
        this._agentAction('hold', [new GLib.Variant('(bb)', [held, !!this._holdLocked])], e =>
            log(`vibeos: Agent's hold (${held}): ${e.message}`));
    }

    // the hold given up before the key's up: Agent stops listening and sends nothing. An Agent without the action
    // (older than the chord's) is let go instead, as at the key's up: it sends what it heard, mostly nothing
    cancelHold() {
        log('vibeos: power key hold given up: Agent stops');
        this._agentAction('hold-cancel', [], e => {
            log(`vibeos: Agent's hold-cancel: ${e.message}`);
            this.hold(false);
        });
    }

    // one of Agent's GApplication actions, with its parameter ([] for none); onError(e) if Agent refuses it
    _agentAction(name, parameter, onError) {
        const {name: busName, path} = gapplication(this._holdTarget ?? AGENT);
        Gio.DBus.session.call(busName, path, 'org.freedesktop.Application', 'ActivateAction',
            new GLib.Variant('(sava{sv})', [name, parameter, {}]),
            null, Gio.DBusCallFlags.NONE, -1, null, (bus, res) => {
                try {
                    bus.call_finish(res);
                } catch (e) {
                    onError(e);
                }
            });
    }

    // a press of the side button: with the screen on only, as before it could open an app
    sideKey() {
        if (!this._power.interactive)
            return;
        const value = this._value(SIDE_KEY) ?? RECENTS;
        if (value === '')
            return;
        const app = value === RECENTS ? null : this._app(value);
        if (app)
            this._open(app, 'side button');
        else if (!this._keyguard.showing)
            this._service.toggleRecents();
    }

    _open(app, why) {
        log(`vibeos: ${why}: ${app.get_id()}${this._keyguard.showing ? ', after the unlock' : ''}`);
        if (this._shade?.isOpen)
            this._shade.close();
        if (this._service.navigation.recentsShown)
            this._service.navigation.recentsBack();
        this._keyguard.dismissThen(() => this._service.launchApp(app));
    }

    destroy() {
        this._settings = null;
    }
}
