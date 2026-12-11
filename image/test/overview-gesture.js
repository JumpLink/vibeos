// overview-gesture-test.sh's automation script, inside GNOME Shell Mobile after a held startup: two swipes from the
// bottom edge over an app's window, made with a virtual touchscreen of this shell's own.
//
//   C  up a little, then back below where it began: the app stays shown, the overview hidden
//   A  up to the middle of the screen: the overview is shown
//
// C runs first: it is the first time the overview is shown.
import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

const DIR = GLib.path_get_dirname(GLib.filename_from_uri(import.meta.url)[0]);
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

let device = null;
const now = () => GLib.get_monotonic_time();
function touchscreen() {
    device ??= global.stage.context.get_backend().get_default_seat()
        .create_virtual_device(Clutter.InputDeviceType.TOUCHSCREEN_DEVICE);
    return device;
}
// one finger along PATH over MS, a motion every 16 ms
async function swipe(path, ms) {
    touchscreen().notify_touch_down(now(), 0, ...path[0]);
    const legMs = ms / (path.length - 1);
    for (let leg = 1; leg < path.length; leg++) {
        const [x0, y0] = path[leg - 1];
        const [x1, y1] = path[leg];
        const steps = Math.max(2, Math.round(legMs / 16));
        for (let i = 1; i <= steps; i++) {
            await sleep(16);
            touchscreen().notify_touch_motion(now(), 0, x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps);
        }
    }
    await sleep(16);
    touchscreen().notify_touch_up(now(), 0);
}

export async function run() {
    const launcher = new Gio.SubprocessLauncher({
        flags: Gio.SubprocessFlags.STDIN_PIPE | Gio.SubprocessFlags.STDOUT_SILENCE,
    });
    // no portal answers on the test's bus (GTK waits for one), and the software renderer will do
    launcher.setenv('GDK_DEBUG', 'no-portals', true);
    launcher.setenv('GSK_RENDERER', 'cairo', true);
    const app = launcher.spawnv(['gjs', '-m', `${DIR}/overview-gesture-app.js`]);

    const window = () => global.display.list_all_windows().find(w => w.title === 'overview-gesture');
    await until(() => window()?.get_compositor_private()?.mapped, 120000);
    window()?.activate(global.get_current_time());
    await until(() => global.display.focus_window === window() && !Main.overview.visible, 10000);
    check('the app is up, focused and shown', global.display.focus_window === window() && !Main.overview.visible);
    await sleep(1000);

    const {x: mx, y: my, width: W, height: H} = Main.layoutManager.primaryMonitor;
    const bottom = [mx + W / 2, my + H - 2];
    await swipe([bottom, [mx + W / 2, my + H * 0.8], bottom], 900);
    await sleep(1500);
    check('C: up and back down leaves the app shown', !Main.overview.visible,
        `overview visible ${Main.overview.visible}`);

    await swipe([bottom, [mx + W / 2, my + H * 0.45]], 400);
    await until(() => Main.overview.visible && !Main.overview.animationInProgress, 5000);
    check('A: a swipe up from the bottom edge shows the overview', Main.overview.visible,
        `overview visible ${Main.overview.visible}`);

    app.get_stdin_pipe().write_all(new TextEncoder().encode('quit\n'), null);
    say(failures ? `${failures} FAILED` : 'ALL PASSED');
    Meta.exit(failures ? Meta.ExitCode.ERROR : Meta.ExitCode.SUCCESS);
}
