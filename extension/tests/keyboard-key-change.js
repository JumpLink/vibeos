// An app's X-Vibeos-Keyboard changed in its desktop file while the shell runs, in a headless GNOME Shell of the test's
// own (keyboard-key-change.sh runs it as the shell's automation script, and writes the app's desktop file first, with
// no X-Vibeos-Keyboard). The shell keeps an app's info from when it first met the app, and a key of VibeOS's own is
// no reason for it to read the file again (shell-app-system.c, app_is_stale): the keyboard reads the file itself.
//
//   A  the app as the shell first met it: no key, so neither fitted nor overlaid.
//   B  X-Vibeos-Keyboard=fit added to the file: the keyboard fits the app, with no restart of the shell.
//   C  the key changed to overlay: the app is overlaid.
//   D  the key taken out again: neither.
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Shell from 'gi://Shell';

export const METRICS = {};
const DIR = GLib.path_get_dirname(GLib.filename_from_uri(import.meta.url)[0]);
const ID = 'test.vibeos.KeyboardLate.desktop';
let failures = 0;
const say = (...a) => print('TEST', ...a);
function check(name, ok, detail = '') {
    say(ok ? 'PASS' : 'FAIL', name, detail);
    if (!ok)
        failures++;
}
const sleep = ms => new Promise(resolve => GLib.timeout_add(GLib.PRIORITY_DEFAULT, ms, () => {
    resolve();
    return GLib.SOURCE_REMOVE;
}));

// the desktop file rewritten, and the shell's own rescan of the installed apps waited for, as a running shell has it
async function rewrite(appSystem, key) {
    const path = GLib.build_filenamev([GLib.get_user_data_dir(), 'applications', ID]);
    const lines = ['[Desktop Entry]', 'Type=Application', 'Name=Keyboard Late', 'Exec=true'];
    if (key)
        lines.push(`X-Vibeos-Keyboard=${key}`);
    const changed = new Promise(resolve => {
        const id = appSystem.connect('installed-changed', () => {
            appSystem.disconnect(id);
            resolve(true);
        });
        GLib.timeout_add(GLib.PRIORITY_DEFAULT, 20000, () => {
            resolve(false);
            return GLib.SOURCE_REMOVE;
        });
    });
    GLib.file_set_contents(path, `${lines.join('\n')}\n`);
    const seen = await changed;
    await sleep(200);
    return seen;
}

export async function run() {
    await sleep(1000);
    const kb = await import(`file://${DIR}/ext/keyboard/keyboard.js`);
    const appSystem = Shell.AppSystem.get_default();
    const app = appSystem.lookup_app(ID);
    check('A: the shell knows the app', !!app);
    check('A: no key, neither fitted nor overlaid', kb.keyboardKey(app) === null, String(kb.keyboardKey(app)));

    const steps = [['B', 'fit'], ['C', 'overlay'], ['D', null]];
    for (const [label, key] of steps) {
        const seen = await rewrite(appSystem, key);
        const now = appSystem.lookup_app(ID);
        const own = now?.get_app_info();
        say('INFO', `${label}: installed-changed ${seen ? 'seen' : 'not seen'}; the shell's own info says ` +
            `${own?.has_key('X-Vibeos-Keyboard') ? own.get_string('X-Vibeos-Keyboard') : 'nothing'}`);
        check(`${label}: the key is ${key ?? 'gone'}, with no restart`, kb.keyboardKey(now) === key,
            String(kb.keyboardKey(now)));
    }
    // a window-backed app, or none, has no desktop file to read
    check('no app, no key', kb.keyboardKey(null) === null);

    say(failures ? `FAILED ${failures}` : 'ALL PASSED');
    if (failures)
        throw new Error(`${failures} checks failed`);
}
