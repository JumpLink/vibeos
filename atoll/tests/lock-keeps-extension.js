// lock-keeps-extension.sh's automation script, inside GNOME Shell Mobile started with --mode=atoll:
//   A  locked at startup, shell@atoll is active (its metadata names unlock-dialog)
//   B  unlocked, then locked again: shell@atoll stays active, with the same running parts, while locked
//   C  unlocked again: still the same parts
// The unlock-dialog mode had GNOME's default list of mode extensions (none), so every lock disabled shell@atoll and
// every unlock enabled it anew: the Stay Awake tile's hold was given back, and on the lock screen the power key went
// to gsd-media-keys, which suspended the phone (the 6T, 2026-12-15, music playing).
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {ExtensionState} from 'resource:///org/gnome/shell/misc/extensionUtils.js';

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

const atoll = () => Main.extensionManager.lookup('shell@atoll');
const active = () => atoll()?.state === ExtensionState.ACTIVE;
const parts = () => atoll()?.stateObj?._parts ?? [];
const describe = () => `${Main.sessionMode.currentMode}, state ${atoll()?.state}, ` +
    `${JSON.stringify(atoll()?.stateObj?._running ?? [])}`;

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

    await until(() => Main.screenShield.locked && active() && atoll().stateObj._started, 30000);
    check('A: locked at startup, shell@atoll is active', Main.screenShield.locked && active(), describe());

    Main.screenShield.deactivate(false);
    await until(() => !Main.screenShield.locked && Main.sessionMode.currentMode !== 'unlock-dialog');
    await until(() => active() && atoll().stateObj._started && parts().length > 0, 30000);
    const before = [...parts()];
    check('unlocked, shell@atoll runs its parts', before.length > 0, describe());

    Main.screenShield.lock(false);
    await until(() => Main.screenShield.locked && Main.sessionMode.currentMode === 'unlock-dialog');
    await sleep(1000);
    check('B: locked again, shell@atoll is still active', active(), describe());
    check('B: with the same parts', parts().length === before.length && parts().every((p, i) => p === before[i]),
        describe());

    Main.screenShield.deactivate(false);
    await until(() => !Main.screenShield.locked && Main.sessionMode.currentMode !== 'unlock-dialog');
    await sleep(1000);
    check('C: unlocked again, the same parts', active() && parts().length === before.length &&
        parts().every((p, i) => p === before[i]), describe());

    say(failures ? `${failures} FAILED` : 'ALL PASSED');
    Meta.exit(failures ? Meta.ExitCode.ERROR : Meta.ExitCode.SUCCESS);
}
