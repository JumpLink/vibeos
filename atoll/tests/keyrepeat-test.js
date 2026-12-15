// keyrepeat.sh's test: shell-atoll/keyrepeat.js on gjs alone, with stand-ins for the stage, the clock and mutter's
// autorepeat settings.
//   A  a key pressed and not let go is held; its release lets it go
//   B  a key whose release never reached the shell is held while it repeats and let go once its repeat is overdue
//   C  a key the user pressed since is let go: mutter repeats only the key pressed last
//   D  keys that do not repeat: only a release lets a key go
//   E  the keys held are the ones the shell says
//   F  destroy() lets go of the stage
import Clutter from 'gi://Clutter';

import {KeyRepeat, keyRepeat, stillDown, REPEAT_SLACK_MS} from '../shell-atoll/keyrepeat.js';

let failures = 0;
function check(name, ok, detail = '') {
    console.log(`TEST ${ok ? 'PASS' : 'FAIL'} ${name} ${detail}`);
    if (!ok)
        failures++;
}

// mutter's autorepeat as org.gnome.desktop.peripherals.keyboard has it
const REPEAT = {delay: 500, interval: 50, slack: REPEAT_SLACK_MS};

// a stage whose key events the test sends
class FakeStage {
    constructor() {
        this.handlers = new Map();
        this.next = 1;
    }

    connectObject(signal, handler) {
        this.handlers.set(this.next, handler);
        return this.next++;
    }

    disconnectObject() {
        this.handlers.clear();
    }

    emit(type, keyval, flags = 0) {
        for (const handler of [...this.handlers.values()])
            handler(null, {
                type: () => type,
                get_key_symbol: () => keyval,
                get_flags: () => flags,
            });
    }

    press(keyval, flags = 0) {
        this.emit(Clutter.EventType.KEY_PRESS, keyval, flags);
    }

    release(keyval) {
        this.emit(Clutter.EventType.KEY_RELEASE, keyval);
    }

    repeat(keyval) {
        this.press(keyval, Clutter.EventFlags.FLAG_REPEATED);
    }
}

// a part on a stage of its own, with a clock the test moves
function rig({repeat = REPEAT} = {}) {
    const t = {clock: 10000, stage: new FakeStage()};
    t.part = new KeyRepeat({now: () => t.clock, repeat});
    t.part.watch(t.stage);
    return t;
}

const A = Clutter.KEY_a;
const B = Clutter.KEY_b;

// A: a key pressed and not let go is held
let t = rig();
t.stage.press(A);
check('A: a key pressed is held', t.part.held(A) === true);
t.stage.release(A);
check('A: a key let go is not held', t.part.held(A) === false);

// B: a key whose release never reached the shell
t = rig();
t.stage.press(A);
check('B: a key pressed is held', t.part.held(A) === true);
t.clock += 400;
check('B: it is held before its repeat is due', t.part.held(A) === true);
t.clock += 200;              // the repeat came at delay (500 ms)
t.stage.repeat(A);
check('B: its repeat says it is still down', t.part.held(A) === true);
t.clock += 60;               // the next repeat is due in interval (50 ms) + slack
check('B: it is still held just after the next repeat is due', t.part.held(A) === true);
t.clock += 400;              // long past it: the repeat is not coming
check('B: a key whose repeat is overdue is let go', t.part.held(A) === false);

// C: a key pressed since takes the repeat over: mutter repeats only the key pressed last, so the key before it has no
// repeats of its own and the shell cannot tell then that it was let go: it is held until its release is seen
t = rig();
t.stage.press(A);
t.clock += 100;
t.stage.press(B);
check('C: the key pressed last is held', t.part.held(B) === true);
check('C: the key before it is held: its repeats went to the other', t.part.held(A) === true);
t.clock += 800;              // long past A's repeat: the repeat is not coming
check('C: it stays held: only its release says it was let go', t.part.held(A) === true);
t.stage.release(A);
check('C: its release lets it go', t.part.held(A) === false);
t.stage.release(B);
check('C: the key pressed last is let go on its release', t.part.held(B) === false);

// D: keys that do not repeat: only a release lets a key go
t = rig({repeat: null});
t.stage.press(A);
check('D: a key pressed is held', t.part.held(A) === true);
t.clock += 100000;
check('D: it stays held: no repeat says it was let go', t.part.held(A) === true);
t.stage.release(A);
check('D: its release lets it go', t.part.held(A) === false);

// E: the keys held are the ones the shell says
t = rig();
t.stage.press(A);
t.stage.press(B);
t.clock += 100;
check('E: both keys are held', t.part.heldKeys().length === 2);
t.stage.release(A);
check('E: one key is left', t.part.heldKeys().length === 1 && t.part.heldKeys()[0] === B);

// F: destroy() lets go of the stage
t = rig();
t.stage.press(A);
t.part.destroy();
check('F: destroy() lets go of the stage', t.stage.handlers.size === 0);
t.stage.press(B);
check('F: a key after destroy() is not held', t.part.held(B) === false);

// the settings themselves, read from a stand-in
const settingsWith = values => ({
    get_boolean: key => values[key],
    get_uint: key => values[key],
});
check('G: the autorepeat is read from the settings',
    keyRepeat(settingsWith({repeat: true, delay: 500, 'repeat-interval': 50}))?.delay === 500);
check('G: keys that do not repeat say so',
    keyRepeat(settingsWith({repeat: false, delay: 500, 'repeat-interval': 50})) === null);

// stillDown() on its own: a key that is down, seen when. The window is the delay (500 ms) plus the slack (250 ms), and
// the interval (50 ms) plus the slack for a key that was seen repeating.
check('H: a key seen now is down', stillDown(1000, false, 1000, false, REPEAT) === true);
check('H: a key not seen for its delay is down', stillDown(1000, false, 1500, false, REPEAT) === true);
check('H: a key not seen for its delay and the slack is let go', stillDown(1000, false, 1751, false, REPEAT) === false);
check('H: a repeated key not seen for its interval is down', stillDown(1000, true, 1300, false, REPEAT) === true);
check('H: a repeated key not seen for its interval and the slack is let go',
    stillDown(1000, true, 1301, false, REPEAT) === false);
check('H: a key pressed since is held whatever', stillDown(1000, false, 99999, true, REPEAT) === true);
check('H: without a repeat only a release says so', stillDown(1000, false, 99999, false, null) === true);

console.log(failures ? `TEST ${failures} FAILED` : 'TEST ALL PASSED');
if (failures)
    imports.system.exit(1);
