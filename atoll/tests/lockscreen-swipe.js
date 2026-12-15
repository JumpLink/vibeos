// lockscreen-swipe.sh's automation script, inside GNOME Shell Mobile started with --mode=atoll: the lock screen (as
// Atoll locks it at startup) with three notifications, swiped up by a virtual touchscreen of this shell's own.
//   A  a swipe up on a notification brings up the PIN prompt
//   B  a swipe up on the list below the notifications brings it up too
//   C  a swipe up on the "Swipe up" hint brings it up, as it did before
// The notification list scrolled by touch with two gestures: its own, which steps aside when the list cannot scroll
// further, and St.ScrollView's, which took every vertical swipe that began on the list. Only the hint below it was
// left to unlock.
import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';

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
// one finger from FROM to TO over MS
async function swipe(from, to, ms) {
    touchscreen().notify_touch_down(now(), 0, ...from);
    const steps = Math.max(2, Math.round(ms / 16));
    for (let i = 1; i <= steps; i++) {
        await sleep(16);
        touchscreen().notify_touch_motion(now(), 0, from[0] + (to[0] - from[0]) * i / steps,
            from[1] + (to[1] - from[1]) * i / steps);
    }
    await sleep(16);
    touchscreen().notify_touch_up(now(), 0);
}

const dialog = () => Main.screenShield._dialog;
const promptShown = () => dialog()._activePage === dialog()._promptBox;
const center = actor => {
    const [x, y] = actor.get_transformed_position();
    const [w, h] = actor.get_transformed_size();
    return [x + w / 2, y + h / 2];
};

async function swipeUpFrom(name, point) {
    dialog()._showClock();
    await sleep(400);
    await swipe(point, [point[0], point[1] - 700], 300);
    const shown = await until(promptShown, 2000);
    check(name, shown, `from ${point.map(Math.round)}`);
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

    const locked = await until(() => Main.screenShield.locked && dialog(), 5000);
    check('the lock screen is up', locked);
    if (!locked) {
        Meta.exit(Meta.ExitCode.ERROR);
        return;
    }

    const source = new MessageTray.Source({title: 'Atoll test', iconName: 'dialog-information-symbolic'});
    Main.messageTray.add(source);
    for (const n of [1, 2, 3]) {
        source.addNotification(new MessageTray.Notification({
            source, title: `Message ${n}`, body: 'A notification on the lock screen',
        }));
    }
    const list = dialog()._notificationsBox;
    const view = list._scrollView;
    const shown = await until(() => list.visible && view.mapped && view.height > 0 &&
        list._messageView.get_n_children?.() !== 0, 3000);
    await sleep(500);
    const [, listTop] = view.get_transformed_position();
    const [, listHeight] = view.get_transformed_size();
    const [, contentHeight] = list._messageView.get_transformed_size();
    check('the notifications are on the lock screen', shown, `list ${Math.round(listHeight)} px, ` +
        `messages ${Math.round(contentHeight)} px`);

    const [x] = center(view);
    await swipeUpFrom('A: a swipe up on a notification', [x, listTop + Math.min(contentHeight, listHeight) / 4]);
    await swipeUpFrom('B: a swipe up on the list below the notifications', [x, listTop + listHeight * 0.85]);
    await swipeUpFrom('C: a swipe up on the hint', center(dialog()._swipeUpHint));

    say(failures ? `${failures} FAILED` : 'ALL PASSED');
    Meta.exit(failures ? Meta.ExitCode.ERROR : Meta.ExitCode.SUCCESS);
}
