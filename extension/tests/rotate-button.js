// The rotation suggestion's button (rotatebutton.js) as it is drawn, in a headless GNOME Shell of the test's own
// (rotate-button.sh runs this as the shell's automation script). Touches come from a virtual touchscreen of this
// shell's; pictures go to shots/.
//
//   A  in each corner of the screen as it is laid out: in from the phone's right edge (8 dp) and up from its bottom
//      (28 dp) as the phone is held for that corner, a 44 dp circle, all on the screen
//   B  shown: faded in within 200 ms (and a little); the phone in it starts in the screen's other shape (the shape
//      the screen has to the eye, held a quarter turned) and turns, a quarter
//      turn clockwise for a positive angle (its right edge goes to the bottom); its accessible name "Rotate screen"
//   C  the owner's two cases as pictures: a portrait screen, the phone turned left: bottom left, turning clockwise; a
//      landscape screen, the phone turned back upright: top right, turning anticlockwise (start, halfway, turned)
//   D  a tap calls back, once
//   E  hidden with a fade: still there at first, gone after 300 ms; hidden at once: gone at once
import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Graphene from 'gi://Graphene';
import Shell from 'gi://Shell';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

export const METRICS = {};
const DIR = GLib.path_get_dirname(GLib.filename_from_uri(import.meta.url)[0]);
const PREFIX = GLib.getenv('ROTATE_SHOTS_PREFIX') ?? 'phone';
const EMULATED = !!GLib.getenv('VIBEOS_TEST_EMULATED');
let failures = 0;
const say = (...a) => print('TEST', ...a);
function check(name, ok, detail = '') {
    say(ok ? 'PASS' : 'FAIL', name, detail);
    if (!ok)
        failures++;
}
const sleep = ms => new Promise(resolve => GLib.timeout_add(GLib.PRIORITY_DEFAULT, ms * (EMULATED ? 4 : 1), () => {
    resolve();
    return GLib.SOURCE_REMOVE;
}));
async function until(cond, ms) {
    const end = Date.now() + ms * (EMULATED ? 4 : 1);
    while (Date.now() < end) {
        if (cond())
            return true;
        await sleep(20);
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
const centre = actor => {
    const [x, y] = actor.get_transformed_position();
    const [w, h] = actor.get_transformed_size();
    return [x + w / 2, y + h / 2];
};
async function tap(actor) {
    const [x, y] = centre(actor);
    touchscreen().notify_touch_down(now(), 0, x, y);
    await sleep(60);
    touchscreen().notify_touch_up(now(), 0);
    await sleep(150);
}

async function shot(name) {
    await sleep(100);
    const stream = Gio.File.new_for_path(`${DIR}/shots/${PREFIX}-${name}.png`)
        .replace(null, false, Gio.FileCreateFlags.NONE, null);
    await new Promise(resolve => new Shell.Screenshot().screenshot(false, stream, (o, res) => {
        try {
            o.screenshot_finish(res);
        } catch (e) {
            say('INFO', 'no picture', name, e.message);
        }
        stream.close(null);
        resolve();
    }));
}

const near = (a, b) => Math.abs(a - b) <= 1;

export async function run() {
    await sleep(1000);
    const units = await import(`file://${DIR}/ext/units.js`);
    units.geometry.start();
    const rb = await import(`file://${DIR}/ext/rotatebutton.js`);
    Main.overview.hide();
    await until(() => !Main.overview.visible, 10000);
    const m = Main.layoutManager.primaryMonitor;
    const wide = m.width > m.height;
    const {dp} = units;
    say('INFO', `screen ${m.width}x${m.height}, 44 dp = ${dp(44)} px`);

    // a screen to see the button over: light on the left, dark on the right, as an app's page and a film
    const backdrop = new St.Widget({x: m.x, y: m.y, width: m.width, height: m.height,
        style: 'background-color: #202124;'});
    backdrop.add_child(new St.Widget({width: m.width / 2, height: m.height,
        style: 'background-color: #dfe1e5;'}));
    Main.layoutManager.uiGroup.insert_child_above(backdrop, global.window_group);

    const taps = [];
    const button = new rb.RotateButton(() => taps.push(Date.now()));
    const actor = button.actor;
    const phone = actor.get_child();

    // A: the corners
    const size = dp(44), right = dp(8), bottom = dp(28);
    const want = {
        [rb.TOP_LEFT]: [right, bottom],                                 // the phone upside down
        [rb.TOP_RIGHT]: [m.width - bottom - size, right],               // its bottom on the right
        [rb.BOTTOM_RIGHT]: [m.width - right - size, m.height - bottom - size],
        [rb.BOTTOM_LEFT]: [bottom, m.height - right - size],            // its bottom on the left
    };
    const names = ['top left', 'top right', 'bottom right', 'bottom left'];
    for (const corner of [rb.TOP_LEFT, rb.TOP_RIGHT, rb.BOTTOM_RIGHT, rb.BOTTOM_LEFT]) {
        button.show(corner, 90);
        await sleep(50);
        const [x, y] = actor.get_position();
        const [w, h] = actor.get_size();
        check(`A ${names[corner]}: at ${want[corner].map(Math.round)}, ${Math.round(size)} px round, on the screen`,
            near(x, m.x + want[corner][0]) && near(y, m.y + want[corner][1]) && near(w, size) && near(h, size) &&
            x >= m.x && y >= m.y && x + w <= m.x + m.width && y + h <= m.y + m.height, `${x},${y} ${w}x${h}`);
        button.hide(false);
    }

    // B: shown
    const corner = wide ? rb.TOP_RIGHT : rb.BOTTOM_LEFT;
    const angle = wide ? -90 : 90;
    button.show(corner, angle);
    check('B its accessible name', actor.accessible_name === 'Rotate screen', actor.accessible_name);
    check('B fading in', actor.visible && actor.opacity < 255, `${actor.opacity}`);
    check('B faded in', await until(() => actor.opacity === 255, 400), `${actor.opacity}`);
    let turned = 0;
    await until(() => {
        turned = Math.max(turned, Math.abs(phone.rotation_angle_z));
        return turned > 45;
    }, 1500);
    check('B the phone turns', turned > 45, `${turned}`);
    check(`B the phone starts ${wide ? 'tall' : 'wide'}: the screen's shape to the eye, held a quarter turned`,
        phone._wide === !wide, `${phone._wide ? 'wide' : 'tall'}`);
    await until(() => !actor.visible, 4000);
    check('B shown till hidden: no timeout of its own (rotation.js has it)', actor.visible);

    // the turn frozen at a frame: the phone @ms into its turns
    const frame = ms => {
        button._turns?.stop();
        button._turns = null;
        button._turn(ms);
    };
    frame(600);
    const [pw, ph] = phone.get_size();
    const east = phone.apply_transform_to_point(new Graphene.Point3D({x: pw, y: ph / 2, z: 0}));
    // the phone's box, unturned: it fills the button
    const [px, py] = actor.get_transformed_position();
    const clockwise = near(east.x, px + pw / 2) && near(east.y, py + ph);
    const anticlockwise = near(east.x, px + pw / 2) && near(east.y, py);
    check(`B turned by ${angle}: ${angle > 0 ? 'clockwise (its right edge at the bottom)'
        : 'anticlockwise (its right edge at the top)'}`, angle > 0 ? clockwise : anticlockwise,
    `${Math.round(east.x - px)},${Math.round(east.y - py)} of ${pw}x${ph}`);

    // C: the pictures, the owner's case for this screen
    for (const [name, ms] of [['start', 0], ['halfway', 300], ['turned', 600]]) {
        frame(ms);
        await shot(name);
    }

    // D: a tap
    button.show(corner, angle);
    await until(() => actor.opacity === 255, 400);
    await tap(actor);
    check('D a tap calls back once', taps.length === 1, `${taps.length}`);

    // E: hidden
    button.hide(true);
    await sleep(60);
    check('E fading out: still there at first', actor.visible && actor.opacity < 255, `${actor.opacity}`);
    check('E faded out: gone', await until(() => !actor.visible, 600));
    button.show(corner, angle);
    await sleep(100);
    button.hide(false);
    check('E hidden at once: gone at once', !actor.visible);

    button.destroy();
    backdrop.destroy();
    say(failures ? `${failures} FAILED` : 'ALL PASSED');
}
