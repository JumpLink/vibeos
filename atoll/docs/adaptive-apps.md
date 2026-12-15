# Adaptive state of the shipped apps

Atoll's apps must work from a 360 px wide phone window to a desktop. This doc records, per app
of `atoll/session/apps` and per app Atoll builds itself, what the upstream source says about
that today. It is a snapshot, not a test report: everything here was measured on 2026-12-15
from public sources, not on the phone.

Method:

- **Adaptive widgets**: a grep of the upstream source tree at the release tag Debian ships, over
  the source files (`.ui`, `.blp`, `.c`, `.rs`, `.vala`), for `AdwBreakpoint`,
  `AdwNavigationSplitView`, `AdwOverlaySplitView` and `AdwBottomSheet`. The count of files that
  match is in the notes. Blueprint files write widget names as `Adw.Breakpoint`, so both spellings
  are matched.
- **Declared width and touch**: the app's AppStream metainfo (`<requires><display_length>`,
  `<supports>` or `<recommends>` `<control>touch</control>`), read at the upstream default branch.
  GNOME Settings' metainfo is `shell/appdata/org.gnome.Settings.metainfo.xml.in.in`.
- **Versions**: Debian sid, from sources.debian.org on 2026-12-15, and the repo's package list
  (`image/nura/data/system-packages.txt`, the minimum the device zip accepts). Atoll's forks are
  pinned by `atoll-apps` or their `build.sh` (`VERSION`).

"Min width" is the width the metainfo declares, not a measured window minimum: a real minimum
comes from the code and the running app, and nobody measured that here. The 360 px claims below
are only as good as the shell's logical width on the 6T makes them; measure before trusting one.

| App | Role (`atoll/session/apps`) | Version Atoll ships | Adaptive widgets? | Min width (declared) | Touch in metainfo | Source | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Web (Epiphany) | browser, switch | sid 51.3-1; list ≥ 51.2-1 | yes | ≥ 360 px | recommends | [Epiphany 51.3](https://gitlab.gnome.org/GNOME/Epiphany/-/tree/51.3) | 2 files with `AdwBreakpoint`, 1 with `AdwOverlaySplitView` |
| Files (Nautilus) | files, switch | sid 51.0.1-3 | yes | 360 px (no `compare`, see notes below) | supports | [nautilus 51.0.1](https://gitlab.gnome.org/GNOME/nautilus/-/tree/51.0.1) | 5 files with `AdwBreakpoint`, 3 with `AdwOverlaySplitView` |
| Software | software, switch | sid 51.1-1; list ≥ 51.0-1 | yes | ≥ 360 px | supports | [gnome-software 51.1](https://gitlab.gnome.org/GNOME/gnome-software/-/tree/51.1) | 1 file with `AdwBreakpoint`. Atoll's fork with the touch widgets ([atoll/software-next/README.md](../software-next/README.md), 51.1-1+next202612130119) is not in the image yet |
| Calculator | calculator, switch | sid 1:51.1-1 | yes | ≥ 360 px | supports | [gnome-calculator 51.1](https://gitlab.gnome.org/GNOME/gnome-calculator/-/tree/51.1) | 6 files with `AdwBreakpoint` |
| Weather | weather, switch | sid 50.0-3 | no breakpoint or split view found | ≥ 360 px | supports | [gnome-weather 50.0](https://gitlab.gnome.org/GNOME/gnome-weather/-/tree/50.0) | only `AdwToolbarView` (1 file). GNOME has released no newer Weather; Debian sid still ships 50.0 |
| Console | console, switch | sid 51.0-2 | yes | ≥ 360 px | supports | [console 51.0](https://gitlab.gnome.org/GNOME/console/-/tree/51.0) | 1 file with `AdwBreakpoint` |
| Contacts | contacts, switch | sid 51.0-1 | yes | ≥ 360 px | supports | [gnome-contacts 51.0](https://gitlab.gnome.org/GNOME/gnome-contacts/-/tree/51.0) | 1 file with `AdwBreakpoint`, 2 with `AdwNavigationSplitView` |
| Calendar | calendar, switch | sid 51.0-1 | yes | ≥ 360 px | supports | [gnome-calendar 51.0](https://gitlab.gnome.org/GNOME/gnome-calendar/-/tree/51.0) | 4 files with `AdwBreakpoint`, 1 `AdwNavigationSplitView`, 1 `AdwOverlaySplitView` |
| Camera (Snapshot) | camera, switch | sid 51.0-2 | yes | ≥ 360 px | supports | [snapshot 51.0](https://gitlab.gnome.org/GNOME/snapshot/-/tree/51.0) | 2 files with `AdwBreakpoint`, 1 with `AdwBottomSheet` |
| Clocks (Atoll's fork) | clock, switch | 51.0-1+atoll4 (`atoll-apps` depends on it) | yes | ≥ 360 px | supports | [gnome-clocks 51.0](https://gitlab.gnome.org/GNOME/gnome-clocks/-/tree/51.0) | the fork is upstream 51.0 plus the alarm commits ([atoll/clocks/README.md](../clocks/README.md)); upstream has 3 files with `AdwBreakpoint`. Not yet measured on the 6T: an alarm across a suspend |
| Calls (Atoll's fork) | dialer, later | fork 51.1-1+atoll1 built, not in `atoll-apps`; sid 51.1-1 | yes | ≥ 360 px | recommends | [calls v51.1](https://gitlab.gnome.org/GNOME/calls/-/tree/v51.1) | 1 file with `AdwBreakpoint`. Not switched: the dialer role stays VibeOS's until a call test on the 6T |
| Maps | maps, later | sid 51.2-1 | yes | ≥ 360 px | supports | [gnome-maps 51.2](https://gitlab.gnome.org/GNOME/gnome-maps/-/tree/51.2) | 1 file with `AdwBreakpoint`, 1 `AdwOverlaySplitView`, 1 `AdwBottomSheet`. Role stays VibeOS's Navi for now |
| Settings (Atoll's fork) | settings, later | fork 51.1-2+atoll1 built, not wired in; sid 1:51.1-2 | yes | ≥ 360 px | none listed | [gnome-control-center 51.1](https://gitlab.gnome.org/GNOME/gnome-control-center/-/tree/51.1) | 9 files with `AdwBreakpoint`, 2 `AdwNavigationSplitView`, 3 `AdwOverlaySplitView`. The Atoll session still shows VibeOS's Settings |
| Initial Setup (Atoll's fork) | first boot | fork 51.1-2+atoll4 built, not fetched into the image; sid 51.1-2 | no breakpoint or split view found | unknown (no metainfo) | unknown | [gnome-initial-setup 51.1](https://gitlab.gnome.org/GNOME/gnome-initial-setup/-/tree/51.1) | a fixed wizard window; 1 file with `AdwDialog`. Upstream ships no appstream metainfo |

Messaging has no GNOME app in `atoll/session/apps` (row `-`), so it has no row.

## What looks problematic on a phone

Things to check on the 6T, in this order:

1. **Weather** is the only switched app whose source at its shipped tag has no breakpoint and no
   split view. Its metainfo still declares ≥ 360 px. Open it and check whether the forecast
   layout holds at the shell's width.
2. **Software**: Debian's 51.1 uses adaptive widgets sparingly (1 breakpoint file), and Atoll's
   fork with the touch widgets is not in the image. Check which Software the image ends up with
   and how its window behaves on the phone.
3. **Files (Nautilus)** declares `<display_length>360</display_length>` without a `compare`
   attribute, while AppStream's default is a plain equality — unlike every other app here, which
   writes `compare="ge"`. Probably unintended upstream. Check Files' real minimum width on the 6T.
4. **Calls** is built but not switched, so the dialer role still runs VibeOS's app. Measure GNOME
   Calls on the 6T (a real call, the proximity behaviour) before the switch.
5. **Settings** is wired neither: the Atoll session shows VibeOS's Settings, whose adaptive state
   this table does not cover. Check GNOME Settings (the sid package or Atoll's fork) on the 6T
   before the switch.
6. **Initial Setup** has no metainfo and no breakpoint in its source at 51.1, and Atoll's fork is
   not in the image yet. Its pages run in a fixed window; check each page on the 6T once the fork
   ships.

Snapshot of 2026-12-15. Update this doc when a role switches, when a fork replaces a Debian
package, or when an upstream release changes one of these answers.
