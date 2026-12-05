// A phone's turns as the panel's transforms (rotation-turns.sh), with the modes of two real panels: the OnePlus 6T's
// (1080x2340, portrait in its natural orientation) and the Nintendo Switch's (1280x720 as mutter reports it, landscape).
//
//   portrait  upright, turned right and turned left are the transforms 0, 1 and 3, as before
//   landscape upright is t1 and a landscape game's turn t0, the way the console is held; turned right is t2
//   sensor    the sensor's transform read back as a phone's turn: turned right only when the phone is
//   flat      no reading stays none
import System from 'system';

import {isNaturalLandscape, LANDSCAPE, NORMAL, panelTransform, phoneTurn, SEASCAPE} from './turns.js';

let failures = 0;
function check(name, got, want) {
    const ok = got === want;
    print(ok ? 'PASS' : 'FAIL', name, ok ? '' : `got ${got}, want ${want}`);
    if (!ok)
        failures++;
}

const phone = isNaturalLandscape(1080, 2340);
const console_ = isNaturalLandscape(1280, 720);
check('portrait: the 6T\'s panel', phone, false);
check('landscape: the Switch\'s panel', console_, true);

check('portrait: upright', panelTransform(NORMAL, phone), 0);
check('portrait: turned right', panelTransform(SEASCAPE, phone), 1);
check('portrait: turned left', panelTransform(LANDSCAPE, phone), 3);

check('landscape: upright', panelTransform(NORMAL, console_), 1);
check('landscape: turned left, as the console is held', panelTransform(LANDSCAPE, console_), 0);
check('landscape: turned right', panelTransform(SEASCAPE, console_), 2);

check('sensor: the 6T turned right', phoneTurn(1, phone), SEASCAPE);
check('sensor: the 6T upright', phoneTurn(0, phone), NORMAL);
check('sensor: the Switch as it is held', phoneTurn(0, console_), LANDSCAPE);
check('sensor: the Switch upside down', phoneTurn(2, console_), SEASCAPE);
check('sensor: the Switch upright', phoneTurn(1, console_), NORMAL);
for (let t = 0; t < 4; t++)
    check(`sensor: t${t} on the Switch and back`, panelTransform(phoneTurn(t, console_), console_), t);

// the sensor's upside down (rotation.js's _followTarget, a phone's three ways): t2 on the 6T, t3 on the Switch
check('upside down: the 6T', phoneTurn(2, phone), 2);
check('upside down: the Switch', phoneTurn(3, console_), 2);
check('upside down: the Switch at t2 is turned right, not upside down', phoneTurn(2, console_) === 2, false);
// a tag asking for landscape on the Switch (rotation.js's holdSideways): turned left, t0; back to upright at t1
check('tag landscape: the Switch', panelTransform(LANDSCAPE, console_), 0);
check('tag landscape: the 6T', panelTransform(LANDSCAPE, phone), 3);
check('tag ended, turned to t3 on the Switch: back through the phone\'s turn',
    panelTransform(phoneTurn(3, console_), console_), 3);

check('flat: no reading', phoneTurn(null, console_), null);

if (failures)
    System.exit(1);
