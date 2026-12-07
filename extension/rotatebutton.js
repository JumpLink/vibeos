// Android's rotation suggestion button: with auto-rotate off (GNOME's orientation lock on) and the phone turned to the
// other way, a small grey circle with a phone in it, in the corner that is bottom-right as the phone is held now. A tap
// turns the screen that way at once and leaves auto-rotate off. rotation.js decides when it shows, in which corner, for
// how long, and what a tap turns; this is the button. It fades in, and the phone in it turns a quarter, the way the
// screen will turn (clockwise for a phone turned to the left, as Android's icon does), from the shape the screen has
// to the eye now to the shape it will have, again and again while it shows. Then it fades out, or goes at once.
// The phone is drawn on the screen as it is laid out, which the eye sees a quarter turned: a portrait screen held
// sideways looks wide, so the phone starts in the screen's other shape (tall there, as the phone is held) and turns
// into the screen's own (which the eye sees as wide). The owner, 12-07: drawn in the screen's own shape it said
// "change to portrait" on a portrait screen and "change to landscape" on a landscape one.
import GObject from 'gi://GObject';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {Canvas} from './icons.js';
import {_} from './l10n.js';
import {animate, Animator, FAST_OUT_SLOW_IN, LINEAR} from './motion.js';
import {overWindows} from './scanout.js';
import {dp} from './units.js';

// dp, as the owner's screenshots of Android's have it: a 44 dp circle, 8 dp in from the phone's right edge as it is
// held and 28 dp up from its bottom
const SIZE = 44;
const FROM_RIGHT = 8;
const FROM_BOTTOM = 28;
// the phone in it: an outline in the screen's shape, dp
const PHONE_LONG = 20;
const PHONE_SHORT = 12;
const PHONE_LINE = 2;
const PHONE_RADIUS = 2.5;
const BACKGROUND = 'rgba(66, 66, 66, 0.72)';
// ms
const FADE_IN_MS = 200;
const FADE_OUT_MS = 300;
const TURN_MS = 600;            // the phone's quarter turn, eased; it starts once the button is in
const TURNED_MS = 300;          // turned, before it starts again
const BLINK_MS = 100;           // out at its end, in at its start: it does not jump back
const CYCLE_MS = TURN_MS + TURNED_MS + 2 * BLINK_MS;

// the screen's corners, clockwise from its top left
export const TOP_LEFT = 0;
export const TOP_RIGHT = 1;
export const BOTTOM_RIGHT = 2;
export const BOTTOM_LEFT = 3;

// The button's top left on @monitor ({x, y, width, height}) in @corner: in from the phone's right edge and up from its
// bottom as the phone is held, whichever edges of the screen those are there. @scale: dp to logical px.
export function buttonPosition(corner, monitor, scale = dp) {
    const size = scale(SIZE), right = scale(FROM_RIGHT), bottom = scale(FROM_BOTTOM);
    const {x, y, width, height} = monitor;
    switch (corner) {
    case TOP_LEFT:                  // the phone's bottom at the top of the screen, its right on the left
        return [x + right, y + bottom];
    case TOP_RIGHT:                 // its bottom on the right, its right at the top
        return [x + width - bottom - size, y + right];
    case BOTTOM_LEFT:               // its bottom on the left, its right at the bottom
        return [x + bottom, y + height - right - size];
    default:                        // held as the screen is laid out
        return [x + width - right - size, y + height - bottom - size];
    }
}

// The phone's outline, white, in the middle of a square that turns about its centre: tall, or wide
const Phone = GObject.registerClass(
class Phone extends Canvas {
    constructor(size) {
        super({width: size, height: size});
        this.set_pivot_point(0.5, 0.5);
        this._wide = false;
    }

    set wide(wide) {
        if (wide === this._wide)
            return;
        this._wide = wide;
        this.queue_repaint();
    }

    draw(cr, w, h) {
        cr.setOperator(0);              // CLEAR
        cr.paint();
        cr.setOperator(2);              // OVER
        const k = Math.min(w, h) / SIZE;
        const line = PHONE_LINE * k;
        const [pw, ph] = this._wide ? [PHONE_LONG, PHONE_SHORT] : [PHONE_SHORT, PHONE_LONG];
        // the line's middle, half a line in from the outline's edge
        const width = pw * k - line, height = ph * k - line;
        const x = (w - width) / 2, y = (h - height) / 2;
        const r = Math.max(PHONE_RADIUS * k - line / 2, 0);
        cr.newSubPath();
        cr.arc(x + width - r, y + r, r, -Math.PI / 2, 0);
        cr.arc(x + width - r, y + height - r, r, 0, Math.PI / 2);
        cr.arc(x + r, y + height - r, r, Math.PI / 2, Math.PI);
        cr.arc(x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
        cr.closePath();
        cr.setSourceRGBA(1, 1, 1, 1);
        cr.setLineWidth(line);
        cr.stroke();
    }
});

export class RotateButton {
    // @onTap: called on a tap
    constructor(onTap) {
        const size = dp(SIZE);
        this._phone = new Phone(size);
        this.actor = new St.Button({
            name: 'vibeosRotateButton', reactive: true, can_focus: false, track_hover: false,
            // the rotation suggestion's button (Android's), with auto-rotate off: a tap turns the screen the way the
            // phone is held
            accessible_name: _('Rotate screen'), child: this._phone, width: size, height: size,
            style: `background-color: ${BACKGROUND}; border-radius: ${(size / 2).toFixed(2)}px; padding: 0;`,
            visible: false, opacity: 0,
        });
        this.actor.connect('clicked', () => onTap());
        this._angle = 0;
        this._turns = null;             // the phone's turns, while the button shows
        this._fade = null;
        // over the windows, a full-screen video's too, which is not scanned out meanwhile (scanout.js)
        Main.layoutManager.addTopChrome(this.actor);
        overWindows(this.actor);
    }

    get shown() {
        return this.actor.visible;
    }

    // In @corner (TOP_LEFT ... BOTTOM_LEFT) of the screen, the phone turning by @angle degrees (clockwise: positive)
    // from the screen's shape, again and again; shown again, it starts again
    show(corner, angle) {
        const monitor = Main.layoutManager.primaryMonitor;
        const [x, y] = buttonPosition(corner, monitor);
        this.actor.set_position(Math.round(x), Math.round(y));
        // the shape the screen has to the eye, held a quarter turned: the other one as the screen is laid out
        this._phone.wide = monitor.width <= monitor.height;
        this._angle = angle;
        this._turn(0);
        if (!this.actor.visible) {
            this.actor.opacity = 0;
            this.actor.show();
        }
        this._fadeTo(255, FADE_IN_MS);
        this._turns?.stop();
        this._turns = new Animator(this.actor, (_dt, elapsed) => {
            this._turn(elapsed * 1000 - FADE_IN_MS);
            return true;
        });
    }

    // gone: with @fade, faded out first
    hide(fade) {
        if (!this.actor.visible)
            return;
        if (fade)
            this._fadeTo(0, FADE_OUT_MS, () => this._gone());
        else
            this._gone();
    }

    // the phone @ms into its turns (none yet before 0)
    _turn(ms) {
        let angle = 0, opacity = 1;
        if (ms > 0) {
            const t = ms % CYCLE_MS;
            if (t < TURN_MS) {
                angle = this._angle * FAST_OUT_SLOW_IN(t / TURN_MS);
            } else if (t < TURN_MS + TURNED_MS) {
                angle = this._angle;
            } else if (t < TURN_MS + TURNED_MS + BLINK_MS) {
                angle = this._angle;
                opacity = 1 - (t - TURN_MS - TURNED_MS) / BLINK_MS;
            } else {
                opacity = (t - TURN_MS - TURNED_MS - BLINK_MS) / BLINK_MS;
            }
        }
        this._phone.rotation_angle_z = angle;
        this._phone.opacity = Math.round(255 * Math.min(Math.max(opacity, 0), 1));
    }

    _fadeTo(opacity, ms, onDone = null) {
        this._fade?.stop();
        this._fade = animate(this.actor, {
            from: this.actor.opacity, to: opacity, duration: ms, interpolator: LINEAR,
            onUpdate: v => {
                this.actor.opacity = Math.round(v);
            },
            onDone: () => {
                this._fade = null;
                onDone?.();
            },
        });
    }

    _gone() {
        this._fade?.stop();
        this._fade = null;
        this._turns?.stop();
        this._turns = null;
        this.actor.hide();
        this.actor.opacity = 0;
    }

    destroy() {
        this._gone();
        this.actor.destroy();
    }
}
