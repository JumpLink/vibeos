// An app that makes room for the keys itself while it runs: vibeos.Shell's HandleKeyboard (service.js). The desktop
// key X-Vibeos-Keyboard=overlay says it for good, and an app that can do it only with an optional helper (one that
// may be missing at run time) cannot ship it: without the helper its compose box would stay under the keys. Such an
// app claims the keys when it knows it can, and its windows are then what an overlay app's are (keyboardOverlays in
// keyboard.js): the keys over them with no slide, KeyboardOverlap and KeyboardMotion told for them.
//
// The claim is by app id, the way TakeVolumeKeys and FingerprintEnrolling are: the id Shell.WindowTracker gives the
// window, the same one its X-Vibeos-Keyboard is read from, so a claim and the desktop key name an app the same way.
// It is not by the caller's process: in a Flatpak sandbox the bus sees xdg-dbus-proxy, not the app, while the window
// tracker knows the window's app from its sandbox. Nor by a toplevel tag, which takes a patched mutter
// (OrientationTags) and a toolkit call few apps have. The claim lasts while its caller is on the bus: a crash, or an
// app that quits without giving it back, leaves no window uncovered.
import Gio from 'gi://Gio';

// the claims in force while the service runs, for keyboardOverlays
let current = null;

export function keyboardClaimed(appId) {
    return !!appId && !!current?._claims.has(appId);
}

export class KeyboardClaims {
    // changed(appId): an app's claim was made or ended
    constructor(changed) {
        this._claims = new Map();   // app id -> {sender, watch}
        this._changed = changed;
        current = this;
    }

    // HandleKeyboard(app_id, on) from invocation's sender; a claim of the same app by another caller is taken over
    handle(appId, on, invocation) {
        const had = this._claims.has(appId);
        this._end(appId);
        if (on) {
            const sender = invocation.get_sender();
            const watch = Gio.bus_watch_name_on_connection(invocation.get_connection(), sender,
                Gio.BusNameWatcherFlags.NONE, null, () => this._lost(appId, sender));
            this._claims.set(appId, {sender, watch});
        }
        if (had !== on) {
            console.log(`vibeos: ${appId} ${on ? 'makes room for the keyboard itself' : 'leaves the keyboard to the shell'}`);
            this._changed?.(appId);
        }
    }

    // the caller left the bus (the watch also calls this at once for a sender already gone)
    _lost(appId, sender) {
        if (this._claims.get(appId)?.sender !== sender)
            return;
        this._end(appId);
        console.log(`vibeos: ${appId} left the bus, the keyboard is the shell's again`);
        this._changed?.(appId);
    }

    _end(appId) {
        const claim = this._claims.get(appId);
        if (!claim)
            return;
        Gio.bus_unwatch_name(claim.watch);
        this._claims.delete(appId);
    }

    destroy() {
        for (const appId of [...this._claims.keys()])
            this._end(appId);
        this._changed = null;
        if (current === this)
            current = null;
    }
}
