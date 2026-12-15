// lock-delay.sh's automation script, inside GNOME Shell started with --mode=atoll. The screen shield is told the
// system suspends and resumes as logind's PrepareForSleep says it, and the wall clock is moved instead of waiting:
//   A  lock-delay 0 ("Screen Turns Off"): a suspend locks at once, as upstream does
//   B  lock-delay 60: a suspend blanks without locking, and waking within the delay goes back to the session
//   C  the same, waking after the delay: locked. The lock timeout runs on the monotonic clock, which stands still
//      while the phone sleeps, so it cannot say this alone
//   D  the same, the clock set back while asleep: locked
//   E  lock-enabled off: a suspend neither blanks nor locks
//   F  idle: the session going idle locks after the delay too when a suspend came in between
import GLib from 'gi://GLib';
import Gio from 'gi://Gio';
import Meta from 'gi://Meta';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

const say = (...a) => console.log(['TEST', ...a].join(' '));
let failures = 0;
function check(name, ok, detail = '') {
    say(ok ? 'PASS' : 'FAIL', name, detail);
    if (!ok)
        failures++;
}
const sleep = ms => new Promise(resolve => GLib.timeout_add(GLib.PRIORITY_DEFAULT, ms, () => {
    resolve();
    return GLib.SOURCE_REMOVE;
}));
async function until(test, ms = 5000) {
    for (let waited = 0; !test() && waited < ms; waited += 50)
        await sleep(50);
    return test();
}

const IDLE = 3; // GnomeSession.PresenceStatus.IDLE

// the wall clock as the shield reads it, moved by `offset` microseconds
const realTime = GLib.get_real_time;
let offset = 0;
GLib.get_real_time = () => realTime() + offset;

const settings = new Gio.Settings({schema_id: 'org.gnome.desktop.screensaver'});
const shield = () => Main.screenShield;
const state = () => `active=${shield().active} locked=${shield().locked}`;

async function backToSession() {
    shield().deactivate(false);
    await until(() => !shield().active && !shield().locked);
    offset = 0;
}

async function suspendAndResume(advance) {
    shield()._prepareForSleep(null, true);
    await until(() => shield().active || shield().locked, 3000);
    const asleep = state();
    offset += advance;
    shield()._prepareForSleep(null, false);
    await until(() => !shield().active || shield().locked, 3000);
    return asleep;
}

let started = false;
export function init() {
    if (!Main.layoutManager._startingUp) {
        GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
            run().catch(e => {
                logError(e);
                Meta.exit(Meta.ExitCode.ERROR);
            });
            return GLib.SOURCE_REMOVE;
        });
    }
    GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 300, () => {
        if (!started) {
            say('FAIL', 'the startup never completed');
            Meta.exit(Meta.ExitCode.ERROR);
        }
        return GLib.SOURCE_REMOVE;
    });
}

export async function run() {
    if (started)
        return;
    started = true;

    offset = 3600 * 1e6;
    check('the clock can be moved', GLib.get_real_time() - realTime() > 3500 * 1e6);
    offset = 0;
    settings.set_boolean('lock-enabled', true);

    // Atoll locks at startup; logind's Unlock does the same as this
    await until(() => shield().locked, 3000);
    await backToSession();
    check('the session starts unlocked here', !shield().active && !shield().locked, state());

    settings.set_uint('lock-delay', 0);
    shield()._prepareForSleep(null, true);
    await until(() => shield().locked, 3000);
    check('A: delay 0, a suspend locks at once', shield().locked, state());
    await backToSession();

    settings.set_uint('lock-delay', 60);
    let asleep = await suspendAndResume(10 * 1e6);
    check('B: delay 60, asleep: blanked, not locked', asleep === 'active=true locked=false', asleep);
    check('B: woken after 10 s: back in the session', !shield().active && !shield().locked, state());
    await backToSession();

    asleep = await suspendAndResume(61 * 1e6);
    check('C: delay 60, woken after 61 s: locked', shield().locked, `${asleep} -> ${state()}`);
    await backToSession();

    asleep = await suspendAndResume(-3600 * 1e6);
    check('D: delay 60, the clock set back: locked', shield().locked, `${asleep} -> ${state()}`);
    await backToSession();

    settings.set_boolean('lock-enabled', false);
    shield()._prepareForSleep(null, true);
    await sleep(500);
    check('E: lock-enabled off: a suspend neither blanks nor locks', !shield().active && !shield().locked, state());
    shield()._prepareForSleep(null, false);
    settings.set_boolean('lock-enabled', true);

    shield()._onStatusChanged(IDLE);
    await sleep(200);
    offset += 61 * 1e6;
    shield()._onUserBecameActive();
    await until(() => shield().locked, 3000);
    check('F: idle, a suspend of 61 s in between: locked', shield().locked, state());
    await backToSession();

    say(failures ? `${failures} FAILED` : 'ALL PASSED');
    Meta.exit(failures ? Meta.ExitCode.ERROR : Meta.ExitCode.SUCCESS);
}
