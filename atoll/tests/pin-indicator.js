// pin-indicator.sh's automation script, inside GNOME Shell started with --mode=atoll:
//   A  setIsLoading(true) starts the dots' animation timeout
//   B  destroying the dots while it runs removes the timeout (it would find no dots and throw)
//   C  a second of the main loop after that leaves no animation and nothing pending
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';

import * as AuthPrompt from 'resource:///org/gnome/shell/gdm/authPrompt.js';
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
const pending = id => id !== undefined && GLib.MainContext.default().find_source_by_id(id) !== null;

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

    const dots = new AuthPrompt.PinEntryIndicator(4);
    Main.layoutManager.uiGroup.add_child(dots);
    dots.setActiveDigits(4);
    dots.setIsLoading(true);
    const first = dots._loadingAnimation;
    check('A: loading starts the animation timeout', pending(first));
    // past the first timeout (200 ms), into the repeating one, as when the unlock takes a moment
    await sleep(400);
    const running = dots._loadingAnimation;
    check('A: the animation repeats', pending(running) && running !== first);

    dots.destroy();
    check('B: destroying the dots removes the timeout', !pending(running));
    await sleep(1300);
    check('C: nothing of the animation is left after a second', !pending(dots._loadingAnimation) &&
        !pending(running));

    say(failures ? `${failures} FAILED` : 'ALL PASSED');
    Meta.exit(failures ? Meta.ExitCode.ERROR : Meta.ExitCode.SUCCESS);
}
