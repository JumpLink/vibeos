// powerkey.sh's test: shell-atoll/powerkey.js on gjs alone, with stand-ins for the panel, the clock and the power key.
//   A  the panel off: a press is taken from gsd-media-keys and asks for the panel
//   B  the panel on for a while: a press goes to gsd-media-keys (it suspends as before)
//   C  the panel just came on (gsd-power was quicker than the shell): a press within the grace is taken, one after it
//      is not
//   D  no power key to take: logged, nothing breaks; destroy() gives the key and the watch back
import {PowerKeyWake, WAKE_GRACE_MS} from '../shell-atoll/powerkey.js';

let failures = 0;
function check(name, ok, detail = '') {
    console.log(`TEST ${ok ? 'PASS' : 'FAIL'} ${name} ${detail}`);
    if (!ok)
        failures++;
}

function rig({off = false, hookable = true} = {}) {
    const t = {off, clock: 10000, handler: null, changed: null, restored: false, unwatched: false, woken: 0};
    t.part = new PowerKeyWake({
        hookPowerKey: handler => {
            if (!hookable)
                return null;
            t.handler = handler;
            return () => (t.restored = true);
        },
        panel: {
            isOff: () => t.off,
            onChanged: callback => {
                t.changed = callback;
                return () => (t.unwatched = true);
            },
        },
        wake: () => t.woken++,
        now: () => t.clock,
    });
    t.set = value => {
        t.off = value;
        t.changed();
    };
    return t;
}

let t = rig({off: true});
check('A: the panel off, a press is taken', t.handler() === true);
check('A: and asks for the panel', t.woken === 1, `woken ${t.woken}`);

t = rig({off: false});
check('B: the panel on, a press goes to gsd-media-keys', t.handler() === false && t.woken === 0);
t.set(true);
t.clock += 60000;
check('B: the panel turned off, a press is taken', t.handler() === true);

t.set(false);
t.clock += WAKE_GRACE_MS - 100;
check('C: a press just after the panel came on is taken', t.handler() === true);
t.clock += 200;
check('C: a press after the grace goes to gsd-media-keys', t.handler() === false);
t.set(false);
t.clock += 10;
check('C: the panel staying on does not restart the grace', t.handler() === false);

t.part.destroy();
check('D: destroy() gives the key and the watch back', t.restored && t.unwatched);
t = rig({hookable: false});
t.part.destroy();
check('D: without a power key to take, destroy() still ends the watch', t.unwatched);

console.log(failures ? `TEST ${failures} FAILED` : 'TEST ALL PASSED');
if (failures)
    imports.system.exit(1);
