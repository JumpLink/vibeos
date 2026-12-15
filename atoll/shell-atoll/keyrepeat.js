// Which keys are held down right now, and how long each of them has been.
//
// Origin: VibeOS's extension/keyrepeat.js (https://github.com/pulpoff/vibeos), GPL-2.0-or-later, copied as Atoll's
// own part. Changed from the original: the shell's own way of seeing the keys is used (the stage's key events) where
// VibeOS's extension saw them through the grabs it made for its power key and its volume keys, and the part keeps
// the keys that are held instead of answering one question about one key.
//
// mutter makes a held key repeat, as org.gnome.desktop.peripherals.keyboard says: a key still down `delay` ms after
// its press repeats every `interval` ms until it is let go. mutter repeats a key from its own state of the keys,
// whatever becomes of the key's events after it, so a repeat is the shell's one sign that a key is really still down: a
// key whose release never reached the shell (a grab that never asked for it, a release taken by another binding mode
// than the press's) stops repeating all the same.
//
// A key that is not held any more is one whose release was seen, or one whose repeat is overdue: the repeat is not
// coming, so the key was let go. A key the user pressed since is a key that mutter repeats instead, so the key before
// it has no repeats of its own and nothing says it was let go: it is held until its release is seen.
//
// The keys are the shell's own: the stage's key events, which every key reaches (a grab may take one away, and then
// the shell hears nothing of it, and the key is not held as far as the shell knows).
import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

export const SCHEMA = 'org.gnome.desktop.peripherals.keyboard';
// a repeat this much later than it was due is one that is not coming: the key was let go
export const REPEAT_SLACK_MS = 250;

let settings;

// {delay, interval, slack} in ms, or null when keys do not repeat (or the schema is not installed): then only a key's
// release says it was let go
export function keyRepeat(settingsObject = null) {
    if (!settingsObject) {
        if (settings === undefined) {
            const schema = Gio.SettingsSchemaSource.get_default()?.lookup(SCHEMA, true);
            settings = schema ? new Gio.Settings({settings_schema: schema}) : null;
        }
        settingsObject = settings;
    }
    if (!settingsObject?.get_boolean('repeat'))
        return null;
    return {
        delay: settingsObject.get_uint('delay'),
        interval: settingsObject.get_uint('repeat-interval'),
        slack: REPEAT_SLACK_MS,
    };
}

// whether a key pressed and not let go is down still at `now` (ms), from when it was last seen (its press, or its last
// repeat: `repeated`) and the key pressed since (`other`: another key took the repeat over, and nothing is overdue)
// @repeat: the autorepeat's settings ({delay, interval, slack}), or null when keys do not repeat; the settings are
//          read when it is not given
export function stillDown(seenAt, repeated, now, other = false, repeat = undefined) {
    const r = repeat === undefined ? keyRepeat() : repeat;
    if (!r || other)
        return true;
    return now - seenAt <= (repeated ? r.interval : r.delay) + r.slack;
}

// The keys that are held down, as the shell's events say: a press puts a key in, a release takes it out, and a repeat
// says the key is still down even if its release never came.
//
// The events are the shell's own: the stage's captured key events. Every part that wants to know whether a key is held
// asks this one, so that a key's hold is counted once and in one place.
//
// The clock is the monotonic one, in milliseconds, as GLib.get_monotonic_time() gives it (microseconds, divided).
export class KeyRepeat {
    // @now: () => milliseconds on a monotonic clock; @repeat: {delay, interval, slack} or null, the autorepeat's
    //          settings (keyRepeat() reads them when it is not given)
    constructor({now = () => GLib.get_monotonic_time() / 1000, repeat = undefined} = {}) {
        this._now = now;
        this._repeat = repeat;
        this._keys = new Map();       // the keyval -> {at, seen, repeated}: its press, the last time it was seen down
        this._stage = null;
    }

    // The keys the shell sees pressed and released. The stage's captured events: a key that a grab takes away reaches
    // the shell not at all, and the shell cannot say then that the key is held.
    watch(stage) {
        if (this._stage)
            return;
        this._stage = stage;
        this._stage.connectObject('captured-event', (_stage, event) => this._onEvent(event), this);
    }

    _onEvent(event) {
        const type = event.type();
        if (type !== Clutter.EventType.KEY_PRESS && type !== Clutter.EventType.KEY_RELEASE)
            return;
        const keyval = event.get_key_symbol();
        if (type === Clutter.EventType.KEY_RELEASE) {
            this._keys.delete(keyval);
            return;
        }
        const at = this._now();
        const repeated = !!(event.get_flags() & Clutter.EventFlags.FLAG_REPEATED);
        const key = this._keys.get(keyval);
        if (!key) {
            this._keys.set(keyval, {at, seen: at, repeated: false});
            return;
        }
        // a repeat: the key is still down. mutter repeats only the key pressed last, so a key that another key was
        // pressed after has no repeats of its own any more
        key.seen = at;
        key.repeated = true;
    }

    // Whether a key is held down right now: its release was seen, or its repeat is overdue (the key was let go), or
    // another key was pressed since, and mutter repeats that one instead.
    // @keyval: the key (a Clutter keyval)
    held(keyval, at = null) {
        const key = this._keys.get(keyval);
        if (!key)
            return false;
        const now = at ?? this._now();
        // another key pressed after this one: mutter's repeats went to that one, so nothing says this key was let go
        const other = [...this._keys.values()].some(other => other.at > key.at);
        return stillDown(key.seen, key.repeated, now, other, this._repeat);
    }

    // The keys that are held down right now, as their keyvals
    heldKeys(at = null) {
        return [...this._keys.keys()].filter(keyval => this.held(keyval, at));
    }

    destroy() {
        if (this._stage) {
            this._stage.disconnectObject(this);
            this._stage = null;
        }
        this._keys.clear();
    }
}
