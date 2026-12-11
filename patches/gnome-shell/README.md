# GNOME Shell mobile 51.1.mobile.22

Ten patches to the mobile shell project's [gnome-shell-mobile](https://gitlab.gnome.org/World/MobileShell/gnome-shell-mobile)
at tag 51.1.mobile.22 (commit c602286053f9e06b3493decb4a9dabe8ba20ad9c), the GNOME Shell the phones run from
`/opt/gnome-mobile`.

| Patch | What it does |
| --- | --- |
| `0001-keyboard-stop-waiting-for-the-actor-of-a-window-that.patch` | keyboard: stop waiting for the actor of a window that is gone |
| `0002-blur-effect-blur-at-a-quarter-of-the-resolution-at-least.patch` | blur effect: blur at a quarter of the resolution at least, so a growing blur does not reallocate full-size buffers |
| `0003-keyboard-keep-a-window-moved-for-the-osk-above-it.patch` | keyboard: a window moved for the on-screen keyboard is kept above it while the keyboard is up |
| `0004-layout-let-an-extension-hold-the-stage-hidden-at-startup.patch` | layout: an extension can hold the stage hidden at startup (the splash stays until the lock screen) |
| `0005-screenShield-connect-the-power-save-handler-only-where-mutter-exports-the-mode.patch` | screenShield: the power-save handler is connected only where mutter exports the mode |
| `0006-layout-never-show-the-stage-of-a-locked-startup-on-a-timeout.patch` | layout: a session mode with `lockedStartup` (vibeos) never shows a held stage on a timeout; with no lock screen it shows nothing and ends the session |
| `0007-brightnessManager-save-the-brightness-of-a-monitor-without-EDID.patch` | brightnessManager: a monitor without EDID has its brightness saved (no "Argument string may not be null" at startup) |
| `0008-workspacesView-connect-monitors-changed-before-building-the-views.patch` | workspacesView: the overview's own `monitors-changed` handler runs before its views' backgrounds, so a monitor just gone gets no background made again (no `meta_display_get_monitor_geometry` criticals at the first monitor change). Not shipped: in no build yet, and none is made for it alone; it rides the next `/opt/gnome-mobile` build made for another reason, with that build's phone boot check |
| `0009-screenshot-clear-the-offscreen-before-painting-the-stage.patch` | screenshot: the offscreen a screenshot paints the stage into is cleared first (`CLUTTER_PAINT_FLAG_CLEAR`, Screenshot, ScreenshotArea, PickColor and the screenshot UI), so what nothing paints is transparent in it, not what the buffer's memory held (dotted strips along the shade's edges, where it shrinks the windows behind it). Not shipped: in no build yet, and none is made for it alone; it rides the next `/opt/gnome-mobile` build made for another reason, with that build's phone boot check |
| `0010-overviewControls-lay-out-the-controls-before-a-gesture-reads-their-boxes.patch` | overviewControls: an overview gesture that shows the overview for the first time lays the controls out before it reads their boxes. A startup held with 0004 has no startup animation, so the boxes were missing: the gesture's distance was NaN, every swipe from the bottom edge logged "Invalid position" and threw in `vfunc_allocate()`, and a swipe up and back down left the overview over the app. Not shipped: in no build yet, and none is made for it alone; it rides the next `/opt/gnome-mobile` build made for another reason, with that build's phone boot check |

`series` lists them in order. [`image/build-mobile.sh`](../../image/build-mobile.sh) applies them (`0*.patch`, in
name order) with [`patches/mutter`](../mutter/) to mutter-mobile:

    sudo image/build-mobile.sh OUT.tar      # mutter-mobile + gnome-shell-mobile 51.1.mobile.22 + patches

## Shipped in

`/opt/gnome-mobile` in the VibeOS system image (0.1.4.3 and later): `lib/gnome-shell/libshell-51.so` (the shell's
JavaScript is a GResource inside it) is the tag with 0001-0005; 0006-0010 are in no image yet. The shell's other files
there (`libst-51.so`, `bin/gnome-shell`, ...) are built from the tag: none of the ten changes their sources.
The mutter-mobile shipped in the same `/opt/gnome-mobile` was built with [`patches/mutter`](../mutter/) 0001-0003 and
0005; 0004 came later.

`lib/gnome-shell/libshell-51.so.before-osk-top` is a leftover of an earlier build that nothing loads; its source is the
tag with 0001 (with or without 0002).

## Licence

GPL-2.0-or-later, as GNOME Shell.

## How this set was checked

The tag with 0001-0005 is file for file the tree the shipped `libshell-51.so` was built in, except one comment in
0003 that now says "vibeos" where the built copy had the project's former name. All 162 JavaScript
resources in the shipped library equal that tree's files; the shipped library is byte-identical to the build's
output.

0006 and 0007 apply after them with no fuzz. The tag with all seven, built in the same arm64 build chroot
(`src/libshell-51.so` only, as `build-mobile.sh` configures it), gives a library whose 163 resources equal the
shipped library's but for `ui/layout.js`, `ui/sessionMode.js` and `misc/brightnessManager.js`, each the patched file,
and 0003's comment in `ui/keyboard.js`.
[`extension/tests/lock-fail-closed.sh`](../../extension/tests/lock-fail-closed.sh) passed all its cases with it in
place of the shipped library, in an emulated (qemu-user) shell.

0008 applies after them with no fuzz (on the tag's `js/` with 0001-0007). It has not been built yet: the next
`/opt/gnome-mobile` build carries it, with mutter's 0008. Until then `lock-fail-closed.sh tv` allows the criticals
the two fix, and only from a shell whose mutter list (`PREFIX/share/vibeos/mutter-patches`) has not got mutter's
0008.

0009 applies after them with no fuzz (on the tag's `js/` and `src/` with 0001-0008) and changes
`src/shell-screenshot.c` only, which `libshell-51.so` is built from. It has not been built yet either: the next
`/opt/gnome-mobile` build carries it. The flag is public in mutter-mobile 51.1.mobile.22 (`clutter-paint-context.h`),
and both calls hand their flags to `clutter_stage_paint_to_framebuffer`, which clears the framebuffer with it; mutter's
own screen casts pass it for a frame they paint whole (`meta-stream-source.c`).

0010 applies after them with no fuzz (on the tag's `js/` and `src/` with 0001-0009) and changes `js/ui/overviewControls.js`
only. It has not been built yet either. [`image/test/overview-gesture-test.sh`](../../image/test/overview-gesture-test.sh)
checks it without a build: it runs a headless GNOME Shell Mobile from `/opt/gnome-mobile` whose
`ui/overviewControls.js` is replaced through `G_RESOURCE_OVERLAYS`, once without 0010 and once with it, after a startup
an extension of the test's own held. In an emulated (qemu-user) arm64 shell of 51.1.mobile.22 (2026-12-06), without
0010 a swipe up and back down left the overview shown and the shell logged 59 "Invalid position" lines; with it the app
stayed shown, a swipe up showed the overview, and none were logged.
