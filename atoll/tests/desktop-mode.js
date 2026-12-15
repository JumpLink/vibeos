// desktop-mode.sh's automation script, inside GNOME Shell started with --mode=atoll on a machine whose chassis says a
// computer (a stand-in for systemd-hostnamed): the phone's parts are left out, the rest runs, and the session starts
// unlocked (a computer's user logs in themselves).
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {ExtensionState} from 'resource:///org/gnome/shell/misc/extensionUtils.js';

// shell@atoll's parts, in the order it starts them (PARTS in shell-atoll/extension.js), and the phone's ones
const PARTS = ['keyrepeat', 'componentsync', 'keyboardshell', 'displaychange', 'cutout', 'language', 'gc', 'mipmaps',
    'framelog', 'oskfocus', 'sounds', 'keyhaptics', 'wordsuggestions', 'rotationsuggestion', 'bootloader',
    'sessionswitch', 'firstpin', 'flashlight', 'powerkey', 'stayawake'];
const PHONE_ONLY = ['keyboardshell', 'wordsuggestions', 'bootloader', 'sessionswitch', 'firstpin', 'flashlight'];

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
async function until(cond, ms) {
    const end = Date.now() + ms;
    while (Date.now() < end) {
        if (cond())
            return true;
        await sleep(100);
    }
    return cond();
}
const stateName = s => Object.keys(ExtensionState).find(k => ExtensionState[k] === s) ?? `${s}`;

// the chassis the test set (the shell runs under env -i, so it is handed in as an argument by the shell script)
const expectedChassis = () => ['desktop', 'laptop'].includes(GLib.getenv('ATOLL_TEST_CHASSIS')) ?
    GLib.getenv('ATOLL_TEST_CHASSIS') : 'desktop';

// the chassis of this machine, as the extension read it: hostname1's Chassis property
function chassisOf() {
    try {
        const reply = Gio.DBus.system.call_sync('org.freedesktop.hostname1', '/org/freedesktop/hostname1',
            'org.freedesktop.DBus.Properties', 'Get',
            new GLib.Variant('(ss)', ['org.freedesktop.hostname1', 'Chassis']), new GLib.VariantType('(v)'),
            Gio.DBusCallFlags.NONE, 2000, null);
        return reply.deepUnpack()[0].deepUnpack();
    } catch {
        return null;
    }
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
    const ext = uuid => Main.extensionManager.lookup(uuid);
    const chassis = chassisOf();
    check('the machine says it is a computer', chassis === 'desktop' || chassis === 'laptop', `chassis ${chassis}`);
    check('the chassis is the one the test set', chassis === expectedChassis(), `chassis ${chassis}`);
    // a computer's session starts unlocked: the extension does not lock it (the phone's locked startup)
    check('the session starts unlocked', !Main.screenShield.locked, `locked ${Main.screenShield.locked}`);
    check('the mode enables shell@atoll and nothing else',
        JSON.stringify(Main.sessionMode.enabledExtensions) === '["shell@atoll"]',
        JSON.stringify(Main.sessionMode.enabledExtensions));
    await until(() => ext('shell@atoll')?.state === ExtensionState.ACTIVE, 30000);
    const atoll = ext('shell@atoll');
    check('shell@atoll is active', atoll?.state === ExtensionState.ACTIVE,
        atoll ? `${stateName(atoll.state)} ${atoll.error ?? ''}` : 'not found');
    await until(() => atoll?.stateObj?._started, 30000);
    // the phone's parts are left out, the rest runs, in the same order
    const running = atoll?.stateObj?._running ?? [];
    const expected = PARTS.filter(name => !PHONE_ONLY.includes(name));
    check('the phone\'s parts do not run', PHONE_ONLY.every(name => !running.includes(name)),
        `running ${JSON.stringify(running)}`);
    check('the other parts run, in the same order', JSON.stringify(running) === JSON.stringify(expected),
        `${JSON.stringify(running)} for ${JSON.stringify(expected)}`);
    const skipped = atoll?.stateObj?._skipped ?? [];
    check('the phone\'s parts are logged as skipped',
        JSON.stringify(skipped) === JSON.stringify(PHONE_ONLY), JSON.stringify(skipped));
    say(failures ? `${failures} FAILED` : 'ALL PASSED');
    Meta.exit(failures ? Meta.ExitCode.ERROR : Meta.ExitCode.SUCCESS);
}
