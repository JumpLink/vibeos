// The keyguard: the lock screen over everything while the phone is locked, its bouncer, and the unlock
// (in screen px of the 1080x2280 reference). A tablet's is laid out as Android 17 lays out the Galaxy Tab S5e's,
// either way it is turned, and again whenever it turns.
//
// Locked, the shell is in the 'unlock-dialog' session mode, as GNOME's own screen shield puts it: windows hidden,
// gestures, heads-ups and keybindings off, and this view holds a modal grab. With a TV or monitor on beside the phone
// (one it was unlocked with: tvhold.js) a lock is the phone's alone (owner, 12-05): the TV keeps what it shows, its
// windows, its mouse and its keyboard; the phone's own windows are hidden, nothing on the phone's screen gets the
// keyboard, this view is on the phone's screen only and holds no grab (a touch on the phone's screen is its own: it is
// on top there). The TV gone meanwhile, the lock is a whole one again. logind's LockedHint follows the lock, which
// the dock switcher waits on (vibeos-dock: docked only once unlocked). It locks when the screen goes off
// (power.js) and when the session starts. Whether it asks for a secret is root's state, Swipe or not (secret.js: the
// group vibeos-swipe); how, the PIN pad or the pattern, is the password's form as root keeps it, else vibeos.Shell
// lock-type (secret.js kind). The secret is the user's
// password, checked by vibeos-auth through PAM; wrong attempts are throttled as the AOSP gatekeeper does, one count
// with the shell's admin prompts (authprompt.js), kept across restarts (secret.js). The length of the last PIN that
// unlocked is kept too, for Android 14's auto-confirm: a PIN of 6 or more digits unlocks as its last digit is typed.
import Clutter from 'gi://Clutter';
import Cogl from 'gi://Cogl';
import GdkPixbuf from 'gi://GdkPixbuf';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import GnomeBG from 'gi://GnomeBG?version=4.0';
import GnomeDesktop from 'gi://GnomeDesktop';
import GObject from 'gi://GObject';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {getLoginManager} from 'resource:///org/gnome/shell/misc/loginManager.js';
import * as Signals from 'resource:///org/gnome/shell/misc/signals.js';

import {PatternView, PinView, Strings, touchSlot, tryAgainIn} from './bouncer.js';
import {LAUNCHER} from './home.js';
import {Canvas, paintIcon} from './icons.js';
import {AUTH_ERROR, click, vibrate} from './haptics.js';
import {_, DATE_SHORT, formatDate} from './l10n.js';
import {animate, clamp, EMPHASIZED_ACCELERATE, FAST_OUT_SLOW_IN, lerp, LINEAR, MIN_FLING_VELOCITY,
    TOUCH_RESPONSE, VelocityTracker} from './motion.js';
import {Color, rgba, SHADE_PANEL, themed} from './palette.js';
import {chargingText} from './state.js';
import {externalMonitor, panelIndex} from './screens.js';
import {notificationIcon, SystemIcons, systemEnd} from './statusbar.js';
import {AndroidText} from './text.js';
import {wholeFrames} from './redraws.js';
import {lockWallpaper} from './restpicture.js';
import {MIN_AUTO_CONFIRM, OwnerSecret} from './secret.js';
import {DENSITY, geometry, HEIGHT, landscape, px, screenPixels, SCALE, SCREEN_SCALE, SCREEN_W, TABLET, WIDTH} from
    './units.js';

Gio._promisify(Gio.File.prototype, 'load_contents_async');

// --- the lock screen
const CLOCK_SIZE = 86 * 0.98;           // dp, the small Flex clock
const CLOCK_WGHT = 550;
// a soft grey-white, the owner's choice for the launcher's clock (2026-11-04), not the accent
const CLOCK_COLOUR = [224, 224, 224];
const CLOCK_LEFT = 84;
const CLOCK_INK_TOP = 246;
const DATE_SIZE = 16;
const DATE_WGHT = 630;
const DATE_INK_TOP = 541.5;
const CARRIER_LEFT = 48;
const CARRIER_INK_TOP = 42;
const SYSTEM_INSET = 9;                 // the icons end this much left of the home status bar's (880 on the S10e)
const PILL = {x: 48, y: 664, h: 144, pad: 39, slot: 66, icon: 45, max: 3};  // in Color.lockPill, icons onSurface
const LOCK_ICON = {cx: 540, cy: 1950, size: 65 * 2.54};
const INDICATION_SIZE = 14;
const INDICATION_WGHT = 700;
const INDICATION_INK_TOP = 2083;

// A tablet's (screen px; W and H the screen as it is turned now). Text Android places by its logical box is placed
// here so that a sample's ink lands where Android's did: the font may not be Android's.
const TABLET_DATE_SAMPLE = 'Mon, Nov 16';
const TABLET_CLOCK_SAMPLE = '12:28';
// landscape: the date at the top left; the large clock in two lines, hours over minutes, centred on the left half;
// the notification icons' pill at the top right
const TABLET_LAND = {
    date: {sampleInkLeft: 172.5, inkTop: 249},
    largeClock: {inkTop: 766.5, pitch: 429, digitHeight: 395.25},
    pillRightGap: 120, pillY: 216,
    lockIconAboveBottom: 288,
    indicationAboveBottom: 162,
};
// portrait: the small clock with the date under it, as on a phone, further in; the pill under them
const TABLET_PORT = {
    clock: {sampleInkLeft: 457.5, inkTop: 400.5},
    date: {sampleInkLeft: 472.5, inkTop: 699},
    pillX: 360, pillY: 1144.5,
    lockIconAboveBottom: 330,
    indicationAboveBottom: 183,
};
const TABLET_SYSTEM_END = 74;           // from the end, as the home status bar's
const TABLET_STATUS_CENTRE_Y = 42;

// --- the swipe up: f is the panel's expansion, 1 at rest; f = 1 - (d + 142) / 1590 for a drag of d px
const SLOP = 24;
const F_OFFSET = 142;
const F_RANGE = 1590;
const BOUNCER_SHIFT = 240;              // how far below its place the bouncer starts as it comes in
const BLUR_MAX = 102;
const SETTLE_MS = 300;
const CANCEL_MS = 100;
const DISMISS_SWIPE = 30;               // a bouncer dragged down this far goes on release
const BACK_EDGE = 90;                   // the back gesture's edge: the bouncer leaves these touches to back
const BOUNCER_TO_LOCK_MS = 450;
const LOCK_ALPHA_BACK_MS = 250;

// --- the unlock
const GONE_SHORT_MS = 200;
const GONE_MS = 500;
const SURFACE_DELAY_MS = 67;
const SURFACE_MS = 300;
const SURFACE_SCALE = 0.95;
const SURFACE_SHIFT = 0.05;             // of the screen's height: 114 on 2280
const SURFACE_PIVOT_Y = 0.66;
// swipe (no secret): dismissing past 0.3 unlocks; the content fades out by 0.18 and rises up to SWIPE_RISE
const SWIPE_FINISH = 0.3;
const SWIPE_RISE = 540;

// frames the bouncer is painted at opacity 1/255 when it is built, so its canvases are drawn and uploaded then
const PRERENDER_FRAMES = 3;
// a bouncer asked for and not on the screen this long after (its keys not drawn, or it gone): made again, once;
// one still appearing with its frames coming is given this many more
const BOUNCER_DRAWN_MS = 1000;
// what the fingerprint sensor says stays this long, on the lock screen or on the bouncer (KeyguardIndicationController's
// DEFAULT_HIDE_DELAY_MS)
const FINGERPRINT_MESSAGE_MS = 3500;
const BOUNCER_DRAWN_WAITS = 4;

const showBouncerProgress = f => f >= 0.9 ? 1 : f < 0.6 ? 0 : (f - 0.6) / 0.3;
// lock screen -> bouncer: progress over f 1 -> 0.88, the lock screen gone by half of it
const toBouncerProgress = f => 1 - clamp((f - 0.88) / 0.12);

// One line of AndroidText placed by its ink: left at its logical start (or centred), its ink top at a y
function placeText(text, {left, centre, inkTop}) {
    const x = centre !== undefined ? centre - text.textWidth / 2 : left;
    text.set_position(px(x - text.inset), px(inkTop - text.inset - text.ink.y));
}

// the logical start that puts @sample's ink, in @text's font, at @inkLeft; @text is left showing @sample
function sampleLeft(text, sample, inkLeft) {
    text.setText(sample);
    return inkLeft - text.ink.x;
}

const LockIcon = GObject.registerClass(
class LockIcon extends Canvas {
    constructor() {
        super({width: px(LOCK_ICON.size), height: px(LOCK_ICON.size), reactive: true});
        this.place(LOCK_ICON.cx, LOCK_ICON.cy);
        this._name = 'keyguard_ic_lock';
    }

    // centred on (cx, cy)
    place(cx, cy) {
        this.set_position(px(cx - LOCK_ICON.size / 2), px(cy - LOCK_ICON.size / 2));
    }

    set unlocked(on) {
        const name = on ? 'keyguard_ic_unlocked' : 'keyguard_ic_lock';
        if (name !== this._name) {
            this._name = name;
            this.queue_repaint();
        }
    }

    draw(cr) {
        screenPixels(cr);
        paintIcon(cr, this._name, 0, 0, LOCK_ICON.size, Color.accent1_100);
    }
});


// the screen as it is turned now in its own pixels: what a wallpaper is decoded for
function panelPixels() {
    const k = SCREEN_SCALE / SCALE;
    return [Math.round(WIDTH * k), Math.round(HEIGHT * k)];
}

// GNOME's wallpaper as a picture St can draw. A slideshow (an .xml: Debian's default, desktop-base's
// desktop-background.xml, is one) is its picture for now at the panel's size, as the shell's own background takes it;
// St would try to load the XML as an image on every frame.
function pictureUri(uri) {
    if (!uri?.toLowerCase().endsWith('.xml'))
        return uri;
    try {
        const show = new GnomeBG.BGSlideShow({file: Gio.File.new_for_uri(uri)});
        show.load();
        const [, , , file] = show.get_current_slide(...panelPixels());
        return file ? Gio.File.new_for_path(file).get_uri() : '';
    } catch (e) {
        logError(e, `vibeos: the wallpaper slideshow ${uri}`);
        return '';
    }
}

// The wallpaper covering the panel as CSS "background-size: cover" does (scaled to fill it, the middle kept), decoded
// in GdkPixbuf's worker thread and uploaded once, in the panel's proportions and at most its pixels: a picture larger
// than the panel is decoded at the size that covers it, a smaller one as it is, and the GPU scales it as it draws
// (GdkPixbuf scaling a 1080x2280 picture up for a 1080x2400 panel doubled the decode).
// As a CSS background-image, St loaded it in the paint that first showed it, on the main loop, at the file's size
// times the stage's scale (3240x6840 for a 1080x2280 picture at scale 3): 2 s of the first lock screen at boot on an
// S10e, with the boot splash up all that time, and an 88 MB texture kept in St's cache for good.
// Resolves to a St.ImageContent; rejects for a picture it cannot read, or one that is not a local file.
async function loadCover(uri, width, height, cancellable) {
    const file = Gio.File.new_for_uri(uri);
    const path = file.get_path();
    if (!path)
        throw new Error(`not a local file: ${uri}`);
    const [, w, h] = await new Promise((resolve, reject) => {
        GdkPixbuf.Pixbuf.get_file_info_async(path, cancellable, (_o, res) => {
            try {
                resolve(GdkPixbuf.Pixbuf.get_file_info_finish(res));
            } catch (e) {
                reject(e);
            }
        });
    });
    if (!w || !h)
        throw new Error(`not a picture: ${uri}`);
    const stream = await new Promise((resolve, reject) => {
        file.read_async(GLib.PRIORITY_DEFAULT, cancellable, (_o, res) => {
            try {
                resolve(file.read_finish(res));
            } catch (e) {
                reject(e);
            }
        });
    });
    let pixbuf = await new Promise((resolve, reject) => {
        const done = (_o, res) => {
            try {
                resolve(GdkPixbuf.Pixbuf.new_from_stream_finish(res));
            } catch (e) {
                reject(e);
            } finally {
                stream.close_async(GLib.PRIORITY_DEFAULT, null, null);
            }
        };
        if (w > width && h > height) {
            // the side short of the panel's proportions fills it, the other is cut
            const [toW, toH] = w * height > h * width ? [-1, height] : [width, -1];
            GdkPixbuf.Pixbuf.new_from_stream_at_scale_async(stream, toW, toH, true, cancellable, done);
        } else {
            GdkPixbuf.Pixbuf.new_from_stream_async(stream, cancellable, done);
        }
    });
    pixbuf = pixbuf.apply_embedded_orientation() ?? pixbuf;
    const [pw, ph] = [pixbuf.width, pixbuf.height];
    const [cw, ch] = pw * height > ph * width
        ? [Math.round(ph * width / height), ph] : [pw, Math.round(pw * height / width)];
    const cut = pixbuf.new_subpixbuf(Math.floor((pw - cw) / 2), Math.floor((ph - ch) / 2), cw, ch).copy();
    const content = St.ImageContent.new_with_preferred_size(cw, ch);
    content.set_bytes(global.stage.context.get_backend().get_cogl_context(), cut.read_pixel_bytes(),
        cut.has_alpha ? Cogl.PixelFormat.RGBA_8888 : Cogl.PixelFormat.RGB_888, cw, ch, cut.rowstride);
    return content;
}

export class Keyguard extends Signals.EventEmitter {
    // @state: the SystemState (carrier, battery, the status icons); @cutout: the camera hole the status icons keep
    // clear of; @secret: the owner's secret (secret.js), shared with the admin prompts
    constructor(state, cutout, secret = new OwnerSecret()) {
        super();
        this._state = state;
        this._cutout = cutout;
        this._secret = secret;
        // the wallpaper is the launcher's (GNOME's background, its dark picture under the dark style), as Shell 51's
        // own unlock dialog has it: Settings' Background panel no longer sets the screensaver's picture
        this._background = new Gio.Settings({schema_id: 'org.gnome.desktop.background'});
        this._interface = new Gio.Settings({schema_id: 'org.gnome.desktop.interface'});
        // Settings' "Show on the lock screen" (Notifications), for the pill's icons
        this._notificationSettings = new Gio.Settings({schema_id: 'org.gnome.desktop.notifications'});
        this.showing = false;
        this.bouncerShowing = false;
        this._bouncerActive = false;
        this._f = 1;
        this._bouncer = null;
        this._bouncerStale = false;     // the lock type changed while locked: the bouncer is made again at the wake
        this._drawnCheckId = 0;
        this._remade = false;
        this._modeLocked = false;
        this._grab = null;
        this._afterRestart = true;
        this._countdownId = 0;
        // fingerprint unlock (fingerprint.js), set by extension.js: what it says for a moment, and until when
        this.fingerprint = null;
        this._fingerprintText = null;
        this._fingerprintOnBouncer = false;
        this._fingerprintId = 0;
        this._checking = false;
        // what runs once the phone is unlocked (dismissThen), and what runs when the bouncer leaves without it
        this._afterUnlock = null;
        this._afterCancel = null;
        // an app's window over the lock screen (setOccluded), and the other windows' actors hidden meanwhile
        this.occludedBy = null;
        this._occlusionHidden = new Set();
        this._occlusion = {};           // the connections that last while occluded
        // locked beside a TV (_keepTv): the displays' hold (setDisplays), whether this lock is one, the phone's
        // windows hidden meanwhile and the connections that last as long
        this._hold = null;
        this._besideTv = false;
        this._tvKept = false;
        this._tvHidden = new Set();
        this._tv = {};
        // the wallpaper (_syncWallpaper()): its St.ImageContent or CSS, and the load under way
        this._wallpaperContent = null;
        this._wallpaperStyle = null;
        this._wallpaperLoad = null;
        this._wallpaperShape = '';
        this._covers = new Map();       // the launcher's picture at rest, decoded, by the screen's shape ("WxH")
        this.wallpaperLoaded = Promise.resolve();

        this._build();
        this._layout();
        // a display plugged in or out, or another main display: the phone's screen may be another monitor now
        Main.layoutManager.connectObject('monitors-changed', () => this._layout(), this);
        // GNOME's screen shield stays out of the way, its idle lightbox included: power.js holdShield()
        // turned: laid out again, the wallpaper covering the screen as it is now
        geometry.connectObject('changed', () => this._layout(), this);
        this._wallClock = new GnomeDesktop.WallClock({time_only: true});
        this._wallClock.connectObject('notify::clock', () => this._syncClock(), this);
        this._interface.connectObject('changed::clock-format', () => this._syncClock(),
            'changed::color-scheme', () => this._syncWallpaper(true), this);
        this._background.connectObject('changed', () => this._syncWallpaper(true), this);
        this._notificationSettings.connectObject('changed::show-in-lock-screen', () => this._syncPill(), this);
        state.connectObject('changed', () => this._syncState(), this);
        // another lock type, or Swipe on or off: the lock icon shows it now. Unlocked, the next lock builds the new
        // bouncer; locked (or going off), the one there stays until the next wake or swipe up, which make it again with
        // the screen on: never under the screen going off, whose frames may stop before it is drawn
        this._secretId = this._secret.connect('changed', () => {
            if (this.showing && !this._unlockingNow)
                this._lockIcon.unlocked = !this._secure;
            if (this.showing || this._bouncerActive) {
                this._bouncerStale = true;
                return;
            }
            this._endPrerender();
            this._bouncer?.destroy();
            this._bouncer = null;
        });
        Main.messageTray.connectObject(
            'source-added', (_tray, source) => this._addSource(source),
            'source-removed', (_tray, source) => {
                source.disconnectObject(this);
                this._syncPill();
            }, this);
        for (const source of Main.messageTray.getSources())
            this._addSource(source);
        this._syncClock();
        this._syncState();
        this._syncWallpaper();
    }

    // 'pin', 'pattern', or 'swipe' for none
    get _lockType() {
        return this._secret.secure ? this._secret.kind : 'swipe';
    }

    // a secret to ask for: everything that asks "is the lock secure" asks this (the power menu, ConfirmOwner)
    get _secure() {
        return this._secret.secure;
    }

    // screenlock.js's ScreenLock: the public name of _secure, and this lock replaces GNOME Shell's own (power.js)
    get secure() {
        return this._secure;
    }

    get ownsShellLock() {
        return true;
    }

    // --- the view

    _build() {
        this.actor = new St.Widget({
            name: 'vibeosKeyguard',
            reactive: true,
            visible: false,
        });
        // The same children first and last, always shown: what shows and hides between them (the bouncer, the
        // wallpaper) never changes the first or last visible child. St restyles a child that gains or loses
        // :first-child or :last-child, and a restyle redraws every canvas under it: the bouncer showing restyled all
        // its keys, mid-swipe.
        // First, black under the wallpaper. The unlock takes it away (opacity: no restyle) with the wallpaper, and
        // the screen behind shows through: as the keyguard's own background it stayed over the launcher coming up,
        // and every unlock went black for half a second (2026-11-13).
        this._black = new St.Widget({style: 'background-color: black;'});
        this.actor.add_child(this._black);
        this._wallpaper = new St.Widget();
        this.actor.add_child(this._wallpaper);

        // the bouncer's backdrop: the wallpaper blurred, under the shade panel's tint; in the unlock, the screen coming
        // up behind. Drawn in whole frames while it shows (redraws.js). A tablet's is the tint alone, opaque, as
        // Android has it where the GPU does no blur (the Galaxy Tab S5e's).
        this._blurLayer = new St.Widget();
        this._blur = new Shell.BlurEffect({mode: Shell.BlurMode.BACKGROUND, radius: 0, brightness: 1});
        this._blur.enabled = false;
        this._blurLayer.add_effect(this._blur);
        this.actor.add_child(this._blurLayer);
        this._scrim = new St.Widget({opacity: 0});
        themed(this._scrim, () => {
            const flat = SHADE_PANEL[0].map(v => Math.round(v * SHADE_PANEL[1]));
            this._scrim.style = TABLET ? `background-color: rgb(${flat.join(', ')});`
                : `background-color: ${rgba(SHADE_PANEL[0].map(Math.round), SHADE_PANEL[1])};`;
        });
        this.actor.add_child(this._scrim);

        // what the lock screen shows
        this._content = new St.Widget();
        this.actor.add_child(this._content);
        this._carrier = new AndroidText('', 14, 700, {colour: Color.white, opsz: 16});
        this._content.add_child(this._carrier);
        this._systemIcons = new SystemIcons(this._state, {end: this._systemEnd()});
        this._content.add_child(this._systemIcons);
        this._cutout.connectObject('changed', () => this._systemIcons.setEnd(this._systemEnd()), this);
        this._clock = new AndroidText('', CLOCK_SIZE, CLOCK_WGHT, {colour: CLOCK_COLOUR});
        this._content.add_child(this._clock);
        // a tablet's large clock, turned to landscape: hours over minutes, each line centred
        this._largeClock = [];
        if (TABLET) {
            // its size: the digits as tall as Android's in this font
            const probe = new AndroidText('27', 100, CLOCK_WGHT, {colour: CLOCK_COLOUR});
            const size = 100 * TABLET_LAND.largeClock.digitHeight / probe.ink.height;
            probe.destroy();
            this._largeClock = [0, 1].map(() => {
                const line = new AndroidText('', size, CLOCK_WGHT, {colour: CLOCK_COLOUR});
                this._content.add_child(line);
                return line;
            });
        }
        this._date = new AndroidText('', DATE_SIZE, DATE_WGHT, {colour: Color.white});
        this._content.add_child(this._date);
        this._pill = new St.Widget({x: px(PILL.x), y: px(PILL.y), height: px(PILL.h), visible: false});
        themed(this._pill, () => {
            this._pill.style = `background-color: ${rgba(Color.lockPill)}; border-radius: ${px(PILL.h / 2)}px;`;
            // its icons' glyphs are in the theme's colour too
            if (this._pill.visible)
                this._syncPill();
        });
        this._content.add_child(this._pill);
        this._lockIcon = new LockIcon();
        this._content.add_child(this._lockIcon);
        this._lockIcon.connect('button-release-event', () => this._lockIconTapped());
        this._lockIcon.connect('touch-event', (a, event) => {
            if (event.type() === Clutter.EventType.TOUCH_END && !this._tracking)
                this._lockIconTapped();
            return Clutter.EVENT_PROPAGATE;
        });
        this._indication = new AndroidText('', INDICATION_SIZE, INDICATION_WGHT, {colour: Color.white, opsz: 16});
        this._content.add_child(this._indication);

        this._bouncerBox = new St.Widget({opacity: 0, visible: false});
        this.actor.add_child(this._bouncerBox);
        this.actor.add_child(new Clutter.Actor());

        this._tracker = new VelocityTracker();
        this._down = null;
        this.actor.connect('event', (a, event) => this._onEvent(event));
    }

    // The wallpaper loads off the main loop (loadCover()); the one before stays until it is in. It is the home's at
    // rest, as the launcher makes it for this shape of the screen, and until that is made the picture itself
    // (restpicture.js lockWallpaper()). wallpaperLoaded resolves once the first of them is on, or once it failed and
    // the CSS background took its place, and after 2 s at the latest (FIRST_PICTURE_MS): never later for the
    // launcher. Each shape of the screen keeps the launcher's while the picture stays: a turned tablet has its other
    // one at once. @changed: another picture, every one made again.
    _syncWallpaper(changed = false) {
        const [w, h] = panelPixels();
        const shape = `${w}x${h}`;
        if (changed)
            this._covers.clear();
        else if (shape === this._wallpaperShape)
            return;
        this._wallpaperShape = shape;
        this._wallpaperLoad?.cancel();
        this._wallpaperLoad = null;
        const cover = this._covers.get(shape);
        if (cover) {
            this._setWallpaper(cover, null);
            this.wallpaperLoaded = Promise.resolve();
            return;
        }
        const dark = this._interface.get_string('color-scheme') === 'prefer-dark';
        const uri = pictureUri((dark && this._background.get_string('picture-uri-dark')) ||
            this._background.get_string('picture-uri'));
        if (!uri) {
            this._setWallpaper(null, 'background-color: black;');
            this.wallpaperLoaded = Promise.resolve();
            return;
        }
        const cancellable = new Gio.Cancellable();
        this._wallpaperLoad = cancellable;
        const {first, done} = lockWallpaper({
            launcher: LAUNCHER[0], path: Gio.File.new_for_uri(uri).get_path(), uri, w, h, density: DENSITY,
            turned: TABLET, cancellable,
            load: picture => loadCover(picture, w, h, cancellable),
            show: (content, rest) => {
                if (rest)
                    this._covers.set(shape, content);
                this._setWallpaper(content, null);
            },
            fail: e => {
                logError(e, `vibeos: the lock screen's wallpaper ${uri}`);
                this._setWallpaper(null, `background-image: url("${uri}"); background-size: cover;`);
            },
        });
        this.wallpaperLoaded = first;
        done.finally(() => {
            if (this._wallpaperLoad === cancellable)
                this._wallpaperLoad = null;
        });
    }

    // @content: the St.ImageContent loadCover() made, or null for @style, CSS (black, or the picture as St loads it)
    _setWallpaper(content, style) {
        this._wallpaperContent = content;
        this._wallpaperStyle = style;
        this._wallpaper.set_content(content);
        this._wallpaper.style = style;
    }

    _syncClock() {
        const now = GLib.DateTime.new_now_local();
        const h24 = this._interface.get_string('clock-format') === '24h';
        const time = now.format(h24 ? '%H:%M' : '%-I:%M');
        this._clock.setText(time);
        this._date.setText(formatDate(now, DATE_SHORT));
        const L = this._L;
        if (!L) {
            placeText(this._clock, {left: CLOCK_LEFT, inkTop: CLOCK_INK_TOP});
            placeText(this._date, {left: CLOCK_LEFT, inkTop: DATE_INK_TOP});
            return;
        }
        placeText(this._date, {left: L.dateLeft, inkTop: L.date.inkTop});
        const large = !!L.largeClock;
        this._clock.visible = !large;
        for (const line of this._largeClock)
            line.visible = large;
        if (large) {
            const [hours, minutes] = time.split(':');
            const {inkTop, pitch} = L.largeClock;
            [hours, minutes].forEach((part, i) => {
                this._largeClock[i].setText(part);
                placeText(this._largeClock[i], {centre: L.largeClockCentre, inkTop: inkTop + pitch * i});
            });
        } else {
            placeText(this._clock, {left: L.clockLeft, inkTop: L.clock.inkTop});
        }
    }

    // --- laying out for the screen as it is now

    // Everything over the whole screen, and on a tablet the lock screen's parts where Android has them for the way
    // it is turned. The phone's are where it was built with them (the phone's lock screen is always upright), the
    // system icons at the screen's end and the lock icon and the charging line centred across it: a Display size step
    // changes its width.
    // on the phone's own screen, whichever display is the main one
    _phoneMonitor() {
        return Main.layoutManager.monitors?.[panelIndex()] ?? Main.layoutManager.primaryMonitor;
    }

    _layout() {
        const monitor = this._phoneMonitor();
        if (!monitor)
            return;
        this.actor.set_position(monitor.x, monitor.y);
        this.actor.set_size(monitor.width, monitor.height);
        for (const layer of [this._black, this._wallpaper, this._blurLayer, this._scrim, this._content,
            this._bouncerBox])
            layer.set_size(monitor.width, monitor.height);
        this._bouncer?.relayout();
        this._syncWallpaper();
        if (!TABLET) {
            this._L = null;
            this._systemIcons.setEnd(this._systemEnd());
            this._lockIcon.place(SCREEN_W / 2, LOCK_ICON.cy);
            this._indicationAt = {centre: SCREEN_W / 2, inkTop: INDICATION_INK_TOP};
            placeText(this._indication, this._indicationAt);
            return;
        }
        const W = WIDTH, H = HEIGHT;
        const land = landscape();
        const T = land ? TABLET_LAND : TABLET_PORT;
        this._L = {
            ...T,
            dateLeft: sampleLeft(this._date, TABLET_DATE_SAMPLE, T.date.sampleInkLeft),
            clockLeft: T.clock ? sampleLeft(this._clock, TABLET_CLOCK_SAMPLE, T.clock.sampleInkLeft) : 0,
            largeClockCentre: W / 4,
            pill: land ? {right: W - T.pillRightGap, y: T.pillY} : {x: T.pillX, y: T.pillY},
        };
        // no carrier line: a tablet has no SIM to name
        this._carrier.visible = false;
        this._systemIcons.setEnd(W - TABLET_SYSTEM_END);
        this._systemIcons.setCenterY(TABLET_STATUS_CENTRE_Y);
        this._lockIcon.place(W / 2, H - T.lockIconAboveBottom);
        this._indicationAt = {centre: W / 2, inkTop: H - T.indicationAboveBottom};
        placeText(this._indication, this._indicationAt);
        this._placePill();
        this._syncClock();
    }

    _placePill() {
        const pill = this._L?.pill;
        if (!pill)
            return;
        this._pill.set_position(px(pill.right !== undefined ? pill.right - (this._pillWidth ?? 0) : pill.x), px(pill.y));
    }

    _syncState() {
        const {mobile, wifi, battery} = this._state;
        // the mobile network, then (the owner's addition) the Wi-Fi network, joined with " | " as two SIMs' names
        // are
        const names = [mobile.present ? mobile.operator || _('Emergency calls only') : _('No SIM')];
        if (wifi.connected && wifi.name)
            names.push(wifi.name);
        const carrier = names.join(' | ');
        if (carrier !== this._carrierText && !TABLET) {
            this._carrierText = carrier;
            this._carrier.setText(carrier);
            placeText(this._carrier, {left: CARRIER_LEFT, inkTop: CARRIER_INK_TOP});
        }
        // the charging line, with how fast (One UI's names for the speeds); in its place what waits on the unlock
        // (setNotice), but not after a lockdown
        let indication = this._fingerprintText ?? (!this._lockedDown && this._notice ? this._notice : '');
        if (!indication && battery.present && battery.plugged)
            indication = battery.level >= 100 || battery.speed === 'full' ? _('Charged')
                : chargingText(battery.level, battery.speed, battery.amps);
        if (indication !== this._indicationText) {
            this._indicationText = indication;
            this._indication.setText(indication);
            this._indication.visible = !!indication;
            placeText(this._indication, this._indicationAt ?? {centre: SCREEN_W / 2, inkTop: INDICATION_INK_TOP});
        }
    }

    _addSource(source) {
        source.connectObject(
            'notification-added', () => this._syncPill(),
            'notification-removed', () => this._syncPill(), this);
        this._syncPill();
    }

    // the notification icons in their pill: one per app, three and the overflow dot at most;
    // none after a lockdown. Only the apps allowed on the lock screen: a source's policy says it for the setting and
    // the app's own switch together (show-in-lock-screen, both), as for Shell's own lock screen (unlockDialog.js).
    // An app's switch is read again at each lock (lock() syncs the pill), the setting at once.
    _syncPill() {
        this._pill.destroy_all_children();
        const sources = this._lockedDown ? []
            : Main.messageTray.getSources().filter(s => s.notifications.length && s.policy.showInLockScreen);
        const n = Math.min(sources.length, PILL.max + 1);
        this._pill.visible = n > 0;
        if (!n)
            return;
        this._pillWidth = (26 + 22 * n) * 3;
        this._pill.width = px(this._pillWidth);
        this._placePill();
        sources.slice(0, sources.length > PILL.max + 1 ? PILL.max : n).forEach((source, k) => {
            const icon = notificationIcon(source, px(PILL.icon), {glyph: rgba(Color.onSurface)});
            icon.opacity = 255;
            icon.set_position(px(PILL.pad + PILL.slot * k + (PILL.slot - PILL.icon) / 2), px((PILL.h - PILL.icon) / 2));
            this._pill.add_child(icon);
        });
        if (sources.length > PILL.max + 1) {
            const dot = new St.Widget({width: px(12), height: px(12),
                style: `background-color: rgba(255, 255, 255, ${0xdd / 255}); border-radius: ${px(6)}px;`});
            dot.set_position(px(PILL.pad + PILL.slot * PILL.max + PILL.slot / 2 - 6), px(PILL.h / 2 - 6));
            this._pill.add_child(dot);
        }
    }

    // --- locking

    lock() {
        if (this.showing) {
            // the screen went off over the bouncer: back to the lock screen
            this._hideBouncer(false);
            return;
        }
        this.showing = true;
        this._unlocking?.stop();
        // whatever the screen did since the last lock
        this._layout();
        this._lockIcon.unlocked = !this._secure;
        this._syncClock();
        this._syncState();
        this._syncPill();
        this._setF(1);
        this._content.opacity = 255;
        this._content.translation_y = 0;
        this._wallpaper.show();
        this.actor.show();
        if (!this._modeLocked) {
            Main.sessionMode.pushMode('unlock-dialog');
            this._modeLocked = true;
        }
        this._besideTv = this.tvShown();
        if (this._besideTv)
            this._keepTv();
        else
            this._grab ??= Main.pushModal(this.actor, {actionMode: Shell.ActionMode.LOCK_SCREEN});
        // made now if there is none; a stale one (the lock type changed) waits for the wake
        if (!this._bouncer)
            this._prepareBouncer();
        this._lockedHint(true);
        this.emit('changed');
    }

    // --- beside a TV

    // the displays' hold (tvhold.js): which display plugged in shows, once there is one
    setDisplays(hold) {
        this._hold?.disconnectObject(this);
        this._hold = hold;
        hold?.connectObject('changed', () => this._syncBesideTv(), this);
    }

    // a TV or monitor beside the phone with a screen of its own (not mirrored), on while the phone was unlocked
    tvShown() {
        const tv = externalMonitor();
        return !!tv && !!this._hold && this._hold.allows(tv.connector);
    }

    // a TV came or went while locked: the lock the phone's alone, or a whole one again
    _syncBesideTv() {
        if (!this.showing || this._unlockingNow)
            return;
        const tv = this.tvShown();
        if (tv === this._besideTv)
            return;
        this._besideTv = tv;
        console.log(`vibeos: keyguard: ${tv ? 'a TV beside: the lock is the phone\'s alone'
            : 'the TV gone: a whole lock'}`);
        // an app over the lock screen: its end puts the lock back as it now is
        if (this.occludedBy) {
            this.emit('changed');
            return;
        }
        if (tv) {
            if (this._grab)
                Main.popModal(this._grab);
            this._grab = null;
            this._keepTv();
        } else {
            this._releaseTv();
            Main.layoutManager._updateVisibility();
            this._grab ??= Main.pushModal(this.actor, {actionMode: Shell.ActionMode.LOCK_SCREEN});
        }
        this.emit('changed');
    }

    // The windows stay shown, the TV's with them; the phone's are hidden (and any that comes to the phone's screen),
    // and the keyboard's focus kept off the phone's screen
    _keepTv() {
        if (this._tvKept)
            return;
        this._tvKept = true;
        const group = global.window_group;
        // the locked session mode hides the window group (LayoutManager._updateVisibility)
        group.connectObject(
            'notify::visible', () => group.show(),
            'child-added', (_group, actor) => this._hideOnPhone(actor), this._tv);
        global.display.connectObject(
            'window-entered-monitor', (_display, _index, win) => {
                const actor = win.get_compositor_private();
                if (actor)
                    this._hideOnPhone(actor);
            },
            'notify::focus-window', () => this._focusOffPhone(), this._tv);
        group.show();
        for (const actor of global.get_window_actors())
            this._hideOnPhone(actor);
        this._focusOffPhone();
    }

    _onPhone(actor) {
        const win = actor.meta_window;
        return !!win && win.get_monitor() === panelIndex();
    }

    _hideOnPhone(actor) {
        if (!this._tvKept || this._tvHidden.has(actor) || actor === this.occludedBy?.get_compositor_private() ||
            !this._onPhone(actor))
            return;
        actor.hide();
        this._tvHidden.add(actor);
        // mutter shows a window's actor again as it maps it
        actor.connectObject('notify::visible', () => {
            if (this._tvKept && actor.visible && this._onPhone(actor))
                actor.hide();
        }, 'destroy', () => this._tvHidden.delete(actor), this._tv);
    }

    // the keyboard's focus on the TV's window in front (none: on no window), never on a window on the phone's screen
    _focusOffPhone() {
        const focus = global.display.focus_window;
        if (!this._tvKept || !focus || focus === this.occludedBy || focus.get_monitor() !== panelIndex())
            return;
        const tv = externalMonitor();
        const time = global.get_current_time();
        const workspace = global.workspace_manager.get_active_workspace();
        const front = tv ? global.display.sort_windows_by_stacking(workspace.list_windows()).reverse()
            .find(w => !w.minimized && !w.is_hidden() && w.get_monitor() === tv.index &&
                [Meta.WindowType.NORMAL, Meta.WindowType.DIALOG, Meta.WindowType.MODAL_DIALOG,
                    Meta.WindowType.DESKTOP].includes(w.get_window_type())) : null;
        if (front)
            front.focus(time);
        else
            global.display.unset_input_focus(time);
    }

    // the phone's windows shown again (they are under the window group's own hiding, should the lock go on)
    _releaseTv() {
        if (!this._tvKept)
            return;
        this._tvKept = false;
        global.window_group.disconnectObject(this._tv);
        global.display.disconnectObject(this._tv);
        for (const actor of this._tvHidden) {
            actor.disconnectObject(this._tv);
            actor.show();
        }
        this._tvHidden.clear();
    }

    // logind's LockedHint for this session: the dock switcher waits on it (vibeos-dock)
    async _lockedHint(locked) {
        try {
            const session = await getLoginManager().getCurrentSessionProxy();
            await session.SetLockedHintAsync(locked);
        } catch (e) {
            console.log(`vibeos: keyguard: LockedHint ${locked}: ${e.message}`);
        }
    }

    // the power menu's Lockdown: locked at once, and the notifications kept off the lock screen until the next unlock
    lockdown() {
        this._lockedDown = true;
        this.lock();
        this._syncPill();
        this._syncState();
    }

    // A line on the lock screen, where the charging one is, for something that waits on the unlock (pairdialog.js: a
    // Bluetooth device asking to pair); null takes it away
    setNotice(text) {
        text = text || null;
        if (text === (this._notice ?? null))
            return;
        this._notice = text;
        this._syncState();
    }

    // --- occluded: an app's window over the lock screen (whenlocked.js)

    // @win: the window that shows over the lock screen, or null for the lock screen itself. Only the keyguard's view
    // and its grab step aside for it: every other window stays hidden, and the phone stays locked (showing stays
    // true), so home, recents and the shade stay shut. Unlocked, nothing is occluded.
    setOccluded(win) {
        if (this._unlockingNow)
            return;
        win = this.showing ? win : null;
        if (win === this.occludedBy)
            return;
        this._showHiddenWindows();
        this.occludedBy = win;
        if (win) {
            // beside a TV: the TV's windows stay, the phone's are hidden as below
            this._releaseTv();
            if (this.bouncerShowing)
                this._hideBouncer(false);
            this.actor.hide();
            if (this._grab)
                Main.popModal(this._grab);
            this._grab = null;
            // the locked session mode hides the window group (LayoutManager._updateVisibility): shown for this window,
            // with every other window in it hidden, the ones that come later too
            const group = global.window_group;
            group.connectObject(
                'notify::visible', () => group.show(),
                'child-added', (_group, actor) => this._hideForOcclusion(actor), this._occlusion);
            group.show();
            for (const actor of global.get_window_actors())
                this._hideForOcclusion(actor);
        } else if (this.showing) {
            this.actor.show();
            this._besideTv = this.tvShown();
            if (this._besideTv) {
                this._keepTv();
            } else {
                this._grab ??= Main.pushModal(this.actor, {actionMode: Shell.ActionMode.LOCK_SCREEN});
                Main.layoutManager._updateVisibility();
            }
        }
        this.emit('changed');
    }

    _hideForOcclusion(actor) {
        if (actor === this.occludedBy?.get_compositor_private() || !actor.visible)
            return;
        if (this._besideTv && !this._onPhone(actor))
            return;
        actor.hide();
        this._occlusionHidden.add(actor);
        actor.connectObject('destroy', () => this._occlusionHidden.delete(actor), this._occlusion);
    }

    _showHiddenWindows() {
        global.window_group.disconnectObject(this._occlusion);
        for (const actor of this._occlusionHidden) {
            actor.disconnectObject(this._occlusion);
            actor.show();
        }
        this._occlusionHidden.clear();
    }

    // The screen came on: the lock screen, whatever a swipe or a bouncer left behind, made from scratch (the S20,
    // 12-05: a bouncer state with no bouncer in it, kept through every sleep, took every touch), its bouncer made again
    // now if it is stale or gone; the clock up to date
    wokeUp() {
        if (!this.showing)
            return;
        if (!this._unlockingNow) {
            // built under a screen already dark, its frames never came: built again now
            if (this._prerenderId)
                this._bouncerStale = true;
            this._backToLockScreen();
            if (this._secure && (this._bouncerStale || !this._bouncer))
                this._prepareBouncer();
        }
        this._layout();
        this._syncClock();
        this._syncState();
    }

    // the lock screen itself, the state a swipe up starts from: no finger tracked, no settle, no bouncer
    _backToLockScreen() {
        this._settle?.stop();
        this._settle = null;
        this._down = null;
        this._tracking = false;
        this._dropBouncer();
        this._setF(1);
        this._setBackdrop(0);
    }

    // --- the swipe up and the bouncer

    _local(event) {
        const [sx, sy] = event.get_coords();
        return [sx * SCALE, sy * SCALE];
    }

    _onEvent(event) {
        if (!this.showing || this._unlockingNow)
            return Clutter.EVENT_PROPAGATE;
        const type = event.type();
        const seq = touchSlot(event);
        const isTouch = type >= Clutter.EventType.TOUCH_BEGIN && type <= Clutter.EventType.TOUCH_CANCEL;
        if (type === Clutter.EventType.TOUCH_BEGIN || type === Clutter.EventType.BUTTON_PRESS) {
            if (this._down)
                return Clutter.EVENT_STOP;
            const [x, y] = this._local(event);
            // a touch stopped here cancels the back gesture before it can recognize
            if (this.bouncerShowing && isTouch && (x < BACK_EDGE || x > WIDTH - BACK_EDGE))
                return Clutter.EVENT_PROPAGATE;
            this._settle?.stop();
            this._settle = null;
            this._down = {seq: isTouch ? seq : 'pointer', x, y, t: event.get_time(), f: this._f};
            this._tracking = false;
            this._tracker.clear();
            this._tracker.add(event.get_time(), x, y);
            return Clutter.EVENT_STOP;
        }
        const down = this._down;
        const mine = down && (isTouch ? down.seq !== 'pointer' && down.seq === seq
            : down.seq === 'pointer' && (type === Clutter.EventType.MOTION || type === Clutter.EventType.BUTTON_RELEASE));
        if (!mine)
            return Clutter.EVENT_PROPAGATE;
        const [x, y] = this._local(event);
        this._tracker.add(event.get_time(), x, y);
        if (type === Clutter.EventType.TOUCH_UPDATE || type === Clutter.EventType.MOTION) {
            this._drag(down, x, y);
            return Clutter.EVENT_STOP;
        }
        this._down = null;
        this._release(down, x, y, type !== Clutter.EventType.TOUCH_CANCEL);
        return Clutter.EVENT_STOP;
    }

    _drag(down, x, y) {
        const d = down.y - y;
        if (this.bouncerShowing) {
            // a bouncer dragged down goes back to the lock screen on release
            this._bouncerBox.translation_y = px(Math.max(0, -d) * 0.5);
            return;
        }
        if (!this._tracking) {
            if (d < SLOP)
                return;
            // no bouncer to swipe to: the lock screen stays as it is, and the next swipe tries again
            if (this._secure && !this._ensureBouncer()) {
                this._down = null;
                return;
            }
            this._tracking = true;
        }
        this._setF(Math.min(1, 1 - (d + F_OFFSET) / F_RANGE));
        if (!this._secure && 1 - this._f >= SWIPE_FINISH)
            this._goingAway();
    }

    _release(down, x, y, lifted) {
        if (this.bouncerShowing) {
            const dragged = y - down.y;
            if (lifted && dragged > DISMISS_SWIPE && !this._bouncer?.ownsPoint(px(down.x), px(down.y)))
                this._hideBouncer(true);
            else
                this._springBouncerBack();
            return;
        }
        if (!this._tracking)
            return;
        this._tracking = false;
        const v = this._tracker.velocityY;
        const up = lifted && (Math.abs(v) >= MIN_FLING_VELOCITY ? v < 0 : this._f < 0.5);
        if (!this._secure) {
            if (up)
                this._goingAway();
            else
                this._settleTo(1, CANCEL_MS * 2);
            return;
        }
        if (up)
            this._settleTo(0, SETTLE_MS, () => this._bouncerShown());
        else
            this._settleTo(1, CANCEL_MS, () => this._dropBouncer());
    }

    _springBouncerBack() {
        const from = this._bouncerBox.translation_y;
        if (!from)
            return;
        animate(this._bouncerBox, {from, to: 0, duration: 150, interpolator: FAST_OUT_SLOW_IN,
            onUpdate: v => {
                this._bouncerBox.translation_y = v;
            }});
    }

    _settleTo(f, ms, onDone) {
        this._settle?.stop();
        const from = this._f;
        this._settle = animate(this.actor, {from, to: f, duration: ms * Math.min(1, Math.abs(f - from) / 0.5),
            interpolator: FAST_OUT_SLOW_IN, onUpdate: v => this._setF(v),
            onDone: () => {
                this._settle = null;
                onDone?.();
            }});
    }

    // The panel's expansion f: the lock screen's content, the bouncer's progress, the blur and the tint
    _setF(f) {
        this._f = f;
        if (!this._secure) {
            // dismissing: the content fades out by 18 % and rises
            this._content.opacity = Math.round(255 * clamp((f - 0.82) / 0.18));
            this._content.translation_y = px(-SWIPE_RISE * (1 - f));
            return;
        }
        const p = toBouncerProgress(f);
        this._content.opacity = Math.round(255 * (1 - clamp(p / 0.5)));
        this._content.translation_y = 0;
        this._setBackdrop(p);
        if (!this._bouncerActive)
            return;
        const sp = showBouncerProgress(f);
        this._bouncerBox.opacity = Math.round(255 * (1 - sp));
        this._bouncerBox.translation_y = px(BOUNCER_SHIFT * sp);
        if (sp < 1 && !this._appeared) {
            this._appeared = true;
            this._bouncer.appear();
        }
    }

    _setBackdrop(p) {
        const blur = TABLET ? 0 : Math.trunc(lerp(0, BLUR_MAX, p));
        this._blur.enabled = blur > 0;
        wholeFrames(this, blur > 0);
        if (blur > 0 && this._blur.radius !== blur)
            this._blur.radius = blur;
        this._scrim.opacity = Math.round(255 * p);
    }

    // The bouncer is built once and kept (a new one only when the lock type changes), and built when the phone locks,
    // not when a swipe starts: building it and drawing its canvases for the first time cost the swipe's first 100 ms.
    // Painted for a few frames at opacity 1/255 as it is built, so every canvas in it is drawn then, under the screen
    // going off, and then hidden: hidden widgets keep their drawings. One the lock type changed under while locked, or
    // one whose frames never came (built with the screen already dark), is built again at the wake (wokeUp).
    // Returns whether there is a bouncer for the lock type now: false only when one could not be made.
    _prepareBouncer() {
        const kind = this._lockType === 'pattern' ? 'pattern' : 'pin';
        if (!this._secure || this._bouncerActive)
            return !!this._bouncer;
        if (this._bouncer?.kind === kind && !this._bouncerStale)
            return true;
        this._endPrerender();
        this._bouncer?.destroy();
        this._bouncer = null;
        this._bouncerStale = false;
        let bouncer;
        try {
            bouncer = kind === 'pattern' ? new PatternView() : new PinView();
        } catch (e) {
            logError(e, `vibeos: the lock screen's ${kind} could not be made`);
            return false;
        }
        this._bouncer = bouncer;
        // one destroyed under the keyguard is gone: never a bouncer that is not there
        bouncer.connect('destroy', () => {
            if (this._bouncer === bouncer)
                this._bouncer = null;
        });
        this._strings = Object.fromEntries(Object.entries(Strings[this._bouncer.kind]).map(([k, v]) => [k, _(v)]));
        this._bouncer.connect('submit', (view, secret) => this._submit(secret, view.autoConfirmed));
        this._bouncerBox.add_child(this._bouncer);
        this._bouncer.setMessage(this._strings.prompt, '');
        this._bouncer.setEnabled(false);
        this._bouncerBox.translation_y = 0;
        this._bouncerBox.opacity = 1;
        this._bouncerBox.show();
        let frames = 0;
        this._prerenderId = global.stage.connect('after-paint', () => {
            if (++frames < PRERENDER_FRAMES)
                return;
            this._endPrerender();
        });
        return true;
    }

    _endPrerender() {
        if (!this._prerenderId)
            return;
        global.stage.disconnect(this._prerenderId);
        this._prerenderId = 0;
        if (!this._bouncerActive) {
            this._bouncerBox.hide();
            this._bouncerBox.opacity = 0;
            this._bouncer?.setEnabled(true);
        }
    }

    // the bouncer up (not yet shown: the swipe or a settle shows it); false when there is none to put up
    _ensureBouncer() {
        if (this._bouncerActive && this._bouncer)
            return true;
        this._bouncerActive = false;
        this._endPrerender();
        if (!this._prepareBouncer() || !this._bouncer) {
            log('vibeos: no bouncer to put up: the lock screen stays');
            return false;
        }
        this._bouncerActive = true;
        this._autoSuspended = false;
        this._syncAutoConfirm();
        this._bouncerBox.translation_y = px(BOUNCER_SHIFT);
        this._bouncerBox.opacity = 0;
        this._bouncerBox.show();
        this._appeared = false;
        this._showPrompt();
        this._syncLockout();
        return true;
    }

    _dropBouncer() {
        if (this._drawnCheckId)
            GLib.source_remove(this._drawnCheckId);
        this._drawnCheckId = 0;
        this._remade = false;
        const cancelled = this._afterCancel;
        this._afterUnlock = null;
        this._afterCancel = null;
        this._bouncerActive = false;
        this._bouncer?.park();
        this._bouncerBox.hide();
        this._bouncerBox.translation_y = 0;
        this._appeared = false;
        if (this.bouncerShowing) {
            this.bouncerShowing = false;
            this.emit('changed');
        }
        cancelled?.();
    }

    // auto-confirm on while the last PIN that unlocked was 6 digits or more, and off for the rest of this bouncer once
    // a PIN it confirmed was wrong: then the PIN may have changed, and only enter can take one of another length
    _syncAutoConfirm() {
        const pinLength = this._secret.pinLength;
        const length = pinLength >= MIN_AUTO_CONFIRM && !this._autoSuspended ? pinLength : 0;
        if (this._bouncer)
            this._bouncer.autoConfirm = length;
    }

    // The bouncer shown, at the end of a swipe or a settle: only ever a bouncer that is up (one gone meanwhile is made
    // now, else the lock screen comes back), and checked on the screen a moment later
    _bouncerShown() {
        if (!this._bouncerActive || !this._bouncer) {
            if (!this._ensureBouncer()) {
                this._backToLockScreen();
                return;
            }
            this._setF(0);
        }
        if (!this.bouncerShowing) {
            this.bouncerShowing = true;
            this.emit('changed');
        }
        this._watchDrawn();
    }

    _watchDrawn(waits = 0) {
        if (this._drawnCheckId)
            GLib.source_remove(this._drawnCheckId);
        this._drawnCheckId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, BOUNCER_DRAWN_MS, () => {
            this._drawnCheckId = 0;
            this._checkBouncerDrawn(waits);
            return GLib.SOURCE_REMOVE;
        });
    }

    // A bouncer shown is on the screen BOUNCER_DRAWN_MS later, its keys drawn: else it is made again, and if that
    // one is not either, the lock screen comes back (a swipe up tries again). One still appearing, its frames coming
    // (a slow phone), is waited for a few times more
    _checkBouncerDrawn(waits = 0) {
        if (!this.showing || !this.bouncerShowing || this._unlockingNow || this.occludedBy)
            return;
        if (this._bouncer?.onScreen)
            return;
        if (this._bouncer?.mapped && this._bouncer.appearing && waits < BOUNCER_DRAWN_WAITS) {
            this._watchDrawn(waits + 1);
            return;
        }
        const why = !this._bouncer ? 'gone' : !this._bouncer.mapped ? 'not mapped' : 'its keys not drawn';
        if (this._remade) {
            console.warn(`vibeos: the bouncer made again is not on the screen either (${why}): the lock screen`);
            this._backToLockScreen();
            return;
        }
        console.warn(`vibeos: the bouncer is not on the screen ${BOUNCER_DRAWN_MS} ms after it was shown (${why}): ` +
            'made again');
        this._bouncerActive = false;
        this._bouncerStale = true;
        if (!this._ensureBouncer()) {
            this._backToLockScreen();
            return;
        }
        this._remade = true;
        this._setF(0);
        this._watchDrawn();
    }

    // the lock icon: the bouncer, or with no secret the unlock
    _lockIconTapped() {
        if (!this.showing || this.bouncerShowing || this._tracking || this._unlockingNow)
            return;
        if (!this._secure) {
            this._goingAway();
            return;
        }
        if (this._ensureBouncer())
            this._settleTo(0, SETTLE_MS * 2, () => this._bouncerShown());
    }

    // Android's KeyguardManager.requestDismissKeyguard, for an app a key opens (keylaunch.js): the bouncer comes up
    // (with no secret, the unlock itself), and `then` runs once the phone is unlocked. The bouncer leaving without an
    // unlock (back, a swipe down, the screen going off) drops it, and runs `cancelled` if there is one; a later call
    // replaces it, the earlier one cancelled.
    dismissThen(then, cancelled = null) {
        if (!this.showing) {
            then();
            return;
        }
        if (this._unlockingNow || this.occludedBy) {
            cancelled?.();
            return;
        }
        const earlier = this._afterCancel;
        this._afterUnlock = then;
        this._afterCancel = cancelled;
        if (earlier !== cancelled)
            earlier?.();
        if (!this._secure) {
            this._goingAway();
            return;
        }
        if (this.bouncerShowing)
            return;
        this._settle?.stop();
        this._settle = null;
        this._tracking = false;
        if (!this._ensureBouncer()) {
            const cancelled = this._afterCancel;
            this._afterUnlock = null;
            this._afterCancel = null;
            cancelled?.();
            return;
        }
        this._settleTo(0, SETTLE_MS * 2, () => this._bouncerShown());
    }

    // the back gesture: the bouncer goes, the lock screen comes back
    back() {
        if (this.bouncerShowing && !this._unlockingNow)
            this._hideBouncer(true);
    }

    // bouncer -> lock screen: the bouncer fades, the lock screen comes back in 250 ms, the blur clears in 450
    _hideBouncer(animated) {
        this._settle?.stop();
        this._settle = null;
        if (!this._bouncerActive) {
            // nothing up: the lock screen, and no bouncer said to be showing
            this._dropBouncer();
            this._setF(1);
            return;
        }
        if (!animated) {
            this._dropBouncer();
            this._setF(1);
            return;
        }
        const content = this._content.opacity / 255, box = this._bouncerBox.opacity / 255;
        const start = this._f;
        this._settle = animate(this.actor, {from: 0, to: BOUNCER_TO_LOCK_MS, duration: BOUNCER_TO_LOCK_MS,
            interpolator: LINEAR,
            onUpdate: ms => {
                this._content.opacity = Math.round(255 * lerp(content, 1, clamp(ms / LOCK_ALPHA_BACK_MS)));
                this._bouncerBox.opacity = Math.round(255 * box * (1 - clamp(ms / GONE_SHORT_MS)));
                this._setBackdrop(toBouncerProgress(start) * (1 - ms / BOUNCER_TO_LOCK_MS));
            },
            onDone: () => {
                this._settle = null;
                this._dropBouncer();
                this._f = 1;
                this._setBackdrop(0);
            }});
    }

    // --- the secret

    // the prompt, and why only the secret will do: after a restart, and with a fingerprint set up after a lockdown,
    // 72 hours without the secret, or too many fingerprints not recognized (fingerprint.js reason)
    _showPrompt() {
        if (!this._bouncerActive)
            return;
        const fingerprint = this.fingerprint;
        let why = this._afterRestart ? this._strings.restart : '';
        if (!why && fingerprint?.enrolled)
            why = {lockdown: this._strings.lockdown, timeout: this._strings.timeout,
                lockout: this._strings.lockout}[fingerprint.reason] ?? '';
        this._bouncer.setMessage(fingerprint?.usable ? this._strings.promptFingerprint : this._strings.prompt, why);
    }

    // @secret: what was entered, or null for any input (the message goes back to the prompt); @auto: a PIN that
    // confirmed itself
    async _submit(secret, auto = false) {
        if (secret === null) {
            if (!this._lockedOut && !this._checking)
                this._showPrompt();
            return;
        }
        if (this._lockedOut) {
            this._bouncer?.setEnabled(false);
            return;
        }
        // an entry of 3 characters or fewer is no attempt
        if (secret.length <= 3) {
            this._bouncer?.wrong();
            this._bouncer?.setEnabled(true);
            return;
        }
        this._checking = true;
        const result = await this._secret.check(secret);
        this._checking = false;
        // a fingerprint may have unlocked meanwhile
        if (!this._bouncerActive || this._unlockingNow)
            return;
        if (result === 0) {
            // the count starts again; the length auto-confirm goes by is this PIN's, if it is digits only and long
            // enough. For the fingerprint it is the strong unlock its rules go by.
            this._secret.succeeded(secret, this._bouncer.kind);
            this._afterRestart = false;
            this.fingerprint?.strongAuth();
            this._bouncer.disappear(() => this._goingAway());
            return;
        }
        if (result === 2) {
            // PAM could not run: no attempt counted
            this._bouncer.setMessage(_('Could not check'), _('Try again'));
            this._bouncer.wrong();
            this._bouncer.setEnabled(true);
            return;
        }
        const timeout = this._secret.failed();
        if (auto) {
            this._autoSuspended = true;
            this._syncAutoConfirm();
        }
        this._bouncer.wrong();
        if (timeout) {
            this._syncLockout();
        } else {
            this._bouncer.setMessage(this._strings.wrong,
                this.fingerprint?.usable ? _('Or unlock with fingerprint') : '');
            this._bouncer.setEnabled(true);
        }
    }

    // --- the fingerprint (fingerprint.js): it verifies while the lock screen is up with the screen on

    // recognized: the unlock a right PIN starts (the bouncer goes first if it is up), with Android's click for it
    // (VibratorHelper's BIOMETRIC_SUCCESS_VIBRATION_EFFECT, EFFECT_CLICK)
    fingerprintMatched() {
        if (!this.showing || this._unlockingNow)
            return;
        click();
        this._fingerprintSay(null);
        if (this.bouncerShowing && this._bouncer)
            this._bouncer.disappear(() => this._goingAway());
        else
            this._goingAway();
    }

    // not recognized: said for a moment (on the bouncer with what to do instead) and Android's error buzz, nothing
    // moves (Android shakes nothing for a fingerprint: owner, 12-07). Locked out (5 in a row), the bouncer comes up and
    // says the PIN is needed, as Android's does (BiometricUnlockController on FINGERPRINT_ERROR_LOCKOUT).
    fingerprintRejected(lockedOut) {
        if (!this.showing || this._unlockingNow)
            return;
        vibrate(AUTH_ERROR);
        if (lockedOut) {
            this._fingerprintSay(null);
            if (this.bouncerShowing || this._bouncerActive) {
                this._showPrompt();
                return;
            }
            // android: Framework fingerprint_error_lockout
            this._fingerprintSay(_('Too many attempts. Use screen lock instead.'));
            if (!this._tracking && !this.occludedBy && this._ensureBouncer())
                this._settleTo(0, SETTLE_MS * 2, () => this._bouncerShown());
            return;
        }
        if (this.bouncerShowing && this._bouncer) {
            this._fingerprintSay(_('Fingerprint not recognized'), this._strings.tryAgain);
            return;
        }
        this._fingerprintSay(_('Fingerprint not recognized'));
    }

    // a retry's help ("Press firmly on the sensor"), untranslated
    fingerprintHelp(text) {
        if (this.showing && !this._unlockingNow)
            this._fingerprintSay(_(text), '');
    }

    // what fingerprint.js knows changed (fingerprints found, a lockout over): the bouncer's prompt again, unless it
    // says something else now
    fingerprintChanged() {
        if (this._bouncerActive && !this._fingerprintOnBouncer && !this._lockedOut && !this._checking)
            this._showPrompt();
    }

    // @primary for FINGERPRINT_MESSAGE_MS, on the bouncer if it is up (with @secondary) or where the charging line is;
    // null takes it away now
    _fingerprintSay(primary, secondary = '') {
        if (this._fingerprintId)
            GLib.source_remove(this._fingerprintId);
        this._fingerprintId = 0;
        const onBouncer = !!(this.bouncerShowing && this._bouncer);
        this._fingerprintText = primary && !onBouncer ? primary : null;
        this._fingerprintOnBouncer = !!primary && onBouncer;
        this._syncState();
        if (!primary)
            return;
        if (onBouncer && !this._lockedOut && !this._checking)
            this._bouncer.setMessage(primary, secondary);
        this._fingerprintId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, FINGERPRINT_MESSAGE_MS, () => {
            this._fingerprintId = 0;
            this._fingerprintText = null;
            this._fingerprintOnBouncer = false;
            this._syncState();
            this.fingerprintChanged();
            return GLib.SOURCE_REMOVE;
        });
    }

    get _lockedOut() {
        return this._secret.lockedOut;
    }

    // a lockout counts down a second at a time, the input off meanwhile
    _syncLockout() {
        if (this._countdownId)
            GLib.source_remove(this._countdownId);
        this._countdownId = 0;
        if (!this._bouncerActive)
            return;
        if (!this._lockedOut) {
            this._bouncer.setEnabled(true);
            return;
        }
        this._bouncer.setEnabled(false);
        const tick = () => {
            const left = this._secret.secondsLeft;
            if (left <= 0 || !this._bouncerActive) {
                this._countdownId = 0;
                this._showPrompt();
                this._bouncer?.setEnabled(true);
                return GLib.SOURCE_REMOVE;
            }
            this._bouncer.setMessage(tryAgainIn(left), this._strings.tooMany);
            return GLib.SOURCE_CONTINUE;
        };
        tick();
        this._countdownId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 1000, tick);
    }

    // --- the unlock: the keyguard goes, the screen behind comes up from 95 %

    // The shell's "unlock-dialog" mode, left: only while it is still the current one. GNOME's own screen shield,
    // locking alongside on a suspend or a logind Lock, pops the same mode when it unlocks; popping it a second time
    // threw, the unlock stopped half way and the right PIN left a black screen.
    _leaveLockMode() {
        if (this._modeLocked && Main.sessionMode.currentMode === 'unlock-dialog')
            Main.sessionMode.popMode('unlock-dialog');
        this._modeLocked = false;
    }

    _goingAway() {
        if (this._unlockingNow || !this.showing)
            return;
        this._unlockingNow = true;
        // the unlock is decided: its sound starts now, with the animation (locksound.js), not once it is over. The
        // animation always ends in _finishUnlock (only destroy() stops it).
        this.emit('unlocking');
        this._settle?.stop();
        this._settle = null;
        if (this._countdownId)
            GLib.source_remove(this._countdownId);
        this._countdownId = 0;

        // beside a TV the phone's windows come back as they were, and the TV's are left alone: no window group rise
        const besideTv = this._besideTv;
        this._releaseTv();
        // the wallpaper under the windows now: the launcher draws the same one, apps come up over it
        const monitor = this._phoneMonitor();
        const under = new St.Widget({x: monitor.x, y: monitor.y, width: monitor.width, height: monitor.height,
            style: this._wallpaperStyle});
        under.set_content(this._wallpaperContent);
        Main.layoutManager.uiGroup.insert_child_below(under, global.window_group);
        this._wallpaper.hide();
        this._black.opacity = 0;

        const group = global.window_group;
        const redirect = group.offscreen_redirect;
        group.offscreen_redirect = Clutter.OffscreenRedirect.AUTOMATIC_FOR_OPACITY;
        group.set_pivot_point(0.5, SURFACE_PIVOT_Y);
        const surface = a => {
            if (besideTv)
                return;
            group.opacity = Math.round(255 * a);
            group.scale_x = group.scale_y = lerp(SURFACE_SCALE, 1, a);
            group.translation_y = px(Math.round(HEIGHT * SURFACE_SHIFT) * (1 - a));
        };
        surface(0);
        this._leaveLockMode();

        const content = this._content.opacity / 255, box = this._bouncerBox.opacity / 255;
        const blur = this._blur.enabled ? this._blur.radius : 0, scrim = this._scrim.opacity / 255;
        const end = SURFACE_DELAY_MS + SURFACE_MS;
        this._unlocking = animate(this.actor, {from: 0, to: Math.max(GONE_MS, end), duration: Math.max(GONE_MS, end),
            interpolator: LINEAR,
            onUpdate: ms => {
                const short = clamp(ms / GONE_SHORT_MS);
                this._content.opacity = Math.round(255 * content * (1 - clamp(ms / (this._secure ? 50 : 126))));
                this._bouncerBox.opacity = Math.round(255 * box * (1 - short));
                const radius = Math.trunc(blur * (1 - short));
                this._blur.enabled = radius > 0;
                wholeFrames(this, radius > 0);
                if (radius > 0)
                    this._blur.radius = radius;
                this._scrim.opacity = Math.round(255 * scrim * (1 - EMPHASIZED_ACCELERATE(clamp(ms / GONE_MS))));
                surface(TOUCH_RESPONSE(clamp((ms - SURFACE_DELAY_MS) / SURFACE_MS)));
            },
            onDone: () => {
                this._unlocking = null;
                surface(1);
                group.set_pivot_point(0, 0);
                group.offscreen_redirect = redirect;
                under.destroy();
                this._finishUnlock();
            }});
    }

    _finishUnlock() {
        const then = this._afterUnlock;
        this._fingerprintSay(null);
        this._afterCancel = null;
        this._unlockingNow = false;
        this._lockedDown = false;
        this._dropBouncer();
        this._setBackdrop(0);
        this._f = 1;
        this.actor.hide();
        this._wallpaper.show();
        this._black.opacity = 255;
        if (this._grab)
            Main.popModal(this._grab);
        this._grab = null;
        this._besideTv = false;
        this.showing = false;
        this._lockedHint(false);
        this.emit('changed');
        then?.();
    }

    // for development (gp-eval): the lock screen goes as if the secret was right
    unlockForDevelopment() {
        if (!this.showing)
            return;
        this._afterRestart = false;
        this.fingerprint?.strongAuth();
        this._goingAway();
    }

    // where the status icons end, screen px: as the home status bar's on the upright panel, less SYSTEM_INSET; on a
    // tablet TABLET_SYSTEM_END from the end whichever way it is turned (_relayout), a turn's cutout change included
    _systemEnd() {
        if (TABLET)
            return WIDTH - TABLET_SYSTEM_END;
        return systemEnd(this._cutout.upright, SCREEN_W) - SYSTEM_INSET;
    }

    destroy() {
        this._wallpaperLoad?.cancel();
        this._wallpaperLoad = null;
        this._settle?.stop();
        this._unlocking?.stop();
        wholeFrames(this, false);
        if (this._prerenderId)
            global.stage.disconnect(this._prerenderId);
        this._prerenderId = 0;
        if (this._secretId)
            this._secret.disconnect(this._secretId);
        this._secretId = 0;
        if (this._countdownId)
            GLib.source_remove(this._countdownId);
        if (this._drawnCheckId)
            GLib.source_remove(this._drawnCheckId);
        this._drawnCheckId = 0;
        if (this._fingerprintId)
            GLib.source_remove(this._fingerprintId);
        this._fingerprintId = 0;
        this._wallClock.disconnectObject(this);
        this._interface.disconnectObject(this);
        this._background.disconnectObject(this);
        this._notificationSettings.disconnectObject(this);
        this._cutout.disconnectObject(this);
        this._state.disconnectObject(this);
        Main.messageTray.disconnectObject(this);
        for (const source of Main.messageTray.getSources())
            source.disconnectObject(this);
        if (this._grab)
            Main.popModal(this._grab);
        this._grab = null;
        this._showHiddenWindows();
        this._releaseTv();
        this._hold?.disconnectObject(this);
        Main.layoutManager.disconnectObject(this);
        this._leaveLockMode();
        const group = global.window_group;
        group.opacity = 255;
        group.scale_x = group.scale_y = 1;
        group.translation_y = 0;
        this.actor.destroy();
    }
}
