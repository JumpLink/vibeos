// The power key wakes a phone whose panel is off, as on Android and iOS, and nothing more.
//
// gsd-media-keys takes every press for power-button-action ('suspend' on a phone). A press on the dark lock screen is
// user activity too, so gsd-power turned the panel on, and gsd-media-keys suspended the phone at once: it took a second
// press to wake it (journal of the 6T, 2026-12-15 18:10:44: PowerSaveMode 0, gsd-media-keys' suspend 80 ms later,
// PowerSaveMode 3). The shell now keeps such a press from gsd-media-keys and asks for the panel as the lock screen does
// for a notification (WakeUpScreen, which gsd-power answers).
//
// A press within WAKE_GRACE_MS after the panel came on counts as waking too: gsd-power may turn it on before the shell
// hands the key on.
import GLib from 'gi://GLib';

export const WAKE_GRACE_MS = 500;

export class PowerKeyWake {
    // hookPowerKey (handler) => restore or null: handler() is called on each power key press and returns true when
    //                           the press is taken from gsd-media-keys
    // panel        {isOff() => the panel is off, onChanged(callback) => disconnect}
    // wake         () => asks for the panel to come on
    // now          () => milliseconds on a monotonic clock
    constructor({hookPowerKey, panel, wake, now = () => GLib.get_monotonic_time() / 1000}) {
        this._panel = panel;
        this._wake = wake;
        this._now = now;
        this._onAt = -Infinity;
        this._wasOff = panel.isOff();
        this._unwatch = panel.onChanged(() => {
            const off = panel.isOff();
            if (this._wasOff && !off)
                this._onAt = this._now();
            this._wasOff = off;
        });
        this._restore = hookPowerKey(() => this._press());
        if (!this._restore)
            console.error('Atoll: power key: cannot be taken; a press on the dark screen suspends at once');
    }

    _press() {
        if (this._panel.isOff()) {
            this._wake();
            return true;
        }
        return this._now() - this._onAt < WAKE_GRACE_MS;
    }

    destroy() {
        this._restore?.();
        this._restore = null;
        this._unwatch?.();
        this._unwatch = null;
    }
}
