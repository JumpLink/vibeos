// The on-screen keyboard's slides, for an app that makes room for the keys itself (X-Vibeos-Keyboard=overlay): when
// the keys start to slide in or out, from where to where, for how long and on which curve, so the app moves its own
// bottom (a chat's compose box) with them, frame by frame, instead of jumping to KeyboardOverlap when they are there.
// vibeos.Shell announces each one as KeyboardMotion (service.js).
//
// Where the keys are is told against the window in front: their top edge's height above the window's bottom, in
// logical pixels, negative while the edge is below it (a window that ends above the screen's bottom, keys still
// coming). What the keys cover at a moment of the slide is that, at least 0; at its end it is KeyboardOverlap.
//
// The start is the frame clock's time of the slide's first frame, the time Clutter's timeline counts from, in
// microseconds of CLOCK_MONOTONIC: g_get_monotonic_time() in the app, and its GdkFrameClock's frame time, are on the
// same clock. That frame is not known when the keyboard asks for the slide, only when it is drawn, so the slide is
// announced at its first frame: an app that hears it a frame or two late still knows where the keys are now. Taken
// at the ease, the start could be a frame early, and on the curve's steep start (ease-out-cubic moves 3 times as fast
// as linear) one frame of a 200 ms slide is a quarter of the keys' height.
import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {keyboardOverlays} from './keyboard.js';

// a Clutter.AnimationMode as the curve's name: EASE_OUT_CUBIC is 'ease-out-cubic', Adw.Easing's and Robert Penner's
export function curveName(mode) {
    const name = Object.keys(Clutter.AnimationMode).find(k => Clutter.AnimationMode[k] === mode);
    return name ? name.toLowerCase().replace(/_/g, '-') : 'linear';
}

// what the keys are measured against now: the keyboard, its monitor and the window in front, when that window's app
// makes room itself; null otherwise (the shell slides or fits the window, and the app has nothing to do)
function overlayTarget() {
    const keyboard = Main.keyboard._keyboard ?? null;
    const monitor = Main.layoutManager.keyboardMonitor;
    const window = global.display.focus_window;
    if (!keyboard || !monitor || !window || !keyboardOverlays(window))
        return null;
    return {keyboard, monitor, frame: window.get_frame_rect()};
}

// the keys' top edge above the window's bottom with the keyboard translated y down (0: all of it up)
function edge({keyboard, monitor, frame}, y) {
    return Math.round(frame.y + frame.height - (monitor.y + monitor.height - keyboard.height + y));
}

export class KeyboardMotion {
    // announce(from, to, startUs, durationMs, curve): each slide, and each change of the keys' height while they are up
    constructor(announce) {
        this._announce = announce;
        this._keyboard = null;      // the keyboard whose height is watched
        this._slide = null;         // the slide followed: {transition, ids, start (µs, once its first frame came)}
        this._to = null;            // where the last announcement left the edge
        Main.keyboard.connectObject('visibility-changed', () => this._slid(), this);
    }

    destroy() {
        Main.keyboard.disconnectObject(this);
        this._keyboard?.disconnectObject(this);
        this._keyboard = null;
        this._forget();
    }

    _watch(keyboard) {
        if (keyboard === this._keyboard)
            return;
        this._keyboard?.disconnectObject(this);
        this._keyboard = keyboard;
        keyboard?.connectObject('notify::height', () => this._resized(),
            'notify::translation-y', () => this._moved(), 'destroy', () => {
                this._keyboard = null;
                this._forget();
            }, this);
    }

    _forget() {
        const slide = this._slide;
        this._slide = null;
        slide?.ids.forEach(id => slide.transition.disconnect(id));
    }

    // The keyboard was shown or hidden: its slide has just been asked for (keyboard.js's _animateShow, _animateHide).
    // A slide that takes over a running one is that same transition, rewound, so it is followed from here.
    _slid() {
        this._forget();
        const target = overlayTarget();
        this._watch(target?.keyboard ?? null);
        if (!target)
            return;
        const transition = target.keyboard.get_transition('translation-y');
        if (transition)
            this._follow(transition, false);
        else
            this._jump(target);     // no slide (animations off): there at once
    }

    // The keys moved: a slide of their own the keyboard did not announce (the swipe down let go: down and closed, or
    // back up) is followed from its first frame, this one. The swipe itself sets the keys under the finger, no slide.
    _moved() {
        const transition = this._keyboard?.get_transition('translation-y');
        if (transition && transition !== this._slide?.transition && overlayTarget())
            this._follow(transition, true);
    }

    // inFrame: called in the slide's first frame; otherwise it comes
    _follow(transition, inFrame) {
        this._forget();
        const slide = {transition, start: null, ids: []};
        const started = () => {
            // the frame clock's time for this frame, which the timeline was ticked with (in whole milliseconds): the
            // time of the source dispatching the frame. The timeline's elapsed time is counted from its first frame,
            // or from the frame before for a slide that took over a running one (Clutter rewinds that transition).
            const tick = GLib.main_current_source()?.get_time() ?? GLib.get_monotonic_time();
            slide.start = (Math.floor(tick / 1000) - transition.get_elapsed_time()) * 1000;
            this._announceSlide();
        };
        if (!inFrame) {
            slide.ids.push(transition.connect('new-frame', () => {
                if (slide.start === null)
                    started();
            }));
        }
        slide.ids.push(transition.connect('stopped', () => {
            if (this._slide === slide)
                this._forget();
        }));
        this._slide = slide;
        if (inFrame)
            started();
    }

    _announceSlide() {
        const target = overlayTarget();
        const slide = this._slide;
        if (!target || !slide || slide.start === null)
            return;
        const {transition} = slide;
        const interval = transition.get_interval();
        const from = edge(target, interval.peek_initial_value());
        this._to = edge(target, interval.peek_final_value());
        this._announce(from, this._to, slide.start, transition.get_duration(),
            curveName(transition.get_progress_mode()));
    }

    // straight to where the keys are, now
    _jump(target) {
        const to = edge(target, target.keyboard.translation_y);
        const from = this._to ?? edge(target, target.keyboard.height);
        this._to = to;
        this._announce(from, to, GLib.get_monotonic_time(), 0, 'linear');
    }

    // The keys' height changed (another layout, the strip, a turn of the screen): during a slide, the same slide
    // ends somewhere else; with the keys up, they are there at once
    _resized() {
        if (this._slide) {
            this._announceSlide();
            return;
        }
        const target = overlayTarget();
        if (!target || !Main.keyboard.visible || edge(target, target.keyboard.translation_y) === this._to)
            return;
        this._jump(target);
    }
}
