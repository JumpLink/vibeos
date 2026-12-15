# Which parts of Atoll need a phone

Atoll is becoming a distribution for desktop and phone. This file lists the parts that assume a
OnePlus 6T, and says what a desktop or laptop needs instead.

I read the code under `atoll/` in this tree. Parts that the extension imports from the installed
`shell@vibeos` extension live in another repository; their rows say `unclear`, with what
`extension.js` says about them as the only source. Every other row comes from the file named.

Classes: `phone-only` (wrong or meaningless without phone hardware or the phone image design),
`both` (fine on a desktop as it is), `unclear` (not read or not decidable from this tree).

## Shell parts (shell@atoll's own)

| Part | What it does | Why phone-only or fine on desktop | Desktop needs | Class | File |
| --- | --- | --- | --- | --- | --- |
| First PIN | A dialog over the lock screen of a freshly installed phone asks for a PIN, because the image carries a password that VibeOS's README publishes | Runs only while `/var/lib/atoll/screen-lock/<user>` says `first`, which `image/system.sh` writes. A desktop install has no such mark | No-op: nothing runs without the mark | phone-only | `atoll/shell-atoll/firstpin.js` |
| Flashlight | A quick-settings tile lights the torch LED through logind's SetBrightness | `findTorch()` finds no `torch` or `flash` LED on a desktop, and then no toggle is created | No-op | phone-only | `atoll/shell-atoll/flashlight.js`, `atoll/shell-atoll/flashlighttoggle.js` |
| Stay Awake | A quick-settings toggle takes a suspend inhibitor, shows who else holds one, and takes the power key while held (it locks instead) | No hardware behind it; suspend inhibition and the power key behave the same on a laptop | Keep | both | `atoll/shell-atoll/stayawake.js`, `atoll/shell-atoll/stayawaketoggle.js` |
| Key repeat | Keeps the keys that are held down, as mutter's autorepeat says: a key whose release never reached the shell is let go once its repeat is overdue | Nothing phone-specific: a hardware keyboard autorepeats on a desktop too | Keep | both | `atoll/shell-atoll/keyrepeat.js` |
| Rotation suggestion | With Auto Rotate off, a corner button offers to turn the panel the way the device is held | Needs touch mode, a single built-in panel and an app in front. A mouse desktop never sees it; a single-panel touch laptop can | Keep; decide whether `suggest-rotation` should default to off on desktops | both | `atoll/shell-atoll/rotationsuggestion.js`, `atoll/shell-atoll/rotationbutton.js` |
| Restart to Bootloader | A power-menu item reboots with logind's reboot parameter `bootloader` | Shows only when `/proc/device-tree` has `mode-bootloader`; a desktop has no device tree | No-op | phone-only | `atoll/shell-atoll/bootloader.js` |
| Switch Session | A power-menu item runs `atoll-try-session`: it sets the automatic login's session and restarts GDM | Exists because the phone logs in automatically and never shows GDM's chooser. On a desktop it is redundant and restarts GDM, which ends the session | Hide: GDM's own session chooser covers it | phone-only | `atoll/shell-atoll/sessionswitch.js` |
| Keyboard shell | A D-Bus interface (`vibeos.Shell` / `KeyboardOverlap`) for apps that make room for the on-screen keyboard | Only meaningful while GNOME's on-screen keyboard is up; the overlap stays 0 without it | No-op | phone-only | `atoll/shell-atoll/keyboardshell.js` |
| Word suggestions | Fills the on-screen keyboard's suggestion strip from VibeOS's word lists | The strip exists only while the on-screen keyboard is up. A hardware keyboard never shows it | No-op | phone-only | `atoll/shell-atoll/wordsuggestions.js` |
| Workspace leftovers reset | Resets `dynamic-workspaces=false` and `num-workspaces=1` that a VibeOS session left in dconf | Runs only when those exact user values are set, which only a VibeOS session writes | Keep | both | `atoll/shell-atoll/workspaces.js` |
| Locked startup | Holds the shell's startup and locks the screen at every session start | The session starts through automatic login, so it must start locked. Without a lock screen (no GDM) the stage stays hidden and the session is unusable | Different default: lock only after an automatic login, not after a login the user made themselves | phone-only | `atoll/shell-atoll/extension.js` (`holdAtStartup`, `lockAtStartup`) |
| Favourites reset on phone | Clears favourites that GNOME Shell Mobile's app grid dropped when the size class became XSMALL | Active only in the XSMALL (phone) size class | No-op on a desktop size class | phone-only | `atoll/shell-atoll/extension.js` (`forgetFavoritesOnPhone`) |
| Overview gesture layout | Lays out the overview controls before the first bottom-edge gesture after a held startup | A workaround for GNOME Mobile's gesture and the held startup; guarded, so it does nothing where the pieces are missing | No-op where `holdStartup()` does not exist | phone-only | `atoll/shell-atoll/extension.js` (`layOutBeforeOverviewGesture`) |

## Shell parts imported from shell@vibeos

Not read: these modules are not in this tree. Each row states what `atoll/shell-atoll/extension.js`
says they do.

| Part | What extension.js says it does | Class | File |
| --- | --- | --- | --- |
| componentsync | Turns off shell components the session mode does not list; owns the keyring prompter, so a locked start does not get a standalone prompter with no keyboard | unclear | `atoll/shell-atoll/extension.js` |
| displaychange | GNOME's "Keep these display settings?" answered on the built-in panel, where a finger can reach it | unclear | `atoll/shell-atoll/extension.js` |
| cutout | The camera hole's geometry, for apps to keep clear of it | unclear (the purpose is phone-only) | `atoll/shell-atoll/extension.js` |
| language | The lock screen's password prompt follows the language set in VibeOS's Settings | unclear | `atoll/shell-atoll/extension.js` |
| gc | Moves the JavaScript heap collection to a moment the screen is still | unclear | `atoll/shell-atoll/extension.js` |
| mipmaps | Skips mipmap rebuilds for windows drawn small | unclear | `atoll/shell-atoll/extension.js` |
| framelog | Writes frame times to the journal while a runtime file exists | unclear | `atoll/shell-atoll/extension.js` |
| oskfocus | Opens the on-screen keyboard for a tapped text field, also where the app never asks | unclear (the purpose is touch-only) | `atoll/shell-atoll/extension.js` |
| sounds | The on-screen keyboard's key sounds | unclear | `atoll/shell-atoll/extension.js` |
| keyhaptics | Starts feedbackd; the keys tick under the finger | unclear | `atoll/shell-atoll/extension.js` |
| keyboard/motion.js | The keyboard's slide animation, exposed by keyboardshell.js | unclear | `atoll/shell-atoll/extension.js` |
| turns.js | The phone turn math the rotation suggestion uses | unclear | `atoll/shell-atoll/extension.js` |

## Packages and services

| Part | What it does | Why phone-only or fine on desktop | Desktop needs | Class | File |
| --- | --- | --- | --- | --- | --- |
| atoll-session | The GNOME session, its mode file, the alarm migration unit, the session drop-ins | No phone hardware behind it; the automatic login and the locked start are image settings, not the package | Keep; decide automatic login separately | both | `atoll/debian/control`, `atoll/debian/atoll-session.install` |
| gnome-shell-extension-atoll | The extension above; imports VibeOS's modules from the installed `shell@vibeos` | Depends on gnome-shell 51.x and gnome-shell-extension-vibeos; the two extensions are never enabled together | Keep | both | `atoll/debian/control` |
| atoll-password | `atoll-set-own-password` (a PIN without passwd's length rules), `atoll-keyring-rekey`, `atoll-initial-setup-password`; the polkit grant reaches an active local session only | A PIN through PAM works on a desktop the same way; the grant refuses ssh and background sessions | Keep where desktop users get PINs; otherwise optional | both | `atoll/debian/control`, `atoll/password/` |
| atoll-speech | A session D-Bus service that turns audio into text on the device (Moonshine, Vosk), one model package per language | Needs a microphone and a model package, no modem | Keep | both | `atoll/debian/control`, `atoll/speech/` |
| atoll-apps | GNOME's apps in place of VibeOS's, plus Firefox ESR with postmarketOS's mobile configuration | The apps themselves are fine anywhere. `firefox-esr-mobile-config` turns Firefox into a phone UI, which a desktop may not want | Different default: plain firefox-esr on desktops | both | `atoll/debian/control`, `atoll/session/apps` |
| atoll-flatpak-defaults | Flathub and FlatPark as remotes; GNOME Software for Flatpaks only (conflicts with the apt plugin) | Remotes are fine anywhere. The conflict means GNOME Software shows no apt updates; the System update takes that role | Decide: on a desktop, keep the apt plugin or keep this package | both | `atoll/debian/control`, `atoll/debian/atoll-flatpak-defaults.postinst` |
| atoll-branding, atoll-os-release | The logo, the Plymouth theme, `ID=atoll` by a dpkg diversion of os-release | Cosmetic; the diversion survives base-files upgrades | Keep | both | `atoll/debian/control` |
| atoll-archive-keyring | The apt source for Atoll's packages | Fine anywhere | Keep | both | `atoll/debian/control`, `atoll/archive/atoll.sources` |
| Atoll's apt pins | Pin 1002 puts Atoll's patched builds of libcamera, ModemManager and NetworkManager over Debian's, on any system with the archive | The patched set is built for the 6T's kernel and libcamera; on a desktop it would replace Debian's packages for nothing | Different default: do not ship the pin file to desktops | phone-only | `atoll/archive/atoll-builds.pref`, `atoll/patched-packages/sets.list` |
| Patched packages | Atoll's builds of libcamera, ModemManager and NetworkManager | Patched for the 6T's hardware needs | Do not install on desktops | phone-only | `atoll/patched-packages/` |
| atoll-mobile-shell | GNOME Shell Mobile and mutter-mobile in /opt/gnome-mobile, with nine mutter patches | The shell adapts by size class, but the patch subjects (a phone's logical size, orientation, the camera cutout) target phone displays. Their effect on a multi-monitor desktop is unread | Test before use | unclear | `atoll/mobile-shell/README.md`, `atoll/mobile-shell/patches/mutter/series` |
| Session drop-ins for VibeOS | Skip vibeos-clock-alarms and Vibe's autostart in the atoll session | Conditions on the session name; no-op where the VibeOS packages are absent | Keep | both | `atoll/session/50-atoll.conf`, `atoll/session/vibe-login.conf` |
| Alarm migration | Copies VibeOS Clock's alarms into GNOME Clocks once per user | Exits early without alarms.ini or the GNOME Clocks schema | Keep | both | `atoll/session/atoll-migrate-alarms`, `atoll/session/atoll-migrate-alarms.service` |
| App replacement | GNOME apps replace VibeOS apps of the same roles, with MIME defaults, in the atoll session's data dirs | Pure desktop-file work, no hardware | Keep | both | `atoll/session/apps`, `atoll/session/atoll-hide-replaced-apps`, `atoll/session/atoll-data-dirs.sh` |
| Back camera filter | Hides the 6T's second back camera from PipeWire | Matched by the sensor's devicetree path; no-op on other devices | No-op | phone-only | `atoll/session/61-atoll-one-back-camera.conf` |
| Session switch helper | `atoll-try-session`: sets the automatic login's session and restarts GDM, as root, behind a polkit PIN prompt | Exists for automatic login | Hide the item and the launcher on desktops | phone-only | `atoll/session/atoll-try-session`, `atoll/session/org.atoll.session.switch.policy`, `atoll/session/org.atoll.SwitchToAtoll.desktop` |
| Clock after RTC | Restores the clock after a late RTC (the 6T's rtc-pm8xxx) sets it back to 1970 | A phone driver bug; the script exits when the clock is not behind timesyncd's saved time | No-op on desktops | phone-only | `atoll/system/atoll-clock-after-rtc`, `atoll/system/atoll-clock-after-rtc.service`, `atoll/system/61-atoll-clock-after-rtc.rules` |
| SSC sensor tags | udev tags the 6T's accelerometer and proximity sensor for iio-sensor-proxy | Matches `oneplus,fajita` in the device tree | No-op | phone-only | `atoll/system/82-atoll-fajita-ssc.rules` |
| Journal retention | Restores journald's default retention, undone by Mobian's one-week limit | The Mobian limit only hurts a phone whose RTC stamps boots 1970 | Keep | both | `atoll/system/zz-atoll-keep-earlier-boots.conf` |
| GNOME Clocks fork | Hands alarms to VibeOS's `vibeos.Wakeup`, which wakes a suspended phone; an autostart entry keeps it running | `vibeos.Wakeup` is VibeOS's service and not in this tree; its behavior outside the phone is unread. The autostart and inactivity exit are fine anywhere | Keep, after a check of vibeos.Wakeup on desktops | unclear | `atoll/clocks/README.md` |
| GNOME Calls fork | GNOME Calls as Atoll's dialer | A dialer needs a modem; the role is still `later` | Do not depend on it for desktops | phone-only | `atoll/calls/README.md` |
| GNOME Initial Setup fork | Existing-user mode with a stamp and a vendor password program, plus a mobile-network page | The mobile page shows only while ModemManager has a modem; existing-user mode is not enabled yet | Keep | both | `atoll/initial-setup/README.md` |
| GNOME Settings fork | The Users panel's password dialog sets a PIN through Atoll's helpers | Falls back to upstream behavior without the helpers | Keep | both | `atoll/settings/README.md` |
| GNOME Software fork | Software "next" with Priel's touch widgets and an Atoll system update | Fine anywhere | Keep | both | `atoll/software-next/README.md` |
| Simulator | The atoll session in a container, with a remote control and an MCP server | A development tool that runs on any computer | Keep | both | `atoll/sim/` |

## Session defaults

| Part | What it does | Why phone-only or fine on desktop | Desktop needs | Class | File |
| --- | --- | --- | --- | --- | --- |
| Session mode file | The `atoll` mode turns on shell@atoll and sets `lockedStartup: true` | `lockedStartup` pairs with automatic login: the session starts locked | Different default on desktops: an unlocked start after a real login | phone-only | `atoll/session/atoll.json` |
| Background override | GNOME's Adwaita wallpaper and lock-screen picture as the default again | Matches GNOME's own default; only undoes VibeOS's parallax set | Keep | both | `atoll/session/96_atoll-gnome-background.gschema.override` |
| Extension schemas | `suggest-rotation` and `word-suggestions`, both default true | The keys only matter where their parts run; both parts are no-ops on a mouse desktop | Keep | both | `atoll/schemas/org.gnome.shell.extensions.atoll.gschema.xml` |
| Session and desktop files | The atoll session GDM offers, and its target's dependencies | Fine anywhere | Keep | both | `atoll/session/atoll.desktop`, `atoll/session/atoll.session`, `atoll/session/atoll.session.conf` |
| Shell service drop-in | Runs the shell from /opt/gnome-mobile with its schema dir | The mobile shell build itself is listed above | Keep | both | `atoll/session/50-mobile.conf` |

## Image content

| Part | What it does | Why phone-only or fine on desktop | Desktop needs | Class | File |
| --- | --- | --- | --- | --- | --- |
| System image build | Builds the 6T's rootfs: swaps the mobile shell packages, picks the default session, writes the `first` screen-lock mark | arm64, fajita inputs, and the published-password design the first PIN depends on | A desktop installer would not write the mark, and chooses its own defaults | phone-only | `atoll/image/system.sh` |
| Extra system packages | Minimum libpisp and libyuv versions for the 6T's +fajita libcamera | The 6T's camera stack | Not needed on desktops | phone-only | `atoll/image/system-packages.atoll` |
| Device inputs and release | The 6T's kernel release, Nura build, command line, device zip and release assets | All fajita-specific | Not needed on desktops | phone-only | `atoll/image/fajita-pins.env`, `atoll/image/device-fetch.sh`, `atoll/image/device-zip.sh`, `atoll/image/make-kit.sh`, `atoll/image/release-assets.sh` |
| 6T install guide and notes | The flashing steps and the release notes for the 6T | fajita-specific | Not needed on desktops | phone-only | `atoll/image/INSTALL-fajita.txt`, `atoll/image/release-notes-fajita.md` |
| Image checks | `check-image.sh` reads the built rootfs and checks its packages, mark, remotes and session; `check-boot.sh` checks the boot image | The checks are file checks on any host, but they check the 6T image's content | Reusable for a desktop image after changes | both | `atoll/image/check-image.sh`, `atoll/image/check-boot.sh` |

## What a desktop needs to decide

Already a safe no-op on a mouse desktop, by conditions or missing hardware: the flashlight, the
rotation suggestion, the bootloader item, the first PIN, the word suggestions, the keyboard
overlap, the favourites reset, the camera filter, and the RTC and sensor fixes.

Needs a decision before a desktop release:

- The locked startup: the session locks at every start and hides its stage without a lock screen.
- The Switch Session item and `atoll-try-session`: they manage an automatic login that a desktop
  does not need.
- Automatic login itself: the design assumes it, but nothing in this tree sets it; the image build
  does.
- The apt pins: they put the 6T's patched libcamera, ModemManager and NetworkManager over Debian's.
- Firefox's mobile configuration and GNOME Software without the apt plugin.
- Everything marked `unclear`: the twelve imported shell parts, the mutter patch series, and
  VibeOS's `vibeos.Wakeup` behind the clocks fork.
