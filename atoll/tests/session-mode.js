// session-mode.sh's automation script, inside GNOME Shell started with --mode=atoll: the session starts locked, the
// mode turns shell@atoll on, shell@vibeos (installed next to it) stays off, and after an unlock shell@atoll runs
// VibeOS's modules from it.
import Gcr from 'gi://Gcr';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {ExtensionState} from 'resource:///org/gnome/shell/misc/extensionUtils.js';
import {ControlsState} from 'resource:///org/gnome/shell/ui/overviewControls.js';

// shell@atoll's parts, in the order it starts them (PARTS in shell-atoll/extension.js)
const PARTS = ['keyrepeat', 'componentsync', 'keyboardshell', 'displaychange', 'cutout', 'language', 'gc', 'mipmaps',
    'framelog', 'oskfocus', 'sounds', 'keyhaptics', 'wordsuggestions', 'rotationsuggestion', 'bootloader',
    'sessionswitch', 'firstpin', 'flashlight', 'powerkey', 'stayawake'];
// the parts that need a phone ({phoneOnly: true} in shell-atoll/extension.js): they are left out on a computer
const PHONE_ONLY = ['keyboardshell', 'wordsuggestions', 'bootloader', 'sessionswitch', 'firstpin', 'flashlight'];

// the chassis of this machine, as the extension read it: hostname1's Chassis property. A machine that cannot be asked
// is a handset (the 6T), so every part runs.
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

let started = false;
export function init() {
    // a busy shell can complete its startup before this script is imported; run() then runs from here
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
    check('the session starts locked', Main.screenShield.locked && Main.sessionMode.currentMode === 'unlock-dialog',
        `locked ${Main.screenShield.locked}, mode ${Main.sessionMode.currentMode}`);
    check('the lock screen is shown', Main.screenShield.actor.visible);
    // the keyring's prompter: the shell's own, and off (every prompt cancelled) while locked, so that no password
    // dialog opens over the lock screen or in a window of GNOME's standalone gcr-prompter (componentsync.js)
    const keyring = () => Main.componentManager._allComponents?.keyring;
    const owner = () => {
        try {
            return Gio.DBus.session.call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus',
                'GetNameOwner', new GLib.Variant('(s)', ['org.gnome.keyring.SystemPrompter']), null,
                Gio.DBusCallFlags.NONE, -1, null).deepUnpack()[0];
        } catch {
            return null;
        }
    };
    const shellOwns = () => owner() === Gio.DBus.session.get_unique_name();
    await until(() => keyring() && !keyring()._enabled && shellOwns(), 10000);
    check("locked: the keyring's prompter is loaded and off", keyring() && !keyring()._enabled,
        keyring() ? `enabled ${keyring()._enabled}` : 'not loaded');
    check('locked: the shell owns org.gnome.keyring.SystemPrompter', shellOwns(), `owner ${owner()}`);
    check("locked: the components are the lock screen's",
        JSON.stringify(Main.componentManager._enabledComponents) === JSON.stringify(Main.sessionMode.components),
        `${JSON.stringify(Main.componentManager._enabledComponents)} for ${JSON.stringify(Main.sessionMode.components)}`);
    // the unlock (no password in a test): the shell's own end of an authenticated unlock
    Main.screenShield.deactivate(false);
    await until(() => !Main.screenShield.locked && Main.sessionMode.currentMode === 'atoll', 30000);
    check('the session mode is atoll after the unlock', Main.sessionMode.currentMode === 'atoll',
        Main.sessionMode.currentMode);
    await until(() => keyring()?._enabled, 10000);
    check("unlocked: the keyring's prompter is on", keyring()?._enabled === true);
    // a held startup has no startup animation, the step that opens the overview: the first unlock came to an empty
    // desktop with no app grid (the 6T, 0.2.0-preview1-rc1, 2026-12-13). Only GNOME Shell Mobile holds the startup
    if (Main.layoutManager.holdStartup) {
        const grid = () => Main.overview.visible &&
            Main.overview._overview?.controls?._stateAdjustment?.value === ControlsState.APP_GRID;
        await until(grid, 10000);
        check('unlocked with no window: the app grid is shown', grid(),
            `overview ${Main.overview.visible}, state ${Main.overview._overview?.controls?._stateAdjustment?.value}`);
    }
    // a prompt the prompter let go before it asked (Shell.KeyringPrompt ignores a cancel then) is cancelled when it
    // asks, and turning the prompter off a second time with it pending does not throw: on the 6T the shell's own
    // update and componentsync turned it off one after the other under such a prompt, the second threw, and password
    // dialogs came up (0.2.0-preview1-rc1, 2026-12-13). The prompter's own disable(), not componentsync's wrapper of
    // it, as the shell's update calls it. Only Atoll's GNOME Shell Mobile carries the fix ("keyring: Cancel a prompt
    // that asks after the prompter is off")
    if (Main.layoutManager.holdStartup) {
        const settle = (promise, ms) => Promise.race([promise, sleep(ms).then(() => 'no answer')]);
        const k = keyring();
        const modals = Main.modalCount;
        let prompt = null, thrown = null, answer = 'not asked';
        try {
            prompt = await settle(new Promise((resolve, reject) => Gcr.SystemPrompt.open_for_prompter_async(
                Gio.DBus.session.get_unique_name(), 10, null, (_o, res) => {
                    try {
                        resolve(Gcr.SystemPrompt.open_finish(res));
                    } catch (e) {
                        reject(e);
                    }
                })), 15000);
            const disable = Object.getPrototypeOf(k).disable;
            try {
                disable.call(k);
                disable.call(k);
            } catch (e) {
                thrown = e;
            }
            answer = await settle(new Promise((resolve, reject) => prompt.password_async(null, (_p, res) => {
                try {
                    resolve(prompt.password_finish(res));
                } catch (e) {
                    reject(e);
                }
            })), 15000);
        } catch (e) {
            answer = `${e}`;
        }
        const modalsAsked = Main.modalCount;
        if (prompt instanceof Gcr.SystemPrompt)
            prompt.close(null);
        k.enable();
        check("the keyring's prompter turns off twice under a prompt", !thrown, `${thrown ?? ''}`);
        check('a prompt that asks after the prompter is off is cancelled', answer === null, `${answer}`);
        check('and opens no dialog', modalsAsked === modals, `modal count ${modals} -> ${modalsAsked}`);
    }
    check('the mode enables shell@atoll and nothing else',
        JSON.stringify(Main.sessionMode.enabledExtensions) === '["shell@atoll"]',
        JSON.stringify(Main.sessionMode.enabledExtensions));
    await until(() => ext('shell@atoll')?.state === ExtensionState.ACTIVE, 30000);
    const atoll = ext('shell@atoll');
    check('shell@atoll is active', atoll?.state === ExtensionState.ACTIVE,
        atoll ? `${stateName(atoll.state)} ${atoll.error ?? ''}` : 'not found');
    const vibeos = ext('shell@vibeos');
    check('shell@vibeos is installed (the test would prove nothing without it)', Boolean(vibeos));
    check('shell@vibeos is not active', vibeos?.state !== ExtensionState.ACTIVE,
        vibeos ? stateName(vibeos.state) : 'not found');
    await until(() => atoll?.stateObj?._started, 30000);
    // every part of shell@atoll's table, each loaded from shell@vibeos and started (the test copies the whole extension).
    // The phone's parts are left out on a computer, where they mean nothing (shell-atoll/extension.js)
    const chassis = chassisOf();
    const expected = chassis === 'desktop' || chassis === 'laptop' ?
        PARTS.filter(name => !PHONE_ONLY.includes(name)) : PARTS;
    const running = JSON.stringify(atoll?.stateObj?._running ?? []);
    check('shell@atoll runs the parts of this machine', running === JSON.stringify(expected),
        `${running} for ${JSON.stringify(expected)} (chassis ${chassis})`);
    say(failures ? `${failures} FAILED` : 'ALL PASSED');
    Meta.exit(failures ? Meta.ExitCode.ERROR : Meta.ExitCode.SUCCESS);
}
